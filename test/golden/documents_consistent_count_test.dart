import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/auth/presentation/role_activation_screen.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/document_matrix.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';

import 'golden_harness.dart';

/// The defect he photographed: a rider whose three papers are approved, and a
/// button at the foot asking him to upload two more.
///
/// The page said «3 من 3 معتمد» and «كل المطلوب معتمد», and the button counted
/// the whole matrix — including papers only a captain owes. Two counts, one
/// screen. This test is the picture of the fix: the three counts on the page and
/// the button now come from `roleProgressOf(papers, role)`.
const AppUser _rider = AppUser(
  id: 'doc-user',
  phone: '201000000011',
  name: 'كريم',
  role: UserRole.rider,
  roles: <UserRole>[UserRole.rider],
  roleSelected: true,
);

class _RiderDocs extends DocumentsRepository {
  _RiderDocs() : super(client: null, demo: true, userId: 'doc-user');

  @override
  Future<List<MatrixPaper>> documentMatrix(List<UserRole> heldRoles) async =>
      <MatrixPaper>[
        // His own three, approved.
        for (final (DocumentKind kind, DocumentSide side, String key) paper in <(DocumentKind, DocumentSide, String)>[
          (DocumentKind.selfie, DocumentSide.single, 'selfie'),
          (DocumentKind.nationalId, DocumentSide.front, 'id-front'),
          (DocumentKind.nationalId, DocumentSide.back, 'id-back'),
        ])
          MatrixPaper(
            kind: paper.$1,
            side: paper.$2,
            status: DocumentStatus.approved,
            roles: const <UserRole>[UserRole.rider],
            optionalIn: const <UserRole>[],
            group: MatrixGroup.haveIt,
            order: 1,
            sharedByEveryRole: true,
          ),
        // Two a captain owes and he does not.
        for (final (DocumentKind kind, DocumentSide side) paper in <(DocumentKind, DocumentSide)>[
          (DocumentKind.drivingLicense, DocumentSide.front),
          (DocumentKind.vehicleLicense, DocumentSide.front),
        ])
          MatrixPaper(
            kind: paper.$1,
            side: paper.$2,
            status: DocumentStatus.missing,
            roles: const <UserRole>[UserRole.captain],
            optionalIn: const <UserRole>[],
            group: MatrixGroup.mustUpload,
            order: 2,
            sharedByEveryRole: false,
          ),
      ];

  @override
  Future<RoleActivationState> roleActivation(UserRole role,
          {List<RoleDocumentSpec>? specs}) async =>
      RoleActivationState(
        role: role.apiValue,
        stage: RoleActivationStage.approved,
        roleStatus: 'approved',
        docs: <RoleRequiredDoc>[
          RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single, DocumentStatus.approved),
          RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front, DocumentStatus.approved),
          RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back, DocumentStatus.approved),
        ],
      );

  @override
  Future<DocumentSummary> summary() async => DocumentSummary.from(const <CaptainDocument>[]);

  @override
  Future<void> requestRoleActivation([UserRole role = UserRole.captain]) async {}
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('an approved rider is not asked for papers another role owes',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 900);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(_rider),
        documentsRepositoryProvider.overrideWithValue(_RiderDocs()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: goldenApp(const RoleActivationScreen(initialRole: UserRole.rider)),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    // His three papers are folded inside his own card, and the two a captain
    // owes are nowhere on this page: they are not his, and he does not hold the
    // role.
    expect(find.byKey(const ValueKey<String>('documents-role-card-rider')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('documents-role-card-captain')),
        findsNothing);
    expect(
      find.byKey(const ValueKey<String>('documents-row-rider-driving_license:front')),
      findsNothing,
    );

    // The button that used to contradict the page — «ارفع الناقص (2)» for papers
    // a captain owes — is gone: he has nothing left to hand in, so the only
    // action left is a new role.
    expect(find.byKey(const ValueKey<String>('documents-upload-missing')), findsNothing);

    // His rule for this screen: no number anywhere at all. Not a total, not a
    // fraction, not a percentage.
    for (final Text text in tester.widgetList<Text>(find.byType(Text))) {
      final String data = text.data ?? '';
      expect(data, isNot(matches(RegExp(r'\d'))),
          reason: 'a number on the screen: $data');
    }

    // One name for the role, from the constant every screen reads.
    expect(find.text(UserRole.rider.label), findsWidgets);
    expect(find.textContaining('رائد'), findsNothing);

    await expectLater(
      find.byType(RoleActivationScreen),
      matchesGoldenFile('baselines/documents_rider_consistent_390.png'),
    );
  });
}
