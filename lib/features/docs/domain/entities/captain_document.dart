import '../../../../core/utils/json_utils.dart';

enum DocumentKind {
  selfie,
  nationalId,
  passport,
  policeRecord,
  drivingLicense,
  vehicleLicense,
  vehiclePhoto,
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
      };

  String get apiValue => switch (this) {
        DocumentKind.selfie => 'selfie',
        DocumentKind.nationalId => 'national_id',
        DocumentKind.passport => 'passport',
        DocumentKind.policeRecord => 'police_record',
        DocumentKind.drivingLicense => 'driving_license',
        DocumentKind.vehicleLicense => 'vehicle_license',
        DocumentKind.vehiclePhoto => 'vehicle_photo',
      };

  bool get isRequired => this != DocumentKind.policeRecord && this != DocumentKind.passport;

  bool get hasExpiry =>
      this == DocumentKind.drivingLicense || this == DocumentKind.vehicleLicense;

  bool get hasSides =>
      this == DocumentKind.nationalId ||
      this == DocumentKind.passport ||
      this == DocumentKind.drivingLicense ||
      this == DocumentKind.vehicleLicense;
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

/// One required captain document, resolved for the activation gate.
class CaptainRequiredDoc {
  const CaptainRequiredDoc(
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
}

enum CaptainActivationStage { needsUpload, underReview, approved, suspended }

/// Result of checking the captain role documents: either open the captain
/// screen, wait for the admin review, or let the user upload missing/rejected docs.
class CaptainActivationState {
  const CaptainActivationState({
    required this.stage,
    required this.docs,
    this.roleStatus,
  });

  final CaptainActivationStage stage;
  final List<CaptainRequiredDoc> docs;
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

  CaptainRequiredDoc? find(DocumentKind kind, [DocumentSide side = DocumentSide.single]) {
    for (final CaptainRequiredDoc doc in docs) {
      if (doc.kind == kind && doc.side == side) return doc;
    }
    return null;
  }

  DocumentStatus statusOf(DocumentKind kind, [DocumentSide side = DocumentSide.single]) =>
      find(kind, side)?.status ?? DocumentStatus.missing;

  int get approvedCount =>
      docs.where((CaptainRequiredDoc d) => d.status == DocumentStatus.approved).length;

  int get pendingCount =>
      docs.where((CaptainRequiredDoc d) => d.status == DocumentStatus.pending).length;

  List<CaptainRequiredDoc> get rejectedDocs =>
      docs.where((CaptainRequiredDoc d) => d.status == DocumentStatus.rejected).toList();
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
