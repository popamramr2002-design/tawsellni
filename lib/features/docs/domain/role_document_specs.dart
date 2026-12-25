import '../../../core/l10n/app_localizations.dart';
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
  String get labelKey => kind.labelKey;

  /// «بطاقة الرقم القومي — أمامي». The words come from the ARB, through the
  /// screen's localizations: this file used to carry them as literals.
  String titleOf(AppLocalizations l10n) => side == DocumentSide.single
      ? l10n.t(kind.labelKey)
      : '${l10n.t(kind.labelKey)} — ${l10n.t('docSide_${side.name}')}';
}

/// Fallback specs used when `role_required_documents` cannot be read (demo mode
/// or offline). The database table stays the source of truth in production.
const Map<UserRole, List<RoleDocumentSpec>> kRoleDocumentSpecs =
    <UserRole, List<RoleDocumentSpec>>{
  // A passenger owes nothing: `20270263` flipped the rider's three rows to
  // optional, because nothing needs them except asking for a female captain. The
  // fallback has to agree, or an offline rider is handed a papers step the table
  // does not ask for.
  UserRole.rider: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single, required: false),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front, required: false),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back, required: false),
  ],
  UserRole.captain: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    RoleDocumentSpec(DocumentKind.drivingLicense, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.drivingLicense, DocumentSide.back),
    RoleDocumentSpec(DocumentKind.vehicleLicense, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.vehicleLicense, DocumentSide.back),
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
    // The certificate is required in the table (the application still goes
    // through without it; the kitchen going live is what waits), and the
    // offline copy has to agree or a cook with no connection sees the old rule.
    RoleDocumentSpec(DocumentKind.healthCertificate, DocumentSide.single),
    // The declaration is a row like the others now (2027-01), and the offline
    // copy has to agree with the table or a cook with no connection is shown a
    // shorter list than the one he owes.
    RoleDocumentSpec(DocumentKind.foodSafetyDeclaration, DocumentSide.single),
],
  UserRole.deliveryAgent: <RoleDocumentSpec>[
    RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    // A courier drives: the licence is required here exactly as it is for a
    // captain, and a licence has two sides. The map used to list one side of it
    // as optional, which is what «مستنداتي» rendered for مندوب while the same
    // paper sat approved under his captain role.
    RoleDocumentSpec(DocumentKind.drivingLicense, DocumentSide.front),
    RoleDocumentSpec(DocumentKind.drivingLicense, DocumentSide.back),
  ],
  // A shop owner. The papers are whatever the operator sets in the panel for
  // this role — none are baked in here, because a merchant's obligations are a
  // policy decision and the panel is where policy lives.
  UserRole.merchant: <RoleDocumentSpec>[],
  UserRole.admin: <RoleDocumentSpec>[],
};

List<RoleDocumentSpec> roleDocumentSpecs(UserRole role) =>
    kRoleDocumentSpecs[role] ?? const <RoleDocumentSpec>[];

List<(DocumentKind, DocumentSide, bool)> requiredRoleDocs(UserRole role) => roleDocumentSpecs(role)
    .where((RoleDocumentSpec spec) => spec.required)
    .map((RoleDocumentSpec spec) => (spec.kind, spec.side, true))
    .toList();
