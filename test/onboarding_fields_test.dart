import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';
import 'package:tawsellni/features/docs/presentation/onboarding_flow_screen.dart';

/// The first step's fields, driven as a person drives them: a value that is
/// wrong says so, a value that is right stops saying it, and neither moves the
/// field.
const AppUser _user = AppUser(
  id: 'test-user',
  phone: '01000000000',
  name: 'راكب اختبار',
  role: UserRole.rider,
  roles: <UserRole>[UserRole.rider, UserRole.captain],
  roleSelected: true,
);

class _Repo extends DocumentsRepository {
  _Repo() : super(client: null, demo: true, userId: 'test-user');

  @override
  Future<RoleActivationState> roleActivation(UserRole role, {List<RoleDocumentSpec>? specs}) async =>
      RoleActivationState(role: 'captain', stage: RoleActivationStage.needsUpload, docs: const <RoleRequiredDoc>[], roleStatus: 'pending');

  @override
  Future<RoleActivationState> captainActivation() => roleActivation(UserRole.captain);

  @override
  Future<DocumentSummary> summary() async => DocumentSummary.from(const <CaptainDocument>[]);

  @override
  Future<void> requestRoleActivation([UserRole role = UserRole.captain]) async {}
}

class _Auth extends AuthController {
  @override
  Future<AppUser?> build() async => _user;

  @override
  Future<void> refreshProfile() async {}
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.onboarding,
    routes: <RouteBase>[
      GoRoute(path: AppRoutes.onboarding, builder: (_, __) => const OnboardingFlowScreen()),
    ],
  );
  await tester.pumpWidget(ProviderScope(
    overrides: <Override>[
      documentsRepositoryProvider.overrideWithValue(_Repo()),
      authControllerProvider.overrideWith(_Auth.new),
    ],
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: router,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        DefaultMaterialLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(() async => initializeDateFormatting('ar'));

  const String tooShort = 'أقل من الطول المطلوب';
  const Key nameKey = ValueKey<String>('onboarding-name');
  const Key idKey = ValueKey<String>('onboarding-id-number');

  testWidgets('the name refuses a value that is too short and accepts a real one',
      (WidgetTester tester) async {
    await _pump(tester);
    await tester.enterText(find.byKey(nameKey), 'أ');
    await tester.pumpAndSettle();
    expect(find.text(tooShort), findsOneWidget);

    await tester.enterText(find.byKey(nameKey), 'أحمد علي');
    await tester.pumpAndSettle();
    expect(find.text(tooShort), findsNothing);
  });

  testWidgets('the national ID refuses letters', (WidgetTester tester) async {
    await _pump(tester);
    await tester.enterText(find.byKey(idKey), 'abcdefghij');
    await tester.pumpAndSettle();
    expect(find.text('أرقام بس، من غير حروف'), findsOneWidget,
        reason: 'a letter in a number field says so in its own words');
  });

  testWidgets('a message does not move the field: the line is reserved',
      (WidgetTester tester) async {
    await _pump(tester);
    await tester.enterText(find.byKey(nameKey), 'أحمد علي');
    await tester.pumpAndSettle();
    final double quiet = tester.getSize(find.byKey(nameKey)).height;

    await tester.enterText(find.byKey(nameKey), 'أ');
    await tester.pumpAndSettle();
    final double loud = tester.getSize(find.byKey(nameKey)).height;

    expect(loud, quiet, reason: 'the reserved line keeps the field its size');
  });
}
