import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/auth/presentation/role_activation_screen.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/document_matrix.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';

/// «مستنداتي» — one screen, one role as its subject.
///
/// His words: «كل دور بيعرض مستنداته لوحده والشاشة بقت تقيلة؛ عايز المستندات كلها
/// في تاب واحد، ولما أختار دور تظهر مستنداته، الإلزامي إلزامي والباقي اختياري،
/// و«فعّل دور جديد» يوريني اللي الدور ده ناقصه بس».

const AppUser _captain = AppUser(
  id: 'doc-user',
  phone: '201000000011',
  name: 'كريم',
  role: UserRole.captain,
  roles: <UserRole>[UserRole.rider, UserRole.captain],
  roleSelected: true,
);

/// Answers with a fixed state per role, so a test says what a role's documents
/// are instead of depending on the demo repository.
class _FakeDocs extends DocumentsRepository {
  _FakeDocs(this.byRole) : super(client: null, demo: true, userId: 'doc-user');

  final Map<UserRole, RoleActivationState> byRole;
  final List<UserRole> asked = <UserRole>[];

  /// The whole-matrix list the screen shows above the role card. Empty by
  /// default so the role-card tests see the card, not a scrolled list.
  List<MatrixPaper> matrix = const <MatrixPaper>[];

  @override
  Future<List<MatrixPaper>> documentMatrix(List<UserRole> heldRoles) async => matrix;

  @override
  Future<RoleActivationState> roleActivation(UserRole role, {List<RoleDocumentSpec>? specs}) async {
    asked.add(role);
    return byRole[role] ??
        RoleActivationState(
          role: role.apiValue,
          stage: RoleActivationStage.needsUpload,
          docs: <RoleRequiredDoc>[
            for (final RoleDocumentSpec spec in roleDocumentSpecs(role).where((RoleDocumentSpec s) => s.required))
              RoleRequiredDoc(spec.kind, spec.side, DocumentStatus.missing),
          ],
        );
  }

  @override
  Future<DocumentSummary> summary() async => DocumentSummary.from(const <CaptainDocument>[]);

  @override
  Future<void> requestRoleActivation([UserRole role = UserRole.captain]) async {}
}

RoleActivationState _state(UserRole role, RoleActivationStage stage, List<RoleRequiredDoc> docs) =>
    RoleActivationState(role: role.apiValue, stage: stage, docs: docs, roleStatus: 'approved');

Future<_FakeDocs> pumpDocuments(
  WidgetTester tester, {
  UserRole? initialRole,
  required Map<UserRole, RoleActivationState> byRole,
  AppUser user = _captain,
  List<MatrixPaper> matrix = const <MatrixPaper>[],
}) async {
  final _FakeDocs docs = _FakeDocs(byRole);
  docs.matrix = matrix;
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      currentUserProvider.overrideWithValue(user),
      documentsRepositoryProvider.overrideWithValue(docs),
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
          child: RoleActivationScreen(initialRole: initialRole),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pumpAndSettle();
  return docs;
}

void main() {
  testWidgets('the screen is about one role, and the role it was given opens first',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      initialRole: UserRole.artisan,
      byRole: <UserRole, RoleActivationState>{},
    );

    // One card, for the subject role — not one per role the account holds.
    expect(find.byKey(const ValueKey<String>('documents-role-card-artisan')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('documents-role-card-captain')), findsNothing);
    expect(find.byKey(const ValueKey<String>('documents-role-card-rider')), findsNothing);
  });

  testWidgets('required documents are marked mandatory, optional ones have their own section',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      initialRole: UserRole.artisan,
      byRole: <UserRole, RoleActivationState>{},
    );

    expect(find.text('المستندات المطلوبة'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('documents-mandatory-artisan-selfie:single')),
      findsOneWidget,
    );
    expect(find.text('مستندات اختيارية'), findsOneWidget);
    // The police record is optional for an artisan and is not marked mandatory.
    expect(
      find.byKey(const ValueKey<String>('documents-mandatory-artisan-police_record:single')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('documents-row-artisan-police_record:single')),
      findsOneWidget,
    );
  });

  testWidgets('a shared document approved under another role is counted once, not asked for again',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      initialRole: UserRole.guardian,
      // She holds the guardian role, so this is her own document list — the
      // view where "counted once" has to be visible. While activating a role
      // she does not hold, an approved document is simply not listed.
      user: const AppUser(
        id: 'doc-user',
        phone: '201000000011',
        name: 'كريم',
        role: UserRole.captain,
        roles: <UserRole>[UserRole.rider, UserRole.captain, UserRole.guardian],
        roleSelected: true,
      ),
      byRole: <UserRole, RoleActivationState>{
        UserRole.guardian: _state(UserRole.guardian, RoleActivationStage.needsUpload, <RoleRequiredDoc>[
          // The selfie was approved while activating the captain role.
          const RoleRequiredDoc(
            DocumentKind.selfie,
            DocumentSide.single,
            DocumentStatus.approved,
            fromRole: 'captain',
          ),
          const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front, DocumentStatus.missing),
          const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back, DocumentStatus.missing),
        ]),
      },
    );

    expect(find.textContaining('محسوب من دور كابتن'), findsOneWidget);
    // And it is not offered for upload again.
    expect(
      find.byKey(const ValueKey<String>('role-upload-guardian:selfie:single')),
      findsNothing,
    );
    // The national ID, still missing, is offered.
    expect(
      find.byKey(const ValueKey<String>('role-upload-guardian:national_id:front')),
      findsOneWidget,
    );
  });

  testWidgets('a role the account does not hold shows only what it still needs',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      initialRole: UserRole.deliveryAgent,
      byRole: <UserRole, RoleActivationState>{
        UserRole.deliveryAgent: _state(
          UserRole.deliveryAgent,
          RoleActivationStage.needsUpload,
          <RoleRequiredDoc>[
            const RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single, DocumentStatus.approved),
            const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front, DocumentStatus.missing),
            const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back, DocumentStatus.missing),
          ],
        ),
      },
    );

    // Approved stays approved: it is not in the list of things to do, it is
    // listed read-only under «محسوب لك بالفعل» with no upload button.
    expect(find.text('محسوب لك بالفعل'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('documents-row-delivery_agent-selfie:single')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('role-upload-delivery_agent:selfie:single')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('documents-mandatory-delivery_agent-national_id:front')),
      findsOneWidget,
    );
    // The door to the registration flow, which is the second half of activating.
    expect(
      find.byKey(const ValueKey<String>('documents-register-delivery_agent')),
      findsOneWidget,
    );
  });

  testWidgets('the approved role\'s own button sits below the app bar, not under it',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpDocuments(
      tester,
      initialRole: UserRole.captain,
      byRole: <UserRole, RoleActivationState>{
        UserRole.captain: _state(UserRole.captain, RoleActivationStage.approved, <RoleRequiredDoc>[
          const RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single, DocumentStatus.approved),
          const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front, DocumentStatus.approved),
          const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back, DocumentStatus.approved),
          const RoleRequiredDoc(DocumentKind.drivingLicense, DocumentSide.front, DocumentStatus.approved),
          const RoleRequiredDoc(DocumentKind.vehicleLicense, DocumentSide.front, DocumentStatus.approved),
          const RoleRequiredDoc(DocumentKind.vehiclePhoto, DocumentSide.single, DocumentStatus.approved),
        ]),
      },
    );

    // The defect he photographed: «فتح شاشة كابتن» clipped under the header.
    final Finder button = find.byKey(const ValueKey<String>('role-open-captain'));
    expect(button, findsOneWidget);
    final double appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    expect(tester.getTopLeft(button).dy, greaterThanOrEqualTo(appBarBottom));
    // The cause of the clip: the bar was see-through, so a scrolling button
    // slid under it and read as cut. The bar is an opaque surface with no
    // tint now, which is what keeps the button its own shape while it scrolls.
    final AppBar bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.backgroundColor, AppColors.surface);
    expect(bar.surfaceTintColor, Colors.transparent);
    expect(bar.elevation, 0);
  });

  testWidgets('«كمّل تسجيل الدور» continues into the flow the invitation named',
      (WidgetTester tester) async {
    // The seam with the role sheet: an invitation that already knew its
    // destination passes it as `next`, and the documents screen must not
    // reroute it. «كن مندوب توصيل» used to open /role directly; with documents
    // in front of it, the last button has to land on the same place.
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(_captain),
        documentsRepositoryProvider.overrideWithValue(_FakeDocs(<UserRole, RoleActivationState>{})),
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
        GoRoute(path: '/role', builder: (_, __) => const Scaffold(body: Text('marker-role-picker'))),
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

    await tester.tap(find.byKey(const ValueKey<String>('documents-register-delivery_agent')));
    await tester.pumpAndSettle();
    expect(find.text('marker-role-picker'), findsOneWidget);
  });

  testWidgets('the «another role» section lists only papers no role he holds asks for',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      initialRole: UserRole.captain,
      byRole: <UserRole, RoleActivationState>{},
      matrix: <MatrixPaper>[
        MatrixPaper(
          kind: DocumentKind.nationalId,
          side: DocumentSide.front,
          status: DocumentStatus.approved,
          roles: <UserRole>[UserRole.captain, UserRole.rider, UserRole.cook],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.haveIt,
          order: 2,
          sharedByEveryRole: true,
        ),
        MatrixPaper(
          kind: DocumentKind.drivingLicense,
          side: DocumentSide.back,
          status: DocumentStatus.missing,
          roles: <UserRole>[UserRole.captain, UserRole.deliveryAgent],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.mustUpload,
          order: 4,
          sharedByEveryRole: false,
        ),
        MatrixPaper(
          kind: DocumentKind.healthCertificate,
          side: DocumentSide.single,
          status: DocumentStatus.missing,
          roles: <UserRole>[UserRole.cook],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.otherRole,
          order: 9,
          sharedByEveryRole: false,
        ),
      ],
    );

    expect(find.text('عايز تفعّل كل الأدوار؟ كمّل المستندات دي'), findsOneWidget);
    // The defect he photographed: a captain's page listing a cook's papers, the
    // heading cut to «مطلوب كمان لـ» with no role named, and a count above them
    // that belonged to another question. The section is about the roles he does
    // not hold, and it says which.
    expect(find.text('مستندات ناقصة لدور مطبخ'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('documents-matrix-health_certificate')),
        findsOneWidget);
    // His own papers are the role card below, not this list: the same paper in
    // both places was one paper counted twice.
    expect(find.byKey(const ValueKey<String>('documents-matrix-national_id')), findsNothing);
    expect(find.byKey(const ValueKey<String>('documents-matrix-driving_license')), findsNothing);
    // Every number in the strip counts what the section lists.
    expect(find.text('مستند واحد ناقص'), findsOneWidget);
    expect(find.text('مفيش دور جاهز دلوقتي'), findsOneWidget);
    // And the sentence beside the paper is derived from its roles.
    expect(find.text('مطلوب لدور مطبخ.'), findsOneWidget);
  });

  testWidgets('«درجة الرخصة» says what it is, and the grades it can take',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      initialRole: UserRole.captain,
      byRole: <UserRole, RoleActivationState>{
        UserRole.captain: _state(UserRole.captain, RoleActivationStage.needsUpload,
            <RoleRequiredDoc>[
              const RoleRequiredDoc(
                  DocumentKind.licenseGrade, DocumentSide.single, DocumentStatus.missing),
            ]),
      },
      matrix: <MatrixPaper>[
        MatrixPaper(
          kind: DocumentKind.licenseGrade,
          side: DocumentSide.single,
          status: DocumentStatus.missing,
          roles: <UserRole>[UserRole.captain],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.mustUpload,
          order: 21,
          sharedByEveryRole: false,
        ),
      ],
    );

    // His question, in words: «ماهى درجة الرخصة؟». The name alone was the traffic
    // department's, so the paper now says what it is and which grades exist.
    expect(find.text('درجة رخصة القيادة'), findsWidgets);
    expect(find.text('أولى أو ثانية أو ثالثة — زي ما هي مكتوبة في رخصتك.'), findsWidgets);
  });

  testWidgets('the sticky button counts the rows the role card offers to upload',
      (WidgetTester tester) async {
    await pumpDocuments(
      tester,
      initialRole: UserRole.captain,
      byRole: <UserRole, RoleActivationState>{
        UserRole.captain: _state(UserRole.captain, RoleActivationStage.needsUpload,
            <RoleRequiredDoc>[
              // One side under review, one side still missing, one paper missing.
              const RoleRequiredDoc(DocumentKind.vehicleLicense, DocumentSide.front,
                  DocumentStatus.pending),
              const RoleRequiredDoc(DocumentKind.vehicleLicense, DocumentSide.back,
                  DocumentStatus.missing),
              const RoleRequiredDoc(DocumentKind.licenseGrade, DocumentSide.single,
                  DocumentStatus.missing),
            ]),
      },
      matrix: <MatrixPaper>[
        MatrixPaper(
          kind: DocumentKind.vehicleLicense,
          side: DocumentSide.front,
          status: DocumentStatus.pending,
          roles: <UserRole>[UserRole.captain],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.pendingReview,
          order: 1,
          sharedByEveryRole: false,
        ),
        MatrixPaper(
          kind: DocumentKind.vehicleLicense,
          side: DocumentSide.back,
          status: DocumentStatus.missing,
          roles: <UserRole>[UserRole.captain],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.mustUpload,
          order: 2,
          sharedByEveryRole: false,
        ),
        MatrixPaper(
          kind: DocumentKind.licenseGrade,
          side: DocumentSide.single,
          status: DocumentStatus.missing,
          roles: <UserRole>[UserRole.captain],
          optionalIn: const <UserRole>[],
          group: MatrixGroup.mustUpload,
          order: 21,
          sharedByEveryRole: false,
        ),
      ],
    );

    // Two rows the card offers to upload, so the button says two. It said one
    // while the card listed two, because the count merged the licence's sides
    // and read «under review» for both.
    expect(find.byKey(const ValueKey<String>('role-upload-captain:vehicle_license:back')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-upload-captain:license_grade:single')),
        findsOneWidget);
    expect(find.text('كمّل الناقص (2)'), findsOneWidget);
    // The card above says the same, in the same unit.
    expect(find.text('0 معتمد · 1 قيد المراجعة · 2 ترفعه'), findsOneWidget);
  });
}
