import '../../../../core/l10n/app_ar_strings.dart';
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
}

enum DocumentSide { front, back, single }

enum DocumentStatus { missing, pending, approved, rejected }

extension DocumentKindX on DocumentKind {
  String get label => switch (this) {
        DocumentKind.selfie => 'صورة شخصية',
        DocumentKind.nationalId => 'بطاقة الرقم القومي',
        DocumentKind.passport => 'جواز السفر',
        DocumentKind.policeRecord => 'شهادة حسن السير والسلوك (فيش)',
        DocumentKind.drivingLicense => 'رخصة القيادة',
        DocumentKind.vehicleLicense => 'رخصة المركبة',
        DocumentKind.vehiclePhoto => 'صورة المركبة ولوحة الأرقام',
        // The three papers a heavy vehicle class owes, and the cook's health
        // certificate, read their label from the ARB through the generated
        // fallback map. This entity has no BuildContext, and the alternative —
        // a literal here — is the hard-coded copy the i18n guard exists to stop.
        DocumentKind.healthCertificate => kArabicStrings['documentHealthCertificate']!,
        DocumentKind.commercialLicense => kArabicStrings['documentCommercialLicense']!,
        DocumentKind.licenseGrade => kArabicStrings['documentLicenseGrade']!,
      };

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
      };

  bool get isRequired => this != DocumentKind.policeRecord && this != DocumentKind.passport;

  bool get hasExpiry =>
      this == DocumentKind.drivingLicense || this == DocumentKind.vehicleLicense;

  bool get hasSides =>
      this == DocumentKind.nationalId ||
      this == DocumentKind.passport ||
      this == DocumentKind.drivingLicense ||
      this == DocumentKind.vehicleLicense;

  /// Shared identity documents count for every role of the same user.
  bool get isSharedAcrossRoles =>
      this == DocumentKind.selfie || this == DocumentKind.nationalId;
}

extension DocumentStatusX on DocumentStatus {
  String get label => switch (this) {
        DocumentStatus.missing => 'غير مرفوعة',
        DocumentStatus.pending => 'قيد المراجعة',
        DocumentStatus.approved => 'معتمدة',
        DocumentStatus.rejected => 'مرفوضة',
      };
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
  });

  final String id;
  final DocumentKind kind;
  final DocumentSide side;
  final String? fileUrl;
  final String? number;
  final DocumentStatus status;
  final String? rejectReason;
  final DateTime? expiresAt;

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
  });

  final DocumentKind kind;
  final DocumentSide side;
  final DocumentStatus status;
  final String? rejectReason;

  /// Role that holds the approved copy for shared docs (selfie, national ID).
  final String? fromRole;

  String get key => '${kind.apiValue}:${side.name}';
  String get label => side == DocumentSide.single
      ? kind.label
      : '${kind.label} — ${side == DocumentSide.front ? 'أمامي' : 'خلفي'}';

  RoleRequiredDoc copyWith({DocumentStatus? status}) => RoleRequiredDoc(
        kind,
        side,
        status ?? this.status,
        rejectReason: status == null ? rejectReason : null,
        fromRole: fromRole,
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
  });

  final String type;
  final String side;
  final String? role;
  final DocumentStatus status;
  final String? rejectReason;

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
  required List<(DocumentKind, DocumentSide)> requiredDocs,
  required List<RoleDocumentRow> documents,
  String? roleStatus,
}) {
  final List<RoleRequiredDoc> required = <RoleRequiredDoc>[];
  for (final (DocumentKind, DocumentSide) req in requiredDocs) {
    final DocumentKind kind = req.$1;
    final DocumentSide side = req.$2;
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
    required.add(RoleRequiredDoc(kind, side, status, rejectReason: reason, fromRole: fromRole));
  }

  final bool allRequiredApproved = required.isEmpty ||
      required.every((RoleRequiredDoc d) => d.status == DocumentStatus.approved);
  final bool needsUpload = required.any((RoleRequiredDoc d) =>
      d.status == DocumentStatus.missing || d.status == DocumentStatus.rejected);

  final RoleActivationStage stage;
  if (roleStatus == 'suspended') {
    stage = RoleActivationStage.suspended;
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
    (DocumentKind.vehicleLicense, DocumentSide.front),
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
