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
  UserRole.deliveryAgent: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    RoleDocumentSpec(DocumentKind.drivingLicense, DocumentSide.front, required: false),
  ],
  // A cook cooks at home and a shop owner runs a counter; both are one role,
  // and the honest minimum for either is that a person is behind the account:
  // a selfie and her national ID, the same two the rider and the guardian give.
  UserRole.cook: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    // Asked for, never a door: a home cook often has no certificate yet, and the
    // deadline on the application is where lateness is handled (20270205/6).
    RoleDocumentSpec(DocumentKind.healthCertificate, DocumentSide.single, required: false),
  ],
  UserRole.admin: <RoleDocumentSpec>[],
};

List<RoleDocumentSpec> roleDocumentSpecs(UserRole role) =>
    kRoleDocumentSpecs[role] ?? const <RoleDocumentSpec>[];

List<(DocumentKind, DocumentSide)> requiredRoleDocs(UserRole role) => roleDocumentSpecs(role)
    .where((RoleDocumentSpec spec) => spec.required)
    .map((RoleDocumentSpec spec) => (spec.kind, spec.side))
    .toList();
