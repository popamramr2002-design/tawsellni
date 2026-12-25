import '../../auth/domain/entities/app_user.dart';
import 'entities/captain_document.dart';

/// One document row for a role. [required] mirrors `role_required_documents`:
/// optional rows can be uploaded but never block the role from being approved.
class RoleDocumentSpec {
  const RoleDocumentSpec(this.kind, this.side, {this.required = true});

  final DocumentKind kind;
  final DocumentSide side;
  final bool required;

  String get key => '${kind.apiValue}:${side.name}';
  String get label => kind.label;
  String get sideLabel => side == DocumentSide.single
      ? ''
      : (side == DocumentSide.front ? 'أمامي' : 'خلفي');
  String get title => sideLabel.isEmpty ? label : '$label — $sideLabel';
}

/// Fallback specs used when `role_required_documents` cannot be read (demo mode
/// or offline). The database table stays the source of truth in production.
const Map<UserRole, List<RoleDocumentSpec>> kRoleDocumentSpecs =
    <UserRole, List<RoleDocumentSpec>>{
  UserRole.rider: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
  ],
  UserRole.captain: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    RoleDocumentSpec(DocumentKind.drivingLicense, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.vehicleLicense, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.vehiclePhoto, DocumentSide.single),
  ],
  UserRole.artisan: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    RoleDocumentSpec(DocumentKind.policeRecord, DocumentSide.single, required: false),
  ],
  UserRole.guardian: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
  ],
  // A home cook, and nothing more than that: her ID, and a health certificate
  // she is asked for but not stopped for (20270218 seeds both; this map is what
  // the screen renders, so without this entry a cook was shown no documents at
  // all while the database said two were required).
  UserRole.cook: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    RoleDocumentSpec(DocumentKind.healthCertificate, DocumentSide.single,
        required: false),
  ],
  UserRole.deliveryAgent: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    RoleDocumentSpec(DocumentKind.drivingLicense, DocumentSide.front, required: false),
  ],
  UserRole.admin: <RoleDocumentSpec>[],
};

List<RoleDocumentSpec> roleDocumentSpecs(UserRole role) =>
    kRoleDocumentSpecs[role] ?? const <RoleDocumentSpec>[];

List<(DocumentKind, DocumentSide)> requiredRoleDocs(UserRole role) => roleDocumentSpecs(role)
    .where((RoleDocumentSpec spec) => spec.required)
    .map((RoleDocumentSpec spec) => (spec.kind, spec.side))
    .toList();
