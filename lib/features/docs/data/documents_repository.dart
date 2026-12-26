
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/observability/app_logger.dart';
import '../../../core/services/image_compressor.dart' as compressor;
import '../../../core/utils/json_utils.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../captain/domain/entities/captain_models.dart';
import '../domain/document_matrix.dart';
import '../domain/entities/captain_document.dart';
import '../domain/role_document_specs.dart';

/// Captain documents: pick → compress → upload to a private bucket → signed URL row.
class DocumentsRepository {
  DocumentsRepository({
    required sb.SupabaseClient? client,
    required bool demo,
    required String? userId,
  })  : _client = client,
        _demo = demo,
        _userId = userId;

  final sb.SupabaseClient? _client;
  final bool _demo;
  final String? _userId;

  /// Explicit column lists (DEBT-042) — shared const per table.
  static const String _documentColumns =
      'id, type, side, file_url, number, status, reject_reason, expires_at, '
      'created_at, vehicle_id';
  static const String _vehicleColumns =
      'id, type, brand, model, plate, color, year, chassis, motor, verified, '
      'is_active, reject_reason';

  static const int maxBytes = 15 * 1024 * 1024;

  sb.SupabaseClient get _db {
    final sb.SupabaseClient? client = _client;
    if (client == null) throw AppException.unauthorized();
    return client;
  }

  String get _uid {
    final String? id = _userId;
    if (id == null) throw AppException.unauthorized();
    return id;
  }

  Future<List<CaptainDocument>> list() async {
    if (_demo) return List<CaptainDocument>.of(DemoStore.instance.documents);
    final List<dynamic> rows = await _db
        .from('documents')
        .select(_documentColumns)
        .eq('user_id', _uid)
        .eq('role', 'captain')
        .order('created_at');
    return rows.map((dynamic row) => CaptainDocument.fromMap(Json.map(row))).toList();
  }

  Future<DocumentSummary> summary() async => DocumentSummary.from(await list());

  /// Checks every required document for [role] and returns what the app should
  /// do next: open the role screen, wait for review, or show the upload form.
  /// Shared identity docs approved under another role count too.
  Future<RoleActivationState> roleActivation(
    UserRole role, {
    List<RoleDocumentSpec>? specs,
  }) async {
    final String roleValue = role.apiValue;
    final List<RoleDocumentSpec> fallback = specs ?? roleDocumentSpecs(role);
    if (_demo) {
      return RoleActivationState(
        role: roleValue,
        stage: RoleActivationStage.needsUpload,
        docs: <RoleRequiredDoc>[
          for (final RoleDocumentSpec spec in fallback.where((RoleDocumentSpec s) => s.required))
            RoleRequiredDoc(spec.kind, spec.side, DocumentStatus.missing),
        ],
      );
    }
    try {
      List<(DocumentKind, DocumentSide, bool)> requiredSpecs =
          <(DocumentKind, DocumentSide, bool)>[];
      // An empty answer from the table is an instruction from the panel («this
      // role owes nothing»), not a missing answer. The baked list below is only
      // for the case where the table could not be read at all.
      bool readFailed = false;
      try {
        final String? vehicleClass = await myVehicleClass();
        final List<dynamic> rows = await _db
            .from('role_required_documents')
            .select('vehicle_class, doc_kind, side, required, sort_order')
            .eq('role', roleValue)
            .order('sort_order', ascending: true);
        for (final dynamic raw in rows) {
          final Map<String, dynamic> row = Json.map(raw);
          // A truck's papers are not a private car's papers. The gate
          // (`role_docs_complete`) reads the class; the screen has to read the
          // same one, or it asks for a commercial register the gate never
          // wanted and says «ناقص» over a role it would already approve.
          if (!rowAppliesToClass(
              Json.strOrNull(row['vehicle_class']), role, vehicleClass)) {
            continue;
          }
          final String kindValue = Json.str(row['doc_kind']);
          final DocumentKind? kind = DocumentKind.values
              .where((DocumentKind k) => k.apiValue == kindValue)
              .firstOrNull;
          if (kind == null) continue;
          final DocumentSide side =
              enumByName(DocumentSide.values, Json.str(row['side']), DocumentSide.single);
          requiredSpecs.add((kind, side, (row['required'] as bool?) ?? true));
        }
      } catch (_) {
        requiredSpecs = <(DocumentKind, DocumentSide, bool)>[];
        readFailed = true;
      }
      if (readFailed) {
        requiredSpecs = fallback
            .where((RoleDocumentSpec s) => s.required)
            .map((RoleDocumentSpec s) => (s.kind, s.side, s.required))
            .toList();
      }

      final List<dynamic> rawDocs = await _db
          .from('documents')
          .select('role, type, side, status, reject_reason')
          .eq('user_id', _uid);
      final List<RoleDocumentRow> docs = rawDocs.map((dynamic raw) {
        final Map<String, dynamic> row = Json.map(raw);
        return RoleDocumentRow(
          type: Json.str(row['type']),
          side: Json.str(row['side']),
          role: Json.strOrNull(row['role']),
          status: enumByName(DocumentStatus.values, row['status'], DocumentStatus.missing),
          rejectReason: Json.strOrNull(row['reject_reason']),
        );
      }).toList();

      String? roleStatus;
      try {
        final Map<String, dynamic>? roleRow = await _db
            .from('user_roles')
            .select('status')
            .eq('user_id', _uid)
            .eq('role', roleValue)
            .maybeSingle();
        roleStatus = roleRow?['status'] as String?;
      } catch (_) {
        roleStatus = null;
      }

      return resolveRoleActivation(
        role: roleValue,
        requiredDocs: requiredSpecs,
        documents: docs,
        roleStatus: roleStatus,
      );
    } catch (error) {
      throw AppException.backend(
        error,
        message: 'تعذّر تحميل حالة المستندات. ${AppException.from(error).message}',
      );
    }
  }

  /// Every paper the platform can ask for, with the roles that need it.
  ///
  /// «مستنداتي» stopped being about one role: he asked to see the whole matrix,
  /// with the roles beside each paper, so a person can weigh what another role
  /// would cost him. This reads every `role_required_documents` row — not just
  /// the required ones, and not just [heldRoles] — and the account's own
  /// document rows, and hands both to [buildDocumentMatrix], which is where the
  /// collapsing and the ordering live and are tested.
  ///
  /// The rows are filtered to the class he actually rides before they are
  /// counted: `role_required_documents` is a matrix over (role, vehicle class,
  /// paper), and reading it whole put a truck's commercial register in front of
  /// a man on a private car.
  Future<List<MatrixPaper>> documentMatrix(List<UserRole> heldRoles) async {
    final List<MatrixRow> rows = <MatrixRow>[];
    final List<RoleDocumentRow> documents = <RoleDocumentRow>[];
    if (_demo) {
      // Demo mode has no table: the constant map is the matrix, which is what
      // the offline fallback is for.
      for (final MapEntry<UserRole, List<RoleDocumentSpec>> entry
          in kRoleDocumentSpecs.entries) {
        for (int i = 0; i < entry.value.length; i++) {
          final RoleDocumentSpec spec = entry.value[i];
          rows.add(MatrixRow(
            role: entry.key,
            kind: spec.kind,
            side: spec.side,
            required: spec.required,
            sortOrder: i + 1,
          ));
        }
      }
      // A realistic mix, so the demo shows a screen rather than an empty state
      // pretending to be one: three approved, one under review, two missing,
      // and papers for roles he does not hold.
      documents.addAll(<RoleDocumentRow>[
        // Bundled images, not network URLs: a widget test has no network, and the
        // screenshot he judges the screen by has to show the papers themselves.
        RoleDocumentRow(type: 'selfie', side: 'single', role: 'captain', status: DocumentStatus.approved, fileUrl: 'assets/images/demo_photo.png'),
        RoleDocumentRow(type: 'national_id', side: 'front', role: 'captain', status: DocumentStatus.approved, fileUrl: 'assets/images/demo_id.png'),
        RoleDocumentRow(type: 'national_id', side: 'back', role: 'captain', status: DocumentStatus.approved, fileUrl: 'assets/images/demo_id.png'),
        RoleDocumentRow(type: 'vehicle_license', side: 'front', role: 'captain', status: DocumentStatus.pending, fileUrl: 'assets/images/demo_license.png'),
      ]);
      return buildDocumentMatrix(
          rows: rows, documents: documents, heldRoles: heldRoles);
    }
    try {
      final String? vehicleClass = await myVehicleClass();
      final List<dynamic> raw = await _db
          .from('role_required_documents')
          .select('role, vehicle_class, doc_kind, side, required, sort_order')
          .order('sort_order', ascending: true);
      for (final dynamic item in raw) {
        final Map<String, dynamic> row = Json.map(item);
        final UserRole? role = UserRole.values
            .where((UserRole r) => r.apiValue == Json.str(row['role']))
            .firstOrNull;
        final DocumentKind? kind = DocumentKind.values
            .where((DocumentKind k) => k.apiValue == Json.str(row['doc_kind']))
            .firstOrNull;
        if (role == null || kind == null) continue;
        final String? rowClass = Json.strOrNull(row['vehicle_class']);
        if (!rowAppliesToClass(rowClass, role, vehicleClass)) continue;
        rows.add(MatrixRow(
          role: role,
          kind: kind,
          side: enumByName(DocumentSide.values, Json.str(row['side']), DocumentSide.single),
          required: (row['required'] as bool?) ?? true,
          sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
          vehicleClass: rowClass,
        ));
      }
      final List<dynamic> rawDocs = await _db
          .from('documents')
          .select('role, type, side, status, file_url')
          .eq('user_id', _uid);
      for (final dynamic item in rawDocs) {
        final Map<String, dynamic> row = Json.map(item);
        documents.add(RoleDocumentRow(
          type: Json.str(row['type']),
          side: Json.str(row['side']),
          role: Json.strOrNull(row['role']),
          status: enumByName(DocumentStatus.values, row['status'], DocumentStatus.missing),
          fileUrl: Json.strOrNull(row['file_url']),
        ));
      }
    } catch (error) {
      // The default sentence names the failure without a second copy of the
      // same Arabic here; the screen shows its own retry state above the list.
      throw AppException.backend(error);
    }
    return buildDocumentMatrix(rows: rows, documents: documents, heldRoles: heldRoles);
  }

  /// The class of vehicle the account rides, for reading the paper matrix.
  ///
  /// `captain_profiles.vehicle_class` is the column `role_docs_complete` reads.
  /// Null when it is not set — a captain who has not said what he drives — and
  /// the caller then reads the light set, exactly as the gate does.
  Future<String?> myVehicleClass() async {
    if (_demo) return null;
    try {
      final Map<String, dynamic>? row = await _db
          .from('captain_profiles')
          .select('vehicle_class')
          .eq('user_id', _uid)
          .maybeSingle();
      return Json.strOrNull(row?['vehicle_class']);
    } catch (_) {
      // The matrix is still readable without it: the light set is the gate's
      // own fallback, so a failed read asks for no more than the gate does.
      return null;
    }
  }

  /// Whether a requirement row applies to this account: a class-less row applies
  /// to everyone, a classed row only to that class of captain.
  bool rowAppliesToClass(String? rowClass, UserRole role, String? vehicleClass) {
    final String cls = (rowClass ?? '').trim();
    if (cls.isEmpty) return true;
    if (role != UserRole.captain) return true;
    return vehicleClassesFor(role, vehicleClass).contains(cls);
  }

  /// The papers each role owes, for a screen that has to show them before
  /// anybody holds the role: the picker. Read from `role_required_documents`, so
  /// what a card says a person must photograph is what the admin set — never a
  /// list baked into the app.
  Future<Map<UserRole, List<RoleDocumentSpec>>> requiredPapers() async {
    final Map<UserRole, List<RoleDocumentSpec>> out =
        <UserRole, List<RoleDocumentSpec>>{};
    if (_demo) {
      for (final MapEntry<UserRole, List<RoleDocumentSpec>> entry
          in kRoleDocumentSpecs.entries) {
        out[entry.key] = entry.value.where((RoleDocumentSpec s) => s.required).toList();
      }
      return out;
    }
    try {
      final List<dynamic> raw = await _db
          .from('role_required_documents')
          .select('role, doc_kind, side, required')
          .eq('required', true)
          .order('sort_order', ascending: true);
      for (final dynamic item in raw) {
        final Map<String, dynamic> row = Json.map(item);
        final UserRole? role = UserRole.values
            .where((UserRole r) => r.apiValue == Json.str(row['role']))
            .firstOrNull;
        final DocumentKind? kind = DocumentKind.values
            .where((DocumentKind k) => k.apiValue == Json.str(row['doc_kind']))
            .firstOrNull;
        if (role == null || kind == null) continue;
        final DocumentSide side =
            enumByName(DocumentSide.values, Json.str(row['side']), DocumentSide.single);
        final List<RoleDocumentSpec> list = out.putIfAbsent(role, () => <RoleDocumentSpec>[]);
        if (!list.any((RoleDocumentSpec s) => s.kind == kind && s.side == side)) {
          list.add(RoleDocumentSpec(kind, side));
        }
      }
    } catch (_) {
      return <UserRole, List<RoleDocumentSpec>>{};
    }
    return out;
  }

  /// Whether the roles this person just picked owe a paper at all.
  ///
  /// The form's primary button asks this before it promises «كمّل المستندات»: a
  /// passenger owes nothing, and sending him to a papers screen is a dead end.
  /// Read from `role_required_documents` with `required = true`, so a role whose
  /// papers the admin removed stops seeing the documents step.
  ///
  /// Null when the table could not be read — the caller keeps the documents step
  /// rather than promising a door nobody checked.
  Future<bool?> rolesOwePapers(List<UserRole> roles) async {
    if (roles.isEmpty) return null;
    if (_demo) {
      return roles.any((UserRole role) =>
          (kRoleDocumentSpecs[role] ?? const <RoleDocumentSpec>[])
              .any((RoleDocumentSpec spec) => spec.required));
    }
    try {
      final List<dynamic> rows = await _db
          .from('role_required_documents')
          .select('role')
          .eq('required', true)
          .inFilter('role', roles.map((UserRole r) => r.apiValue).toList())
          .limit(1);
      return rows.isNotEmpty;
    } catch (_) {
      return null;
    }
  }

  /// Captain flow entry point kept for the onboarding screen.
  Future<RoleActivationState> captainActivation() => roleActivation(UserRole.captain);

  /// Ensures the user has a role request row (pending) so the admin role review
  /// can see it. Never downgrades an existing role. The database function also
  /// syncs the role when its required documents are already complete.
  Future<void> requestRoleActivation([UserRole role = UserRole.captain]) async {
    if (_demo) return;
    try {
      await _db.rpc('activate_role', params: <String, dynamic>{'p_role': role.apiValue});
    } catch (_) {
      // Best-effort: the documents themselves are still saved.
    }
  }

  /// Compresses the picked file (quality 70, max 1600px) and uploads it to
  /// `documents/<uid>/<kind>-<side>-<timestamp>.jpg`, returning the storage path.
  Future<String> uploadDocument({
    required DocumentKind kind,
    required DocumentSide side,
    required XFile file,
  }) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return 'demo/${kind.apiValue}-${side.name}';
    }

    final compressor.CompressedImage compressed = await compressor.compressForUpload(file);
    final Uint8List bytes = compressed.bytes;
    if (bytes.lengthInBytes > maxBytes) {
      throw const AppException('حجم الصورة أكبر من 15 ميجابايت.', code: 'file_too_large');
    }
    final String ext = compressed.extension;
    final String mime = compressed.mimeType;
    final String path = '$_uid/${kind.apiValue}-${side.name}-${DateTime.now().millisecondsSinceEpoch}.$ext';
    try {
      await _db.storage.from('documents').uploadBinary(
            path,
            bytes,
            fileOptions: sb.FileOptions(contentType: mime, upsert: true),
          );
      return path;
    } catch (error) {
      throw AppException.backend(
        error,
        message: 'تعذّر رفع الصورة. ${AppException.from(error).message}',
      );
    }
  }

  // (removed: bytes now come from compressForUpload)


  /// Registers or replaces a document row. Status always returns to `pending`.
  Future<CaptainDocument> saveDocument({
    required DocumentKind kind,
    required DocumentSide side,
    String? storagePath,
    String? number,
    DateTime? expiresAt,
    UserRole role = UserRole.captain,
    /// The vehicle this paper belongs to. Null is the person's paper for the
    /// role — a licence, an ID, a selfie — and also every vehicle paper uploaded
    /// before `20270269` gave the row a vehicle.
    String? vehicleId,
    /// What the row says about itself. `missing` is for a number typed with no
    /// paper yet: the value is kept for prefill, and nothing downstream may
    /// read it as submitted.
    String status = 'pending',
  }) async {
    if (_demo) {
      final List<CaptainDocument> docs = DemoStore.instance.documents;
      final int index = docs.indexWhere((CaptainDocument d) => d.kind == kind && d.side == side);
      final CaptainDocument doc = CaptainDocument(
        id: index >= 0 ? docs[index].id : 'demo-${kind.apiValue}-${side.name}',
        kind: kind,
        side: side,
        fileUrl: storagePath,
        number: number,
        status: status == 'missing' ? DocumentStatus.missing : DocumentStatus.pending,
        expiresAt: expiresAt,
      );
      if (index >= 0) {
        docs[index] = doc;
      } else {
        docs.add(doc);
      }
      return doc;
    }

    final Map<String, dynamic> payload = <String, dynamic>{
      'user_id': _uid,
      'role': role.apiValue,
      'type': kind.apiValue,
      'side': side.name,
      'file_url': storagePath,
      'number': number,
      'status': status,
      'expires_at': expiresAt?.toIso8601String().split('T').first,
      'reject_reason': null,
      'vehicle_id': vehicleId,
    };
    try {
      // Read then write, not `upsert`: the uniqueness of a document row is now
      // two partial indexes (one for the person's papers, one per vehicle), and
      // PostgREST's `on_conflict` cannot name a partial index. The read also
      // says which row this replaces, which a bare upsert left to the server.
      final dynamic found = await _paperQuery(
        kind: kind,
        side: side,
        role: role,
        vehicleId: vehicleId,
      ).maybeSingle();
      final Map<String, dynamic>? existing =
          found == null ? null : Json.map(found);
      final Map<String, dynamic> row;
      if (existing != null) {
        row = Json.map(await _db
            .from('documents')
            .update(payload)
            .eq('id', Json.str(existing['id']))
            .eq('user_id', _uid)
            .select(_documentColumns)
            .single());
      } else {
        row = Json.map(await _db
            .from('documents')
            .insert(payload)
            .select(_documentColumns)
            .single());
      }
      return CaptainDocument.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر حفظ الوثيقة.');
    }
  }

  /// The one row a save replaces: the person's paper for this role, or this
  /// vehicle's paper when [vehicleId] is given.
  dynamic _paperQuery({
    required DocumentKind kind,
    required DocumentSide side,
    required UserRole role,
    String? vehicleId,
  }) {
    final dynamic base = _db
        .from('documents')
        .select('id')
        .eq('user_id', _uid)
        .eq('role', role.apiValue)
        .eq('type', kind.apiValue)
        .eq('side', side.name);
    return vehicleId == null
        ? base.isFilter('vehicle_id', null)
        : base.eq('vehicle_id', vehicleId);
  }

  Future<String?> signedUrl(String? path) async {
    if (path == null || path.isEmpty) return null;
    if (_demo || path.startsWith('demo/')) return null;
    try {
      return await _db.storage.from('documents').createSignedUrl(path, 3600);
    } catch (error, stack) {
      // `null` means "no link" to the caller, which renders the document as
      // missing and asks her to upload it again. A signing failure is not a
      // missing document, so it is logged with its cause.
      AppLogger.instance.error('document_signed_url_failed', error: error, stack: stack);
      return null;
    }
  }

  // ---------- vehicle ----------
  Future<VehicleInfo?> vehicle() async {
    final List<VehicleInfo> all = await vehicles();
    return all.isEmpty ? null : all.first;
  }

  /// Every registered vehicle, the active one first.
  Future<List<VehicleInfo>> vehicles() async {
    if (_demo) {
      final VehicleInfo? vehicle = DemoStore.instance.captain.vehicle;
      return vehicle == null ? <VehicleInfo>[] : <VehicleInfo>[vehicle];
    }
    final List<dynamic> rows = await _db
        .from('vehicles')
        .select(_vehicleColumns)
        .eq('captain_id', _uid)
        .order('is_active', ascending: false)
        .order('created_at', ascending: true);
    return rows.map((dynamic row) => VehicleInfo.fromMap(Json.map(row))).toList(growable: false);
  }

  Future<void> setActiveVehicle(String vehicleId) async {
    if (_demo) return;
    try {
      await _db.rpc('set_active_vehicle', params: <String, dynamic>{'p_vehicle': vehicleId});
    } catch (error) {
      throw AppException.backend(error, message: 'اعتمد المركبة أولًا ثم فعّلها للعمل.');
    }
  }

  Future<void> deactivateVehicle(String vehicleId) async {
    if (_demo) return;
    try {
      await _db
          .from('vehicles')
          .update(<String, dynamic>{'is_active': false})
          .eq('id', vehicleId)
          .eq('captain_id', _uid);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إلغاء تفعيل المركبة.');
    }
  }

  /// Sends the captain's gender + national ID paths for admin review.
  Future<void> submitGenderVerification({
    required String gender,
    required String idFrontPath,
    String? idBackPath,
    String? selfiePath,
  }) async {
    if (_demo) return;
    try {
      await _db.rpc('submit_gender_verification', params: <String, dynamic>{
        'p_gender': gender,
        'p_id_front': idFrontPath,
        'p_id_back': idBackPath,
        'p_selfie': selfiePath,
      });
    } catch (error, stack) {
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }

  /// Saves one vehicle. Without [vehicleId] the first existing vehicle is
  /// updated (onboarding), unless [create] asks for a new row.
  /// Returns the id of the row that was written, so a caller can attach that
  /// vehicle's papers to it. Null in demo mode, where there is no row.
  Future<String?> saveVehicle(
    Map<String, dynamic> payload, {
    String? vehicleId,
    bool create = false,
  }) async {
    if (_demo) return null;
    try {
      final Map<String, dynamic> data = <String, dynamic>{
        ...payload,
        'captain_id': _uid,
        'verified': false,
        'reject_reason': null,
      };
      if (vehicleId != null && vehicleId.isNotEmpty) {
        await _db.from('vehicles').update(data).eq('id', vehicleId).eq('captain_id', _uid);
        return vehicleId;
      }
      if (!create) {
        final Map<String, dynamic>? existing = await _db
            .from('vehicles')
            .select('id')
            .eq('captain_id', _uid)
            .order('created_at')
            .limit(1)
            .maybeSingle();
        if (existing != null) {
          await _db
              .from('vehicles')
              .update(data)
              .eq('id', Json.str(existing['id']))
              .eq('captain_id', _uid);
          return Json.str(existing['id']);
        }
      }
      final bool hasActive = (await vehicles()).any((VehicleInfo v) => v.isActive);
      final Map<String, dynamic> inserted = Json.map(
        await _db
            .from('vehicles')
            .insert(<String, dynamic>{
              ...data,
              'is_active': !hasActive,
            })
            .select('id')
            .single(),
      );
      return Json.str(inserted['id']);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر حفظ بيانات المركبة.');
    }
  }

  Future<void> saveCaptainBasics({
    String? experienceYears,
    String? fullName,
    String? nationality,
    DateTime? birthDate,
    String? gender,
    String? operatingGovernorateId,
  }) async {
    if (_demo) return;
    if (fullName != null || nationality != null || birthDate != null || gender != null) {
      await _db.from('users').update(<String, dynamic>{
        if (fullName != null) 'name': fullName,
        if (nationality != null) 'nationality': nationality,
        if (gender != null) 'gender': gender,
        'birth_date': birthDate?.toIso8601String().split('T').first,
      }).eq('id', _uid);
    }
    if (experienceYears != null || operatingGovernorateId != null) {
      await _db.from('captain_profiles').upsert(<String, dynamic>{
        'user_id': _uid,
        if (experienceYears != null) 'experience_years': int.tryParse(experienceYears) ?? 0,
        if (operatingGovernorateId != null) 'operating_governorate_id': operatingGovernorateId,
      }, onConflict: 'user_id');
    }
  }
}
