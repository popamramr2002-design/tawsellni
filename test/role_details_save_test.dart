import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/auth/presentation/role_details_screen.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/vehicles/domain/entities/vehicle_type.dart';
import 'package:tawsellni/features/vehicles/presentation/providers/vehicle_type_providers.dart';

/// The door has to hand something on. These tests read what the screen gives the
/// repository — the vehicle row and the two licence rows — because a form that
/// shows a plate and drops it is the defect, not the feature.
void main() {
  const List<VehicleType> catalogue = <VehicleType>[
    VehicleType(key: 'scooter', nameAr: 'موتوسيكل'),
    VehicleType(key: 'tricycle', nameAr: 'توك توك'),
    VehicleType(key: 'private', nameAr: 'سيارة ملاكي'),
  ];

  const AppUser captain = AppUser(
    id: 'u-1',
    phone: '201148414661',
    name: 'كريم',
    role: UserRole.captain,
    roles: <UserRole>[UserRole.captain, UserRole.deliveryAgent],
    roleSelected: true,
  );

  const AppUser rider = AppUser(
    id: 'u-1',
    phone: '201148414661',
    name: 'كريم',
    role: UserRole.rider,
    roles: <UserRole>[UserRole.rider],
    roleSelected: true,
  );

  Future<GoRouter> pumpForm(
    WidgetTester tester,
    AppUser user,
    DocumentsRepository repo, {
    List<UserRole> roles = const <UserRole>[UserRole.captain, UserRole.deliveryAgent],
    bool settle = true,
  }) async {
    final GoRouter router = GoRouter(
      initialLocation: AppRoutes.roleDetails,
      routes: <RouteBase>[
        GoRoute(
          path: AppRoutes.roleDetails,
          builder: (_, __) => RoleDetailsScreen(roles: roles),
        ),
        GoRoute(
          path: AppRoutes.roleActivation,
          builder: (_, __) => const Scaffold(body: Text('activation')),
        ),
      ],
    );
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          currentUserProvider.overrideWithValue(user),
          documentsRepositoryProvider.overrideWithValue(repo),
          vehicleTypeCatalogueProvider
              .overrideWith((Ref ref) => catalogue),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      // A waiting button spins, and a spinner never settles: pump frames instead.
      await tester.pump();
      await tester.pump();
    }
    expect(find.byType(RoleDetailsScreen), findsOneWidget);
    return router;
  }

  testWidgets('a driver’s vehicle and both licences reach the repository',
      (WidgetTester tester) async {
    final _RecordingDocuments repo = _RecordingDocuments();
    await pumpForm(tester, captain, repo);

    // A driver owes papers, so the button is the papers step.
    expect(find.text('كمّل للمستندات'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('role-details-vehicle-0-scooter')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey<String>('role-details-plate-0')), 'س ط ص 4821');
    await tester.enterText(
        find.byKey(const ValueKey<String>('role-details-driving-licence-0')), '7712345');
    await tester.enterText(
        find.byKey(const ValueKey<String>('role-details-vehicle-licence-0')), '9931002');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('role-details-continue')));
    await tester.pumpAndSettle();

    expect(repo.savedVehicles, hasLength(1));
    expect(repo.savedVehicles.single['type'], 'scooter');
    expect(repo.savedVehicles.single['plate'], 'س ط ص 4821');

    expect(repo.documents.keys,
        containsAll(<String>['driving_license', 'vehicle_license']));
    expect(repo.documents['driving_license']!.number, '7712345');
    expect(repo.documents['vehicle_license']!.number, '9931002');
    // The vehicle's paper is filed against the vehicle; his own licence is not.
    expect(repo.documents['vehicle_license']!.vehicleId, 'vehicle-1');
    expect(repo.documents['driving_license']!.vehicleId, isNull);
    // No paper was uploaded, so nothing may claim to be submitted.
    expect(repo.documents['driving_license']!.status, 'missing');
    expect(find.text('activation'), findsOneWidget);
  });

  testWidgets('adding a second vehicle writes two rows, not one',
      (WidgetTester tester) async {
    final _RecordingDocuments repo = _RecordingDocuments();
    await pumpForm(tester, captain, repo);

    await tester.tap(find.byKey(const ValueKey<String>('role-details-add-vehicle')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('role-details-vehicle-0-scooter')));
    await tester.enterText(
        find.byKey(const ValueKey<String>('role-details-plate-0')), 'س ط ص 4821');
    final Finder secondKind =
        find.byKey(const ValueKey<String>('role-details-vehicle-1-private'));
    await tester.ensureVisible(secondKind);
    await tester.pumpAndSettle();
    await tester.tap(secondKind);
    final Finder secondPlate =
        find.byKey(const ValueKey<String>('role-details-plate-1'));
    await tester.ensureVisible(secondPlate);
    await tester.pumpAndSettle();
    await tester.enterText(secondPlate, 'ر ن م 9931');
    await tester.pumpAndSettle();

    final Finder go = find.byKey(const ValueKey<String>('role-details-continue'));
    await tester.ensureVisible(go);
    await tester.pumpAndSettle();
    await tester.tap(go);
    await tester.pumpAndSettle();

    expect(repo.savedVehicles, hasLength(2));
    expect(repo.savedVehicles[1]['plate'], 'ر ن م 9931');
    // The licences are one per person: no second set is invented.
    expect(repo.documents, isEmpty);
  });

  testWidgets('a plate-less vehicle is refused, and nothing is written',
      (WidgetTester tester) async {
    final _RecordingDocuments repo = _RecordingDocuments();
    await pumpForm(tester, captain, repo);

    await tester.tap(find.byKey(const ValueKey<String>('role-details-vehicle-0-scooter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('role-details-continue')));
    await tester.pumpAndSettle();

    expect(repo.savedVehicles, isEmpty);
    expect(repo.documents, isEmpty);
    expect(find.text('اكتب رقم اللوحة'), findsOneWidget);
  });

  testWidgets('the button waits for the papers answer instead of changing its word',
      (WidgetTester tester) async {
    final _SlowPapers repo = _SlowPapers();
    await pumpForm(tester, rider, repo,
        roles: const <UserRole>[UserRole.rider], settle: false);

    // The requirement has not answered: no word to press, and nothing happens.
    expect(find.text('يلا بينا'), findsNothing);
    expect(find.text('كمّل للمستندات'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await tester.tap(find.byKey(const ValueKey<String>('role-details-continue')));
    await tester.pump();
    expect(find.text('activation'), findsNothing);

    // The answer lands once, and the button settles on one word.
    repo.gate.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('يلا بينا'), findsOneWidget);
    expect(find.text('كمّل للمستندات'), findsNothing);
  });

  testWidgets('a rider’s form asks nothing about vehicles',
      (WidgetTester tester) async {
    final _RecordingDocuments repo = _RecordingDocuments();
    await pumpForm(tester, rider, repo, roles: const <UserRole>[UserRole.rider]);

    expect(find.byKey(const ValueKey<String>('role-details-vehicle-card-0')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('role-details-add-vehicle')), findsNothing);

    // A passenger owes nothing: the button does not promise a papers step, and
    // the sentence about «الخطوة اللي بعدها» is gone with it.
    expect(find.text('يلا بينا'), findsOneWidget);
    expect(find.text('كمّل للمستندات'), findsNothing);
    expect(find.textContaining('المستندات اللي بترفعها'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('role-details-continue')));
    await tester.pumpAndSettle();
    expect(repo.savedVehicles, isEmpty);
  });
}

/// A requirement read that has not answered yet: the button must wait rather
/// than show one word and then another.
class _SlowPapers extends DocumentsRepository {
  _SlowPapers() : super(client: null, demo: true, userId: 'test-user');

  final Completer<bool?> gate = Completer<bool?>();

  @override
  Future<bool?> rolesOwePapers(List<UserRole> roles) => gate.future;
}

/// Records what the screen asked to save. The network write is the repository's
/// business; what the screen must get right is the payload.
class _RecordingDocuments extends DocumentsRepository {
  _RecordingDocuments() : super(client: null, demo: true, userId: 'test-user');

  final List<Map<String, dynamic>> savedVehicles = <Map<String, dynamic>>[];
  final Map<String, ({String? number, DateTime? expiresAt, String status, String? vehicleId})>
      documents = <String,
          ({String? number, DateTime? expiresAt, String status, String? vehicleId})>{};

  @override
  Future<String?> saveVehicle(Map<String, dynamic> payload,
      {String? vehicleId, bool create = false}) async {
    savedVehicles.add(payload);
    return 'vehicle-${savedVehicles.length}';
  }

  @override
  Future<void> saveCaptainBasics({
    String? experienceYears,
    String? fullName,
    String? nationality,
    DateTime? birthDate,
    String? gender,
    String? operatingGovernorateId,
  }) async {}

  @override
  Future<CaptainDocument> saveDocument({
    required DocumentKind kind,
    required DocumentSide side,
    String? storagePath,
    String? number,
    DateTime? expiresAt,
    UserRole role = UserRole.captain,
    String? vehicleId,
    String status = 'pending',
  }) async {
    documents[kind.apiValue] =
        (number: number, expiresAt: expiresAt, status: status, vehicleId: vehicleId);
    return CaptainDocument(
      id: 'doc-${kind.apiValue}',
      kind: kind,
      side: side,
      number: number,
      status: status == 'missing' ? DocumentStatus.missing : DocumentStatus.pending,
      expiresAt: expiresAt,
    );
  }
}
