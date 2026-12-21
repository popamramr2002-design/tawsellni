import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';
import 'package:tawsellni/features/docs/presentation/onboarding_flow_screen.dart';

const AppUser _riderUser = AppUser(
  id: 'test-user',
  phone: '01000000000',
  name: 'راكب اختبار',
  role: UserRole.rider,
  roles: <UserRole>[UserRole.rider, UserRole.captain],
  roleSelected: true,
);

class _FakeDocumentsRepository extends DocumentsRepository {
  _FakeDocumentsRepository(this.activation)
      : super(client: null, demo: true, userId: 'test-user');

  final RoleActivationState activation;

  @override
  Future<RoleActivationState> roleActivation(
    UserRole role, {
    List<RoleDocumentSpec>? specs,
  }) async =>
      activation;

  @override
  Future<RoleActivationState> captainActivation() async => activation;

  @override
  Future<DocumentSummary> summary() async =>
      DocumentSummary.from(const <CaptainDocument>[]);

  @override
  Future<void> requestRoleActivation([UserRole role = UserRole.captain]) async {}
}

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.initial);

  final AppUser initial;
  UserRole? switchedTo;

  @override
  Future<AppUser?> build() async => initial;

  @override
  Future<void> switchActiveRole(UserRole role) async {
    switchedTo = role;
    state = AsyncData<AppUser?>(initial.copyWith(role: role));
  }

  @override
  Future<void> refreshProfile() async {}
}

RoleActivationState _state(
  RoleActivationStage stage,
  List<RoleRequiredDoc> docs,
) =>
    RoleActivationState(role: 'captain', stage: stage, docs: docs, roleStatus: 'pending');

Widget _app({
  required RoleActivationState activation,
  required _FakeAuthController auth,
}) {
  final _FakeDocumentsRepository repo = _FakeDocumentsRepository(activation);
  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.onboarding,
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, __) => const OnboardingFlowScreen(),
      ),
      GoRoute(
        path: AppRoutes.captainHome,
        builder: (_, __) => const Scaffold(body: Text('marker-captain-home')),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (_, __) => const Scaffold(body: Text('marker-rider-home')),
      ),
    ],
  );
  return ProviderScope(
    overrides: <Override>[
      documentsRepositoryProvider.overrideWithValue(repo),
      authControllerProvider.overrideWith(() => auth),
    ],
    child: MaterialApp.router(
      theme: AppTheme.light(),
      locale: const Locale('ar', 'EG'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      builder: (BuildContext context, Widget? child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
}

void _useTallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  testWidgets('under review: shows the review screen and locks re-upload',
      (WidgetTester tester) async {
    _useTallScreen(tester);
    final _FakeAuthController auth = _FakeAuthController(_riderUser);
    await tester.pumpWidget(_app(
      auth: auth,
      activation: _state(RoleActivationStage.underReview, const <RoleRequiredDoc>[
        RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single, DocumentStatus.approved),
        RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front, DocumentStatus.pending),
        RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back, DocumentStatus.pending),
        RoleRequiredDoc(DocumentKind.drivingLicense, DocumentSide.front, DocumentStatus.pending),
        RoleRequiredDoc(DocumentKind.vehicleLicense, DocumentSide.front, DocumentStatus.pending),
        RoleRequiredDoc(DocumentKind.vehiclePhoto, DocumentSide.single, DocumentStatus.pending),
      ]),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('مستنداتك قيد المراجعة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('captain-under-review-docs')), findsOneWidget);
    expect(find.text('(1 من 6 معتمدة)'), findsNothing);
    expect(find.textContaining('1 من 6 معتمدة'), findsOneWidget);
    expect(find.text('إعادة التحقق'), findsOneWidget);
    expect(find.text('المعلومات الأساسية'), findsNothing);
    expect(find.text('رفع'), findsNothing);
    expect(find.text('إعادة رفع'), findsNothing);
    expect(auth.switchedTo, isNull);
  });

  testWidgets('approved: switches to captain and opens the captain screen automatically',
      (WidgetTester tester) async {
    _useTallScreen(tester);
    final _FakeAuthController auth = _FakeAuthController(_riderUser);
    await tester.pumpWidget(_app(
      auth: auth,
      activation: _state(RoleActivationStage.approved, const <RoleRequiredDoc>[
        RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single, DocumentStatus.approved),
        RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front, DocumentStatus.approved),
        RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back, DocumentStatus.approved),
        RoleRequiredDoc(DocumentKind.drivingLicense, DocumentSide.front, DocumentStatus.approved),
        RoleRequiredDoc(DocumentKind.vehicleLicense, DocumentSide.front, DocumentStatus.approved),
        RoleRequiredDoc(DocumentKind.vehiclePhoto, DocumentSide.single, DocumentStatus.approved),
      ]),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(auth.switchedTo, UserRole.captain);
    expect(find.text('marker-captain-home'), findsOneWidget);
    expect(find.text('المعلومات الأساسية'), findsNothing);
    expect(find.text('مستنداتك قيد المراجعة'), findsNothing);
  });

  testWidgets('rejected document: shows the reason and reopens the upload form',
      (WidgetTester tester) async {
    _useTallScreen(tester);
    final _FakeAuthController auth = _FakeAuthController(_riderUser);
    await tester.pumpWidget(_app(
      auth: auth,
      activation: _state(RoleActivationStage.needsUpload, const <RoleRequiredDoc>[
        RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single, DocumentStatus.rejected,
            rejectReason: 'الصورة غير واضحة'),
        RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front, DocumentStatus.pending),
        RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back, DocumentStatus.missing),
        RoleRequiredDoc(DocumentKind.drivingLicense, DocumentSide.front, DocumentStatus.missing),
        RoleRequiredDoc(DocumentKind.vehicleLicense, DocumentSide.front, DocumentStatus.missing),
        RoleRequiredDoc(DocumentKind.vehiclePhoto, DocumentSide.single, DocumentStatus.missing),
      ]),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('المعلومات الأساسية'), findsOneWidget);
    expect(find.textContaining('بعض المستندات مرفوضة'), findsOneWidget);
    expect(find.text('سبب الرفض: الصورة غير واضحة'), findsOneWidget);
    expect(find.text('مرفوضة'), findsWidgets);
    // The pending national-ID front stays locked and labelled under review.
    expect(find.text('قيد المراجعة'), findsWidgets);
    expect(auth.switchedTo, isNull);
    expect(find.text('marker-captain-home'), findsNothing);
  });
}
