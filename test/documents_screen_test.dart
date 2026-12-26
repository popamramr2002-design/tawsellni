import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/auth/presentation/role_activation_screen.dart';
import 'package:tawsellni/features/docs/data/document_matrix_provider.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/document_matrix.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';

/// «مستنداتي» — every role he holds, one card each, on one page.
///
/// His words: «عايز تصميم يجمع كل الأدوار فى المستندات» and «وايضا مش يكونوا فى
/// تصميم عشوائي». The cards follow the app's own role order, each role owns its
/// papers, approved papers are folded inside their own card, and nothing on the
/// screen is a count.
const AppUser _captain = AppUser(
  id: 'doc-user',
  phone: '201000000011',
  name: 'كريم',
  role: UserRole.captain,
  roles: <UserRole>[UserRole.rider, UserRole.captain],
  roleSelected: true,
);

class _FakeDocs extends DocumentsRepository {
  _FakeDocs(this.byRole) : super(client: null, demo: true, userId: 'doc-user');

  final Map<UserRole, RoleActivationState> byRole;

  @override
  Future<RoleActivationState> roleActivation(UserRole role,
          {List<RoleDocumentSpec>? specs}) async =>
      byRole[role] ??
      RoleActivationState(
        role: role.apiValue,
        stage: RoleActivationStage.needsUpload,
        docs: <RoleRequiredDoc>[
          for (final RoleDocumentSpec spec in roleDocumentSpecs(role)
              .where((RoleDocumentSpec s) => s.required))
            RoleRequiredDoc(spec.kind, spec.side, DocumentStatus.missing),
        ],
      );

  @override
  Future<DocumentSummary> summary() async =>
      DocumentSummary.from(const <CaptainDocument>[]);

  @override
  Future<void> requestRoleActivation(
      [UserRole role = UserRole.captain]) async {}
}

MatrixPaper _paper(
  DocumentKind kind,
  DocumentStatus status,
  List<UserRole> roles, {
  DocumentSide side = DocumentSide.single,
  int order = 1,
  List<UserRole> optionalIn = const <UserRole>[],
}) =>
    MatrixPaper(
      kind: kind,
      side: side,
      status: status,
      roles: roles,
      optionalIn: optionalIn,
      group: switch (status) {
        DocumentStatus.approved => MatrixGroup.haveIt,
        DocumentStatus.pending => MatrixGroup.pendingReview,
        DocumentStatus.missing => MatrixGroup.mustUpload,
        DocumentStatus.rejected => MatrixGroup.mustUpload,
      },
      order: order,
      sharedByEveryRole: false,
    );

Future<void> pumpDocuments(
  WidgetTester tester, {
  UserRole? initialRole,
  String? initialNext,
  Map<UserRole, RoleActivationState> byRole = const <UserRole, RoleActivationState>{},
  List<MatrixPaper> matrix = const <MatrixPaper>[],
  AppUser user = _captain,
}) async {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      currentUserProvider.overrideWithValue(user),
      documentsRepositoryProvider.overrideWithValue(_FakeDocs(byRole)),
      documentMatrixProvider.overrideWith((Ref ref) async => matrix),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: RoleActivationScreen(
            initialRole: initialRole,
            initialNext: initialNext,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pumpAndSettle();
}

/// Every word the screen paints, so a rule about numbers can be checked against
/// the whole page rather than one label.
List<String> _words(WidgetTester tester) => <String>[
      for (final Text text in tester.widgetList<Text>(find.byType(Text)))
        if (text.data != null) text.data!,
    ];

void main() {
  testWidgets('every role he holds is a card, in the app\'s own order, and nobody else',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpDocuments(
      tester,
      user: const AppUser(
        id: 'doc-user',
        phone: '201000000011',
        name: 'كريم',
        role: UserRole.captain,
        roles: <UserRole>[UserRole.captain, UserRole.merchant],
        roleSelected: true,
      ),
      matrix: <MatrixPaper>[
        _paper(DocumentKind.nationalId, DocumentStatus.approved,
            <UserRole>[UserRole.captain, UserRole.merchant],
            side: DocumentSide.front, order: 2),
        _paper(DocumentKind.vehiclePhoto, DocumentStatus.missing,
            <UserRole>[UserRole.captain], order: 8),
        _paper(DocumentKind.taxCard, DocumentStatus.missing,
            <UserRole>[UserRole.merchant], order: 30),
      ],
    );

    // One card per role he holds, and only those.
    expect(find.byKey(const ValueKey<String>('documents-role-card-captain')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('documents-role-card-merchant')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('documents-role-card-cook')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('documents-role-card-rider')),
        findsNothing);

    // The app's own order: كابتن before تاجر.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey<String>('documents-role-card-captain'))).dy,
      lessThan(tester
          .getTopLeft(find.byKey(const ValueKey<String>('documents-role-card-merchant')))
          .dy),
    );

    // The column has a name, so a designer can see what it is.
    expect(find.text('أدوارك'), findsOneWidget);
  });

  testWidgets('a role\'s card carries its own papers and nobody else\'s',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      matrix: <MatrixPaper>[
        _paper(DocumentKind.vehiclePhoto, DocumentStatus.missing,
            <UserRole>[UserRole.captain], order: 8),
        _paper(DocumentKind.healthCertificate, DocumentStatus.missing,
            <UserRole>[UserRole.cook], order: 9),
      ],
    );

    // The captain's own paper is in his card.
    expect(
      find.byKey(const ValueKey<String>('documents-row-captain-vehicle_photo:single')),
      findsOneWidget,
    );
    // The cook's paper is not: it is not his, and he does not hold the role.
    expect(
      find.byKey(const ValueKey<String>('documents-row-captain-health_certificate:single')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey<String>('documents-role-card-cook')), findsNothing);
  });

  testWidgets('approved papers are folded inside their role and never asked for again',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      matrix: <MatrixPaper>[
        _paper(DocumentKind.nationalId, DocumentStatus.approved,
            <UserRole>[UserRole.captain], side: DocumentSide.front, order: 2),
        _paper(DocumentKind.vehiclePhoto, DocumentStatus.missing,
            <UserRole>[UserRole.captain], order: 8),
      ],
    );

    // Folded to one line: the approved paper is not a row in the list.
    expect(
      find.byKey(const ValueKey<String>('documents-row-captain-national_id:front')),
      findsNothing,
    );
    expect(find.text('الورق المعتمد محفوظ'), findsWidgets);
    // And nothing offers to upload it again.
    expect(
      find.byKey(const ValueKey<String>('role-upload-captain:national_id:front')),
      findsNothing,
    );

    // One tap opens the fold: «معتمد» is something he can see.
    await tester.tap(find.byKey(const ValueKey<String>('documents-folded-captain')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('documents-row-captain-national_id:front')),
      findsOneWidget,
    );
  });

  testWidgets('a paper with the reviewer is not offered for upload',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      matrix: <MatrixPaper>[
        _paper(DocumentKind.vehicleLicense, DocumentStatus.pending,
            <UserRole>[UserRole.captain], side: DocumentSide.front, order: 1),
        _paper(DocumentKind.vehiclePhoto, DocumentStatus.missing,
            <UserRole>[UserRole.captain], order: 8),
      ],
    );

    // It is listed, with its own state…
    final Finder row =
        find.byKey(const ValueKey<String>('documents-row-captain-vehicle_license:front'));
    expect(row, findsOneWidget);
    expect(find.text('قيد المراجعة'), findsWidgets);
    // …and tapping it does nothing: the screen does not ask for what it will
    // refuse.
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('the button is the next real action, named, never a count',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      matrix: <MatrixPaper>[
        _paper(DocumentKind.nationalId, DocumentStatus.approved,
            <UserRole>[UserRole.captain], side: DocumentSide.front, order: 2),
        _paper(DocumentKind.vehicleLicense, DocumentStatus.pending,
            <UserRole>[UserRole.captain], side: DocumentSide.front, order: 3),
        _paper(DocumentKind.licenseGrade, DocumentStatus.missing,
            <UserRole>[UserRole.captain], order: 21),
      ],
    );

    final Finder button = find.byKey(const ValueKey<String>('documents-upload-missing'));
    expect(button, findsOneWidget);
    // The first thing he can actually do, in the platform's order — not the
    // paper that is already with the reviewer.
    expect(find.text('ارفع درجة رخصة القيادة'), findsOneWidget);
  });

  testWidgets('the whole screen carries no number at all',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      matrix: <MatrixPaper>[
        _paper(DocumentKind.nationalId, DocumentStatus.approved,
            <UserRole>[UserRole.captain], side: DocumentSide.front, order: 2),
        _paper(DocumentKind.vehicleLicense, DocumentStatus.pending,
            <UserRole>[UserRole.captain], side: DocumentSide.front, order: 3),
        _paper(DocumentKind.licenseGrade, DocumentStatus.missing,
            <UserRole>[UserRole.captain], order: 21),
      ],
    );

    // His rule: «بدون نسبة تقدم», no fraction, no total. A digit anywhere on
    // this page is the defect.
    for (final String word in _words(tester)) {
      expect(word, isNot(matches(RegExp(r'\d'))), reason: 'a number on the screen: $word');
    }
  });

  testWidgets('activating a role he does not hold: its card, and the flow the invitation named',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(_captain),
        documentsRepositoryProvider
            .overrideWithValue(_FakeDocs(<UserRole, RoleActivationState>{})),
        documentMatrixProvider.overrideWith((Ref ref) async => <MatrixPaper>[
              _paper(DocumentKind.selfie, DocumentStatus.approved,
                  <UserRole>[UserRole.deliveryAgent]),
              _paper(DocumentKind.nationalId, DocumentStatus.missing,
                  <UserRole>[UserRole.deliveryAgent],
                  side: DocumentSide.front, order: 2),
            ]),
      ],
    );
    addTearDown(container.dispose);
    final GoRouter router = GoRouter(
      initialLocation: '/role-activation',
      routes: <RouteBase>[
        GoRoute(
          path: '/role-activation',
          builder: (_, __) => const RoleActivationScreen(
            initialRole: UserRole.deliveryAgent,
            initialNext: '/role',
          ),
        ),
        GoRoute(
            path: '/role',
            builder: (_, __) =>
                const Scaffold(body: Text('marker-role-picker'))),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
          builder: (BuildContext context, Widget? child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    // The role being activated has its own card, and the approved paper inside
    // it is folded away rather than asked for.
    expect(find.byKey(const ValueKey<String>('documents-role-card-delivery_agent')),
        findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('role-upload-delivery_agent:selfie:single')),
      findsNothing,
    );
    // The door to the rest of the flow is the button, and it lands where the
    // invitation said.
    await tester.tap(find.byKey(const ValueKey<String>('documents-register-delivery_agent')));
    await tester.pumpAndSettle();
    expect(find.text('marker-role-picker'), findsOneWidget);
  });

  testWidgets('«درجة رخصة القيادة» says what it is, and the grades it can take',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      matrix: <MatrixPaper>[
        _paper(DocumentKind.licenseGrade, DocumentStatus.missing,
            <UserRole>[UserRole.captain], order: 21),
      ],
    );

    // His question, in words: «ماهى درجة الرخصة؟».
    expect(find.text('درجة رخصة القيادة'), findsWidgets);
    expect(find.text('أولى أو ثانية أو ثالثة — زي ما هي مكتوبة في رخصتك.'), findsWidgets);
  });

  testWidgets('an optional paper is offered, and says so', (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      user: const AppUser(
        id: 'doc-user',
        phone: '201000000011',
        name: 'كريم',
        role: UserRole.artisan,
        roles: <UserRole>[UserRole.artisan],
        roleSelected: true,
      ),
      matrix: <MatrixPaper>[
        _paper(DocumentKind.policeRecord, DocumentStatus.missing,
            const <UserRole>[], optionalIn: <UserRole>[UserRole.artisan]),
      ],
    );

    expect(
      find.byKey(const ValueKey<String>('documents-row-artisan-police_record:single')),
      findsOneWidget,
    );
    expect(find.text('اختياري'), findsWidgets);
  });

  testWidgets('a role that asks for nothing says so in words', (WidgetTester tester) async {
    await pumpDocuments(tester, matrix: const <MatrixPaper>[]);

    expect(find.text('الدور ده مش بيطلب منك أي مستند إلزامي.'), findsWidgets);
  });

  testWidgets('one action, one place: «فعّل دور جديد» is never offered twice',
      (WidgetTester tester) async {
    // His catch: a screen showed the same action twice — a line above the cards
    // and the primary button below it. Both states are checked here, and no
    // action may appear twice in either.
    Future<void> check() async {
      for (final String key in <String>[
        'documents-upload-missing',
        'documents-activate-role',
        'documents-register-captain',
      ]) {
        expect(
          tester.widgetList(find.byKey(ValueKey<String>(key))).length,
          lessThanOrEqualTo(1),
          reason: '$key is offered more than once on one screen',
        );
      }
    }

    // Nothing left to do: the button carries it, and the line is gone.
    await pumpDocuments(
      tester,
      matrix: <MatrixPaper>[
        _paper(DocumentKind.nationalId, DocumentStatus.approved,
            <UserRole>[UserRole.captain], side: DocumentSide.front, order: 2),
      ],
    );
    expect(find.byKey(const ValueKey<String>('documents-activate-role')),
        findsOneWidget);
    expect(find.text('فعّل دور جديد'), findsOneWidget);
    await check();

    // A real paper to hand in: the button carries that, and the door to a new
    // role stays as the line above — once, not twice.
    await pumpDocuments(
      tester,
      matrix: <MatrixPaper>[
        _paper(DocumentKind.licenseGrade, DocumentStatus.missing,
            <UserRole>[UserRole.captain], order: 21),
      ],
    );
    expect(find.byKey(const ValueKey<String>('documents-upload-missing')),
        findsOneWidget);
    expect(find.text('فعّل دور جديد'), findsOneWidget);
    await check();
  });
}
