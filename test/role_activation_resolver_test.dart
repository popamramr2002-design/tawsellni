import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';

RoleDocumentRow _row(
  String type,
  String side,
  String role,
  DocumentStatus status, {
  String? reason,
}) =>
    RoleDocumentRow(
      type: type,
      side: side,
      role: role,
      status: status,
      rejectReason: reason,
    );

void main() {
  group('role document specs', () {
    test('only required rows gate a role; optional rows are excluded', () {
      // A passenger owes nothing: 20270263 made the rider's papers optional, and
      // the fallback list agrees with the table.
      expect(requiredRoleDocs(UserRole.rider), isEmpty);
      expect(
        roleDocumentSpecs(UserRole.rider).every((RoleDocumentSpec s) => !s.required),
        isTrue,
      );
      expect(requiredRoleDocs(UserRole.guardian).length, 3);
      // Both licences have two sides, so the captain owes eight papers and the
      // delivery agent owes five: his licence is required now, front and back.
      expect(requiredRoleDocs(UserRole.captain).length, 8);
      // police_record (artisan) is still optional.
      expect(requiredRoleDocs(UserRole.artisan).length, 3);
      expect(requiredRoleDocs(UserRole.deliveryAgent).length, 5);
      expect(
        roleDocumentSpecs(UserRole.artisan).any(
          (RoleDocumentSpec s) => s.kind == DocumentKind.policeRecord && !s.required,
        ),
        isTrue,
      );
      // A courier drives: his licence is required, and it has two sides.
      expect(
        roleDocumentSpecs(UserRole.deliveryAgent)
            .where((RoleDocumentSpec s) => s.kind == DocumentKind.drivingLicense)
            .every((RoleDocumentSpec s) => s.required),
        isTrue,
      );
    });
  });

  group('resolveRoleActivation — shared documents', () {
    final List<RoleDocumentRow> approvedCaptainDocs = <RoleDocumentRow>[
      _row('selfie', 'single', 'captain', DocumentStatus.approved),
      _row('national_id', 'front', 'captain', DocumentStatus.approved),
      _row('national_id', 'back', 'captain', DocumentStatus.approved),
      _row('driving_license', 'front', 'captain', DocumentStatus.approved),
      _row('driving_license', 'back', 'captain', DocumentStatus.approved),
      _row('vehicle_license', 'front', 'captain', DocumentStatus.approved),
      _row('vehicle_license', 'back', 'captain', DocumentStatus.approved),
      _row('vehicle_photo', 'single', 'captain', DocumentStatus.approved),
    ];

    test('captain identity docs count once for rider, guardian, artisan and delivery', () {
      for (final UserRole role in <UserRole>[
        UserRole.rider,
        UserRole.guardian,
        UserRole.artisan,
        UserRole.deliveryAgent,
      ]) {
        final RoleActivationState state = resolveRoleActivation(
          role: role.apiValue,
          // Every row the role lists, optional ones included: the point here is
          // that a shared paper satisfies a row whichever role it was uploaded
          // under.
          requiredDocs: <(DocumentKind, DocumentSide, bool)>[
            for (final RoleDocumentSpec spec in roleDocumentSpecs(role))
              (spec.kind, spec.side, spec.required),
          ],
          documents: approvedCaptainDocs,
          roleStatus: 'approved',
        );
        expect(state.stage, RoleActivationStage.approved, reason: role.label);
        // Every paper the role requires is approved, and it was the captain's
        // upload that approved it. An optional row may still be empty.
        expect(
          state.docs
              .where((RoleRequiredDoc d) => d.required)
              .every((RoleRequiredDoc d) => d.status == DocumentStatus.approved),
          isTrue,
        );
        expect(
          state.docs
              .where((RoleRequiredDoc d) =>
                  d.required && d.status == DocumentStatus.approved)
              .every((RoleRequiredDoc d) => d.fromRole == 'captain'),
          isTrue,
          reason: '${role.label} should show the docs are fulfilled by captain',
        );
      }
    });

    test('the same papers do not open a role still waiting on a person', () {
      // مندوب is the one role whose row stays `pending` until an admin answers
      // it. Complete papers are not an approval, and the screen must say so.
      final RoleActivationState state = resolveRoleActivation(
        role: UserRole.deliveryAgent.apiValue,
        requiredDocs: requiredRoleDocs(UserRole.deliveryAgent),
        documents: approvedCaptainDocs,
        roleStatus: 'pending',
      );
      expect(state.stage, RoleActivationStage.underReview);
    });

    test('shared docs pending under another role put the role under review', () {
      // A role that does owe these papers — a passenger owes none, so he is not
      // the case this test is about.
      final RoleActivationState state = resolveRoleActivation(
        role: 'guardian',
        requiredDocs: requiredRoleDocs(UserRole.guardian),
        documents: <RoleDocumentRow>[
          _row('selfie', 'single', 'captain', DocumentStatus.approved),
          _row('national_id', 'front', 'captain', DocumentStatus.pending),
          _row('national_id', 'back', 'captain', DocumentStatus.approved),
        ],
        roleStatus: 'pending',
      );
      expect(state.stage, RoleActivationStage.underReview);
      expect(state.approvedCount, 2);
      expect(state.pendingCount, 1);
    });

    test('role-specific docs do not leak across roles', () {
      final RoleActivationState state = resolveRoleActivation(
        role: 'captain',
        requiredDocs: requiredRoleDocs(UserRole.captain),
        documents: <RoleDocumentRow>[
          ...approvedCaptainDocs.where((RoleDocumentRow d) =>
              d.type != 'vehicle_license' || d.side != 'front'),
          // A vehicle licence approved under another role must not satisfy the
          // captain: it belongs to a vehicle, not to the person.
          _row('vehicle_license', 'front', 'rider', DocumentStatus.approved),
        ],
        roleStatus: 'pending',
      );
      expect(state.stage, RoleActivationStage.needsUpload);
      expect(state.statusOf(DocumentKind.vehicleLicense, DocumentSide.front),
          DocumentStatus.missing);
    });

    test('a rejected document keeps its reason and needs a re-upload', () {
      final RoleActivationState state = resolveRoleActivation(
        role: 'guardian',
        requiredDocs: requiredRoleDocs(UserRole.guardian),
        documents: <RoleDocumentRow>[
          _row('selfie', 'single', 'guardian', DocumentStatus.approved),
          _row('national_id', 'front', 'guardian', DocumentStatus.rejected,
              reason: 'الصورة غير واضحة'),
          _row('national_id', 'back', 'guardian', DocumentStatus.approved),
        ],
        roleStatus: 'pending',
      );
      expect(state.stage, RoleActivationStage.needsUpload);
      expect(state.rejectedDocs.length, 1);
      expect(
        state.rejectedDocs.single.labelOf(
          const AppLocalizations(AppLocalizations.arabic, kArabicStrings),
        ),
        'بطاقة الرقم القومي — أمامي',
      );
      expect(state.rejectedDocs.single.rejectReason, 'الصورة غير واضحة');
    });

    test('approved status wins over an older rejected attempt', () {
      final RoleActivationState state = resolveRoleActivation(
        role: 'rider',
        requiredDocs: requiredRoleDocs(UserRole.rider),
        documents: <RoleDocumentRow>[
          _row('selfie', 'single', 'rider', DocumentStatus.rejected, reason: 'قديمة'),
          _row('selfie', 'single', 'rider', DocumentStatus.approved),
          _row('national_id', 'front', 'rider', DocumentStatus.approved),
          _row('national_id', 'back', 'rider', DocumentStatus.approved),
        ],
      );
      expect(state.stage, RoleActivationStage.approved);
      expect(state.rejectedDocs, isEmpty);
    });

    test('suspended role stays blocked even when documents are approved', () {
      final RoleActivationState state = resolveRoleActivation(
        role: 'delivery_agent',
        requiredDocs: requiredRoleDocs(UserRole.deliveryAgent),
        documents: approvedCaptainDocs,
        roleStatus: 'suspended',
      );
      expect(state.stage, RoleActivationStage.suspended);
    });

    test('an admin-approved role opens even before documents are uploaded', () {
      final RoleActivationState state = resolveRoleActivation(
        role: 'captain',
        requiredDocs: requiredRoleDocs(UserRole.captain),
        documents: const <RoleDocumentRow>[],
        roleStatus: 'approved',
      );
      expect(state.stage, RoleActivationStage.approved);
    });
  });

  group('the admin decides what is required', () {
    test('a role whose papers are all optional opens with none of them', () {
      final RoleActivationState state = resolveRoleActivation(
        role: 'merchant',
        requiredDocs: <(DocumentKind, DocumentSide, bool)>[
          (DocumentKind.commercialLicense, DocumentSide.single, false),
          (DocumentKind.taxCard, DocumentSide.single, false),
        ],
        documents: const <RoleDocumentRow>[],
        roleStatus: null,
      );
      expect(state.stage, RoleActivationStage.approved);
      // Still listed, so the screen can ask for them without blocking.
      expect(state.docs, hasLength(2));
      expect(state.docs.every((RoleRequiredDoc d) => !d.required), isTrue);
    });

    test('an optional paper that is missing does not hold a role back', () {
      final RoleActivationState state = resolveRoleActivation(
        role: 'artisan',
        requiredDocs: <(DocumentKind, DocumentSide, bool)>[
          (DocumentKind.selfie, DocumentSide.single, true),
          (DocumentKind.policeRecord, DocumentSide.single, false),
        ],
        documents: <RoleDocumentRow>[
          _row('selfie', 'single', 'artisan', DocumentStatus.approved),
        ],
        roleStatus: 'approved',
      );
      expect(state.stage, RoleActivationStage.approved);
      expect(state.statusOf(DocumentKind.policeRecord, DocumentSide.single),
          DocumentStatus.missing);
    });

    test('a role waiting on a person says under review, not «upload»', () {
      final RoleActivationState state = resolveRoleActivation(
        role: 'delivery_agent',
        requiredDocs: <(DocumentKind, DocumentSide, bool)>[
          (DocumentKind.selfie, DocumentSide.single, true),
          (DocumentKind.nationalId, DocumentSide.front, false),
        ],
        documents: <RoleDocumentRow>[
          _row('selfie', 'single', 'delivery_agent', DocumentStatus.approved),
        ],
        roleStatus: 'pending',
      );
      expect(state.stage, RoleActivationStage.underReview);
    });

    test('but a missing required paper still asks for the upload', () {
      final RoleActivationState state = resolveRoleActivation(
        role: 'delivery_agent',
        requiredDocs: <(DocumentKind, DocumentSide, bool)>[
          (DocumentKind.selfie, DocumentSide.single, true),
        ],
        documents: const <RoleDocumentRow>[],
        roleStatus: 'pending',
      );
      expect(state.stage, RoleActivationStage.needsUpload);
    });
  });
}
