
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/image_compressor.dart' as compressor;
import '../../../core/utils/json_utils.dart';
import '../../captain/domain/entities/captain_models.dart';
import '../domain/entities/captain_document.dart';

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
      'id, type, side, file_url, number, status, reject_reason, expires_at, created_at';
  static const String _vehicleColumns =
      'id, type, brand, model, plate, color, year, chassis, motor, verified';

  static const int maxBytes = 5 * 1024 * 1024;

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

  /// Checks every required captain document (shared identity docs approved
  /// under another role count too) and returns what the app should do next:
  /// open the captain screen, show the under-review message, or show the form.
  Future<CaptainActivationState> captainActivation() async {
    if (_demo) {
      return CaptainActivationState(
        stage: CaptainActivationStage.needsUpload,
        docs: <CaptainRequiredDoc>[
          for (final (DocumentKind, DocumentSide) req in CaptainActivationState.requiredCaptainDocs)
            CaptainRequiredDoc(req.$1, req.$2, DocumentStatus.missing),
        ],
      );
    }
    try {
      final List<dynamic> rows = await _db
          .from('documents')
          .select('role, type, side, status, reject_reason')
          .eq('user_id', _uid);
      String? roleStatus;
      try {
        final Map<String, dynamic>? roleRow = await _db
            .from('user_roles')
            .select('status')
            .eq('user_id', _uid)
            .eq('role', 'captain')
            .maybeSingle();
        roleStatus = roleRow?['status'] as String?;
      } catch (_) {
        roleStatus = null;
      }

      final List<Map<String, dynamic>> docs = rows.map(Json.map).toList();
      final List<CaptainRequiredDoc> required = <CaptainRequiredDoc>[];
      for (final (DocumentKind, DocumentSide) req in CaptainActivationState.requiredCaptainDocs) {
        final List<Map<String, dynamic>> matches = docs
            .where((Map<String, dynamic> d) =>
                d['type'] == req.$1.apiValue && d['side'] == req.$2.name)
            .toList();
        Map<String, dynamic>? chosen;
        for (final Map<String, dynamic> d in matches) {
          if (d['status'] == 'approved') {
            chosen = d;
            break;
          }
        }
        if (chosen == null) {
          for (final Map<String, dynamic> d in matches) {
            if (d['status'] == 'pending') {
              chosen = d;
              break;
            }
          }
        }
        if (chosen == null) {
          for (final Map<String, dynamic> d in matches) {
            if (d['status'] == 'rejected') {
              chosen = d;
              break;
            }
          }
        }

        DocumentStatus status = DocumentStatus.missing;
        String? reason;
        String? fromRole;
        if (chosen != null) {
          status = enumByName(DocumentStatus.values, chosen['status'], DocumentStatus.missing);
          if (status == DocumentStatus.rejected) {
            reason = Json.strOrNull(chosen['reject_reason']);
          }
          final String chosenRole = Json.str(chosen['role']);
          final bool shared = req.$1 == DocumentKind.selfie || req.$1 == DocumentKind.nationalId;
          if (shared && status == DocumentStatus.approved && chosenRole.isNotEmpty && chosenRole != 'captain') {
            fromRole = chosenRole;
          }
        }
        required.add(CaptainRequiredDoc(
          req.$1,
          req.$2,
          status,
          rejectReason: reason,
          fromRole: fromRole,
        ));
      }

      // Extra captain documents that were uploaded (e.g. the back side of a
      // licence) still count: none may stay rejected or pending if the user is
      // to be moved straight to the captain screen. Optional docs are ignored.
      final Set<String> requiredKeys = required.map((CaptainRequiredDoc d) => d.key).toSet();
      for (final Map<String, dynamic> d in docs) {
        if (Json.str(d['role']) != 'captain') continue;
        final String type = Json.str(d['type']);
        final String sideName = Json.str(d['side']);
        if (type == DocumentKind.passport.apiValue || type == DocumentKind.policeRecord.apiValue) {
          continue;
        }
        final String key = '$type:$sideName';
        if (requiredKeys.contains(key)) continue;
        final DocumentStatus status = enumByName(DocumentStatus.values, d['status'], DocumentStatus.missing);
        if (status == DocumentStatus.missing) continue;
        final DocumentKind? kind = DocumentKind.values
            .where((DocumentKind k) => k.apiValue == type)
            .firstOrNull;
        if (kind == null) continue;
        final DocumentSide side = enumByName(DocumentSide.values, sideName, DocumentSide.single);
        required.add(CaptainRequiredDoc(
          kind,
          side,
          status,
          rejectReason: status == DocumentStatus.rejected ? Json.strOrNull(d['reject_reason']) : null,
        ));
        requiredKeys.add(key);
      }

      final bool allApproved =
          required.every((CaptainRequiredDoc d) => d.status == DocumentStatus.approved);
      final bool needsUpload = required.any((CaptainRequiredDoc d) =>
          d.status == DocumentStatus.missing || d.status == DocumentStatus.rejected);
      final CaptainActivationStage stage;
      if (roleStatus == 'suspended') {
        stage = CaptainActivationStage.suspended;
      } else if (allApproved) {
        stage = CaptainActivationStage.approved;
      } else if (needsUpload) {
        stage = CaptainActivationStage.needsUpload;
      } else {
        stage = CaptainActivationStage.underReview;
      }
      return CaptainActivationState(stage: stage, docs: required, roleStatus: roleStatus);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل حالة المستندات. تحقق من الاتصال.');
    }
  }

  /// Ensures the user has a captain role request row (pending) so the admin
  /// role review can see it. Never downgrades an existing role.
  Future<void> requestRoleActivation() async {
    if (_demo) return;
    try {
      await _db.rpc('activate_role', params: <String, dynamic>{'p_role': 'captain'});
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
      throw const AppException('حجم الصورة أكبر من 5 ميجابايت.', code: 'file_too_large');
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
      throw AppException.backend(error, message: 'تعذّر رفع الصورة. تحقّق من الاتصال.');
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
        status: DocumentStatus.pending,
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
      'role': 'captain',
      'type': kind.apiValue,
      'side': side.name,
      'file_url': storagePath,
      'number': number,
      'status': 'pending',
      'expires_at': expiresAt?.toIso8601String().split('T').first,
      'reject_reason': null,
    };
    try {
      final Map<String, dynamic> row = Json.map(
        await _db
            .from('documents')
            .upsert(payload, onConflict: 'user_id,role,type,side')
            .select(_documentColumns)
            .single(),
      );
      return CaptainDocument.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر حفظ الوثيقة.');
    }
  }

  Future<String?> signedUrl(String? path) async {
    if (path == null || path.isEmpty) return null;
    if (_demo || path.startsWith('demo/')) return null;
    try {
      return await _db.storage.from('documents').createSignedUrl(path, 3600);
    } catch (_) {
      return null;
    }
  }

  // ---------- vehicle ----------
  Future<VehicleInfo?> vehicle() async {
    if (_demo) return DemoStore.instance.captain.vehicle;
    final Map<String, dynamic>? row = await _db
        .from('vehicles')
        .select(_vehicleColumns)
        .eq('captain_id', _uid)
        .maybeSingle();
    return row == null ? null : VehicleInfo.fromMap(row);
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
    } catch (error) {
      throw AppException.backend(error);
    }
  }

  Future<void> saveVehicle(Map<String, dynamic> payload) async {
    if (_demo) return;
    try {
      await _db.from('vehicles').upsert(<String, dynamic>{
        ...payload,
        'captain_id': _uid,
      }, onConflict: 'captain_id');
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
