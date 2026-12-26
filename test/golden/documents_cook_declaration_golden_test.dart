@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/auth/presentation/role_activation_screen.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/document_matrix.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';

import 'golden_harness.dart';

/// The cook's «مستنداتي», where one row is not a paper.
///
/// The declaration arrived as a `doc_kind` like the certificate, and the screen
/// would have offered «ارفع» over it — a button asking for a file that does not
/// exist. The row has to read «راجع الإقرار ووافق» and take an agreement.
class _CookDocs extends DocumentsRepository {
  _CookDocs() : super(client: null, demo: true, userId: 'golden-cook');

  @override
  Future<List<MatrixPaper>> documentMatrix(List<UserRole> heldRoles) async =>
      <MatrixPaper>[
        MatrixPaper(
          kind: DocumentKind.nationalId,
          side: DocumentSide.front,
          status: DocumentStatus.approved,
          roles: const <UserRole>[UserRole.cook],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.haveIt,
          order: 1,
          sharedByEveryRole: false,
          fileUrl: 'assets/images/demo_id.png',
        ),
        MatrixPaper(
          kind: DocumentKind.nationalId,
          side: DocumentSide.back,
          status: DocumentStatus.approved,
          roles: const <UserRole>[UserRole.cook],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.haveIt,
          order: 2,
          sharedByEveryRole: false,
          fileUrl: 'assets/images/demo_id.png',
        ),
        MatrixPaper(
          kind: DocumentKind.healthCertificate,
          side: DocumentSide.single,
          status: DocumentStatus.approved,
          roles: const <UserRole>[UserRole.cook],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.haveIt,
          order: 3,
          sharedByEveryRole: false,
          fileUrl: 'assets/images/demo_license.png',
        ),
        // Not a paper: there is nothing to photograph, so it is never offered
        // as an upload and never listed among the papers a role has.
        MatrixPaper(
          kind: DocumentKind.foodSafetyDeclaration,
          side: DocumentSide.single,
          status: DocumentStatus.missing,
          roles: const <UserRole>[UserRole.cook],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.mustUpload,
          order: 4,
          sharedByEveryRole: false,
        ),
      ];

  @override
  Future<RoleActivationState> roleActivation(UserRole role,
          {List<RoleDocumentSpec>? specs}) async =>
      RoleActivationState(
        role: 'cook',
        stage: RoleActivationStage.needsUpload,
        docs: const <RoleRequiredDoc>[
          RoleRequiredDoc(
              DocumentKind.nationalId, DocumentSide.front, DocumentStatus.approved),
          RoleRequiredDoc(
              DocumentKind.nationalId, DocumentSide.back, DocumentStatus.approved),
        ],
      );

  @override
  Future<DocumentSummary> summary() async =>
      DocumentSummary.from(const <CaptainDocument>[]);

  @override
  Future<void> requestRoleActivation([UserRole role = UserRole.cook]) async {}
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('the cook sees the declaration as an agreement, not an upload',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 360, height: 1000);
    AppColors.setDark(false);
    const AppUser user = AppUser(
      id: 'golden-cook',
      phone: '201000000012',
      name: 'أم ياسين',
      role: UserRole.cook,
      roles: <UserRole>[UserRole.cook],
      roleSelected: true,
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(user),
        documentsRepositoryProvider.overrideWithValue(_CookDocs()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: RoleActivationScreen(initialRole: UserRole.cook),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(RoleActivationScreen),
      matchesGoldenFile('baselines/documents_cook_declaration_360.png'),
    );

    // The row is there, and it is an agreement: no «ارفع» over a declaration.
    // It sits in her own role's card, and the action the screen offers for it is
    // the agreement, not an upload.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>(
          'documents-row-cook-food_safety_declaration:single')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>(
          'documents-row-cook-food_safety_declaration:single')),
      findsOneWidget,
    );
    // The only thing left for her is the agreement, and the button says so.
    expect(find.text('راجع الإقرار ووافق'), findsWidgets);
    // Nothing on this page asks her to upload a file that does not exist.
    for (final Text text in tester.widgetList<Text>(find.byType(Text))) {
      expect(text.data ?? '', isNot(contains('ارفع إقرار السلامة الغذائية')));
    }
    expect(
      find.byKey(const ValueKey<String>(
          'documents-matrix-food_safety_declaration')),
      findsNothing,
    );
  });
}
