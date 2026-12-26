import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/utils/json_utils.dart';

enum DocumentKind {
  selfie,
  nationalId,
  passport,
  policeRecord,
  drivingLicense,
  vehicleLicense,
  vehiclePhoto,
  // 20270218 seeds this for a cook and does not require it: a home cook often
  // has none yet, so it is asked for with a deadline rather than a door. It was
  // in the database and nowhere in the app, so no screen could ever show it.
  healthCertificate,
  // A heavy vehicle class owes these on top of the core papers (20270233 seeds
  // them per class). They were in the enum in the database and not in this one,
  // so the rows were read and thrown away.
  commercialLicense,
  licenseGrade,
  // The two papers a shop owes: its commercial register and its tax card. Both
  // are rows in `role_required_documents` like every other paper — the app only
  // has to know the kind exists, or `documentMatrix` skips the row and the
  // merchant sees an empty screen.
  taxCard,
  // The cook's declaration: a row in `role_required_documents` (20270217 keeps
  // the words and the acceptance, this is the row the matrix asks for). Without
  // it here `documentMatrix` skips the row and the form never asks.
  foodSafetyDeclaration,
}

enum DocumentSide { front, back, single }

enum DocumentStatus { missing, pending, approved, rejected }

extension DocumentKindX on DocumentKind {
  /// The ARB key for this kind's name. The entity has no `BuildContext`, and the
  /// guard test refuses new Arabic here: the words live in `app_ar.arb` under
  /// `docKind_<apiValue>`, so a screen says `l10n.t(kind.labelKey)`.
  String get labelKey => 'docKind_$apiValue';

  String get apiValue => switch (this) {
        DocumentKind.selfie => 'selfie',
        DocumentKind.nationalId => 'national_id',
        DocumentKind.passport => 'passport',
        DocumentKind.policeRecord => 'police_record',
        DocumentKind.drivingLicense => 'driving_license',
        DocumentKind.vehicleLicense => 'vehicle_license',
        DocumentKind.vehiclePhoto => 'vehicle_photo',
        DocumentKind.healthCertificate => 'health_certificate',
        DocumentKind.commercialLicense => 'commercial_license',
        DocumentKind.licenseGrade => 'license_grade',
        DocumentKind.taxCard => 'tax_card',
        DocumentKind.foodSafetyDeclaration => 'food_safety_declaration',
      };

  bool get isRequired => this != DocumentKind.policeRecord && this != DocumentKind.passport;

  bool get hasExpiry =>
      this == DocumentKind.drivingLicense ||
      this == DocumentKind.vehicleLicense ||
      this == DocumentKind.taxCard;

  bool get hasSides =>
      this == DocumentKind.nationalId ||
      this == DocumentKind.passport ||
      this == DocumentKind.drivingLicense ||
      this == DocumentKind.vehicleLicense;

  /// Shared identity documents count for every role of the same user.
  /// Papers that belong to the person, not to one of his roles: they are
  /// uploaded once and count everywhere.
  ///
  /// The driving licence belongs here. It did not, so a captain's approved
  /// licence was invisible to his مندوب role and «مستنداتي» asked him to upload
  /// a paper he had already had approved — while the photo and the national ID
  /// next to it were correctly marked as counted from the captain role.
  bool get isSharedAcrossRoles =>
      this == DocumentKind.selfie ||
      this == DocumentKind.nationalId ||
      this == DocumentKind.drivingLicense;
}

extension DocumentStatusX on DocumentStatus {
  String get labelKey => 'docStatus_${name}';
}

class CaptainDocument {
  const CaptainDocument({
    required this.id,
    required this.kind,
    this.side = DocumentSide.single,
    this.fileUrl,
    this.number,
    this.status = DocumentStatus.missing,
    this.rejectReason,
    this.expiresAt,
    this.vehicleId,
  });

  final String id;
  final DocumentKind kind;
  final DocumentSide side;
  final String? fileUrl;
  final String? number;
  final DocumentStatus status;
  final String? rejectReason;
  final DateTime? expiresAt;

  /// The vehicle this paper belongs to, when it belongs to one. Null is the
  /// person's paper for the role — and every vehicle paper uploaded before
  /// `20270269` gave the row a vehicle.
  final String? vehicleId;

  bool get isExpired => expiresAt != null && expiresAt!.isBefore(DateTime.now());
  bool get expiringSoon =>
      expiresAt != null && expiresAt!.difference(DateTime.now()).inDays <= 7 && !isExpired;

  String get key => '${kind.apiValue}:${side.name}';

  factory CaptainDocument.fromMap(Map<String, dynamic> map) => CaptainDocument(
        id: Json.str(map['id']),
        kind: DocumentKind.values.firstWhere(
          (DocumentKind k) => k.apiValue == Json.str(map['type']),
          orElse: () => DocumentKind.selfie,
        ),
        side: enumByName(DocumentSide.values, map['side'], DocumentSide.single),
        fileUrl: Json.strOrNull(map['file_url']),
        number: Json.strOrNull(map['number']),
        status: enumByName(DocumentStatus.values, map['status'], DocumentStatus.missing),
        rejectReason: Json.strOrNull(map['reject_reason']),
        expiresAt: Json.dateOrNull(map['expires_at']),
        vehicleId: Json.strOrNull(map['vehicle_id']),
      );
}

/// One required document, resolved for a role activation gate.
class RoleRequiredDoc {
  const RoleRequiredDoc(
    this.kind,
    this.side,
    this.status, {
    this.rejectReason,
    this.fromRole,
    this.required = true,
  });

  final DocumentKind kind;
  final DocumentSide side;
  final DocumentStatus status;

  /// Whether the role cannot be completed without this paper, as
  /// `role_required_documents.required` says. The panel edits that column, so
  /// the row decides and the constant map is only the offline fallback — a
  /// panel toggle the app ignored would be the same defect as a save that
  /// nobody reads.
  final bool required;
  final String? rejectReason;

  /// Role that holds the approved copy for shared docs (selfie, national ID).
  final String? fromRole;

  String get key => '${kind.apiValue}:${side.name}';

  /// The document's name in her language: the kind, and which side of it when it
  /// has two. Both come from the ARB, through the caller's localizations.
  String labelOf(AppLocalizations l10n) => side == DocumentSide.single
      ? l10n.t(kind.labelKey)
      : '${l10n.t(kind.labelKey)} — ${l10n.t('docSide_${side.name}')}';

  RoleRequiredDoc copyWith({DocumentStatus? status}) => RoleRequiredDoc(
        kind,
        side,
        status ?? this.status,
        rejectReason: status == null ? rejectReason : null,
        fromRole: fromRole,
        required: required,
      );
}

enum RoleActivationStage { needsUpload, underReview, approved, suspended }

/// Raw document row used by [resolveRoleActivation]. One row per
/// `documents` record; [role] is null for legacy rows created before roles.
class RoleDocumentRow {
  const RoleDocumentRow({
    required this.type,
    required this.side,
    required this.role,
    required this.status,
    this.rejectReason,
    this.fileUrl,
  });

  final String type;
  final String side;
  final String? role;
  final DocumentStatus status;
  final String? rejectReason;

  /// Where the uploaded image lives, so the screen can show the paper itself
  /// rather than a tick that claims there is one.
  final String? fileUrl;

  String get effectiveRole {
    final String value = (role ?? '').trim();
    return value.isEmpty ? 'captain' : value;
  }
}

/// Resolves a role gate from its required documents and every document row of
/// the user. Shared identity documents (selfie, national ID) count for every
/// role; role-specific documents only count for the role that owns them.
RoleActivationState resolveRoleActivation({
  required String role,
  required List<(DocumentKind, DocumentSide, bool)> requiredDocs,
  required List<RoleDocumentRow> documents,
  String? roleStatus,
}) {
  final List<RoleRequiredDoc> required = <RoleRequiredDoc>[];
  for (final (DocumentKind, DocumentSide, bool) req in requiredDocs) {
    final DocumentKind kind = req.$1;
    final DocumentSide side = req.$2;
    final bool isRequired = req.$3;
    final bool shared = kind.isSharedAcrossRoles;
    final List<RoleDocumentRow> matches = documents
        .where((RoleDocumentRow d) =>
            d.type == kind.apiValue &&
            d.side == side.name &&
            (shared || d.effectiveRole == role))
        .toList();
    RoleDocumentRow? chosen;
    for (final RoleDocumentRow d in matches) {
      if (d.status == DocumentStatus.approved) {
        chosen = d;
        break;
      }
    }
    chosen ??= matches.where((RoleDocumentRow d) => d.status == DocumentStatus.pending).firstOrNull;
    chosen ??= matches.where((RoleDocumentRow d) => d.status == DocumentStatus.rejected).firstOrNull;

    DocumentStatus status = DocumentStatus.missing;
    String? reason;
    String? fromRole;
    if (chosen != null) {
      status = chosen.status;
      if (status == DocumentStatus.rejected) reason = chosen.rejectReason;
      if (shared && status == DocumentStatus.approved && chosen.effectiveRole != role) {
        fromRole = chosen.effectiveRole;
      }
    }
    required.add(RoleRequiredDoc(kind, side, status,
        rejectReason: reason, fromRole: fromRole, required: isRequired));
  }

  // Only a paper the admin marked required may hold a role back. The optional
  // ones are still listed — they are worth uploading — but «الالتزام هيحدده
  // الادمن» means their absence is not the person's fault and not a door.
  final List<RoleRequiredDoc> blocking =
      required.where((RoleRequiredDoc d) => d.required).toList();
  final bool allRequiredApproved = blocking.isEmpty ||
      blocking.every((RoleRequiredDoc d) => d.status == DocumentStatus.approved);
  final bool needsUpload = blocking.any((RoleRequiredDoc d) =>
      d.status == DocumentStatus.missing || d.status == DocumentStatus.rejected);

  final RoleActivationStage stage;
  if (roleStatus == 'suspended') {
    stage = RoleActivationStage.suspended;
  } else if (roleStatus == 'pending') {
    // Waiting on a person, not on a paper: a queue is answered by «تحت
    // المراجعة». It only becomes «محتاج ترفع» when a required paper really is
    // missing, because then uploading is the one thing that helps.
    stage = needsUpload
        ? RoleActivationStage.needsUpload
        : RoleActivationStage.underReview;
  } else if (roleStatus == 'approved' || allRequiredApproved) {
    stage = RoleActivationStage.approved;
  } else if (needsUpload) {
    stage = RoleActivationStage.needsUpload;
  } else {
    stage = RoleActivationStage.underReview;
  }
  return RoleActivationState(
    role: role,
    stage: stage,
    docs: required,
    roleStatus: roleStatus,
  );
}

/// Result of checking a role's documents: open the role screen, wait for the
/// admin review, or let the user upload missing/rejected documents.
class RoleActivationState {
  const RoleActivationState({
    this.role = 'captain',
    required this.stage,
    required this.docs,
    this.roleStatus,
  });

  final String role;
  final RoleActivationStage stage;
  final List<RoleRequiredDoc> docs;
  final String? roleStatus;

  static const List<(DocumentKind, DocumentSide)> requiredCaptainDocs =
      <(DocumentKind, DocumentSide)>[
    (DocumentKind.selfie, DocumentSide.single),
    (DocumentKind.nationalId, DocumentSide.front),
    (DocumentKind.nationalId, DocumentSide.back),
    (DocumentKind.drivingLicense, DocumentSide.front),
    (DocumentKind.drivingLicense, DocumentSide.back),
    (DocumentKind.vehicleLicense, DocumentSide.front),
    (DocumentKind.vehicleLicense, DocumentSide.back),
    (DocumentKind.vehiclePhoto, DocumentSide.single),
  ];

  RoleRequiredDoc? find(DocumentKind kind, [DocumentSide side = DocumentSide.single]) {
    for (final RoleRequiredDoc doc in docs) {
      if (doc.kind == kind && doc.side == side) return doc;
    }
    return null;
  }

  DocumentStatus statusOf(DocumentKind kind, [DocumentSide side = DocumentSide.single]) =>
      find(kind, side)?.status ?? DocumentStatus.missing;

  int get approvedCount =>
      docs.where((RoleRequiredDoc d) => d.status == DocumentStatus.approved).length;

  int get pendingCount =>
      docs.where((RoleRequiredDoc d) => d.status == DocumentStatus.pending).length;

  List<RoleRequiredDoc> get rejectedDocs =>
      docs.where((RoleRequiredDoc d) => d.status == DocumentStatus.rejected).toList();

  bool get hasMissingOrRejected => docs.any((RoleRequiredDoc d) =>
      d.status == DocumentStatus.missing || d.status == DocumentStatus.rejected);
}

/// Aggregate used by the onboarding screens and the admin review queue.
class DocumentSummary {
  const DocumentSummary({
    required this.documents,
    required this.requiredCount,
    required this.approvedCount,
    required this.pendingCount,
    required this.missingCount,
    required this.rejectedCount,
  });

  final List<CaptainDocument> documents;
  final int requiredCount;
  final int approvedCount;
  final int pendingCount;
  final int missingCount;
  final int rejectedCount;

  double get completion =>
      requiredCount == 0 ? 0 : ((approvedCount + pendingCount) / requiredCount).clamp(0, 1);

  int get completionPercent => (completion * 100).round();

  bool get allApproved => requiredCount > 0 && approvedCount >= requiredCount;

  /// Documents that still need the captain's action (used for the profile badge).
  int get pendingOrMissing => pendingCount + missingCount + rejectedCount;

  CaptainDocument? find(DocumentKind kind, [DocumentSide side = DocumentSide.single]) {
    for (final CaptainDocument doc in documents) {
      if (doc.kind == kind && doc.side == side) return doc;
    }
    return null;
  }

  DocumentStatus statusOf(DocumentKind kind, [DocumentSide side = DocumentSide.single]) =>
      find(kind, side)?.status ?? DocumentStatus.missing;

  factory DocumentSummary.from(List<CaptainDocument> documents) {
    const Set<DocumentKind> required = <DocumentKind>{
      DocumentKind.selfie,
      DocumentKind.nationalId,
      DocumentKind.drivingLicense,
      DocumentKind.vehicleLicense,
      DocumentKind.vehiclePhoto,
    };
    int requiredCount = 0;
    int approved = 0;
    int pending = 0;
    int missing = 0;
    int rejected = 0;

    for (final DocumentKind kind in required) {
      final Iterable<CaptainDocument> docs = documents.where((CaptainDocument d) => d.kind == kind);
      if (docs.isEmpty) {
        requiredCount++;
        missing++;
        continue;
      }
      for (final CaptainDocument doc in docs) {
        requiredCount++;
        switch (doc.status) {
          case DocumentStatus.approved:
            approved++;
          case DocumentStatus.pending:
            pending++;
          case DocumentStatus.missing:
            missing++;
          case DocumentStatus.rejected:
            rejected++;
        }
      }
    }

    return DocumentSummary(
      documents: documents,
      requiredCount: requiredCount,
      approvedCount: approved,
      pendingCount: pending,
      missingCount: missing,
      rejectedCount: rejected,
    );
  }
}
