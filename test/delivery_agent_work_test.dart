import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/shipping/data/delivery_agent_repository.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/presentation/delivery_agent_work_screen.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';

/// The courier's board: the side of the delivery service that did not exist.
///
/// His words: «ظهر دور مندوب بس عند الضغط عليه بتفتح شاشة طلب مندوب وليس أوردر
/// توصيل» — the role's landing was the customer's booking page, and there was no
/// screen where a courier could take a parcel.
const AppUser _courier = AppUser(
  id: 'courier-1',
  phone: '201000000099',
  name: 'منصور',
  role: UserRole.deliveryAgent,
  roles: <UserRole>[UserRole.rider, UserRole.deliveryAgent],
  roleSelected: true,
);

Shipment _parcel(String id, {String from = 'شارع الجمهورية', String to = 'كورنيش النيل'}) {
  return Shipment(
    id: id,
    size: ShipmentSize.small,
    from: RidePlace(label: from, lat: 30.0, lng: 31.0),
    to: RidePlace(label: to, lat: 30.1, lng: 31.1),
    price: 45,
    paymentChannel: ShipmentPaymentChannel.cod,
  );
}

Widget _app({
  required List<Shipment> jobs,
  List<Shipment> mine = const <Shipment>[],
  bool available = true,
  DemoDeliveryAgentRepository? agent,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      currentUserProvider.overrideWithValue(_courier),
      availableShipmentsProvider.overrideWith((Ref ref) => Stream<List<Shipment>>.value(jobs)),
      myShipmentsProvider.overrideWith((Ref ref) => Stream<List<Shipment>>.value(mine)),
      shipmentRepositoryProvider.overrideWithValue(_AcceptingRepository()),
      deliveryServiceOnProvider.overrideWith((Ref ref) async => available),
      if (agent != null) deliveryAgentRepositoryProvider.overrideWithValue(agent),
    ],
  );
  addTearDown(container.dispose);
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(path: '/', builder: (_, __) => const DeliveryAgentWorkScreen()),
      GoRoute(
        path: '/ship/tracking/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('marker-tracking-${state.pathParameters['id']}')),
      ),
    ],
  );
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: router,
      builder: (BuildContext context, Widget? child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
}

void main() {
  _repositoryTests();

  testWidgets('the courier sees the parcels waiting for one', (WidgetTester tester) async {
    await tester.pumpWidget(_app(jobs: <Shipment>[_parcel('ship-1'), _parcel('ship-2')]));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('delivery-agent-job-ship-1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('delivery-agent-job-ship-2')), findsOneWidget);
    expect(find.text('شارع الجمهورية'), findsWidgets);
    // The courier's own screen, not the customer's booking page.
    expect(find.text('اطلب مندوب التوصيل الآن'), findsNothing);
  });

  testWidgets('an empty board says so instead of showing a blank screen',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(jobs: const <Shipment>[]));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('delivery-agent-no-jobs')), findsOneWidget);
  });

  testWidgets('accept opens the request first, and the answer is inside it',
      (WidgetTester tester) async {
    // His words, 24 Dec: «اريد زر قبول ورفض فى الطلب وعند الضغط عليه تظهر تفاصيل
    // الطلب». So the card's accept shows the request, and the accept that acts is
    // the one inside the sheet.
    await tester.pumpWidget(_app(jobs: <Shipment>[_parcel('ship-9')]));
    await tester.pump();
    await tester.pumpAndSettle();

    final Finder accept = find.byKey(const ValueKey<String>('delivery-agent-accept-ship-9'));
    await tester.ensureVisible(accept);
    await tester.tap(accept);
    await tester.pumpAndSettle();

    // The request is open, with the parcel's own facts on it, and nothing has
    // been accepted yet.
    expect(find.byKey(const ValueKey<String>('delivery-agent-sheet-accept-ship-9')), findsOneWidget);
    expect(find.text('marker-tracking-ship-9'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('delivery-agent-sheet-accept-ship-9')));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('marker-tracking-ship-9'), findsOneWidget);
  });

  testWidgets('an accepted parcel lives in «شغالي» with its next action',
      (WidgetTester tester) async {
    // The board has to keep a parcel he accepted: the auction list drops it the
    // moment it is his, and without the second list it would vanish.
    final Shipment carried = _parcel('ship-carried').copyWith(
      status: ShipmentStatus.assigned,
      carrierId: 'courier-1',
      paymentStatus: ShipmentPaymentStatus.codToCarrier,
      paymentChannel: ShipmentPaymentChannel.cod,
    );
    await tester.pumpWidget(_app(jobs: const <Shipment>[], mine: <Shipment>[carried]));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('delivery-agent-my-job-ship-carried')), findsOneWidget);
    final Finder next = find.byKey(const ValueKey<String>('delivery-agent-next-ship-carried'));
    expect(next, findsOneWidget);
    expect(find.text('استلمت'), findsOneWidget);
  });

  testWidgets('cancel is offered on a parcel he holds, and not while it is returning',
      (WidgetTester tester) async {
    Shipment carried(ShipmentStatus status) => _parcel('ship-rel').copyWith(
          status: status,
          carrierId: 'courier-1',
          paymentStatus: ShipmentPaymentStatus.codToCarrier,
          paymentChannel: ShipmentPaymentChannel.cod,
        );

    await tester.pumpWidget(_app(
      jobs: const <Shipment>[],
      mine: <Shipment>[carried(ShipmentStatus.assigned)],
    ));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('delivery-agent-cancel-ship-rel')), findsOneWidget);

    // After pickup the cancel is still the action — it opens the return — so it
    // stays; only an open return takes it away.
    await tester.pumpWidget(_app(
      jobs: const <Shipment>[],
      mine: <Shipment>[carried(ShipmentStatus.pickedUp)],
    ));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('delivery-agent-cancel-ship-rel')), findsOneWidget);

    await tester.pumpWidget(_app(
      jobs: const <Shipment>[],
      mine: <Shipment>[carried(ShipmentStatus.returning)],
    ));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('delivery-agent-cancel-ship-rel')), findsNothing);
  });

  testWidgets('rejecting hides the card for this courier and the undo brings it back',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(jobs: <Shipment>[_parcel('ship-5')]));
    await tester.pump();
    await tester.pumpAndSettle();

    final Finder reject = find.byKey(const ValueKey<String>('delivery-agent-reject-ship-5'));
    await tester.ensureVisible(reject);
    await tester.tap(reject);
    await tester.pumpAndSettle();

    // Reject opens the request too, and the card is still there until the answer
    // inside the sheet is given.
    expect(find.byKey(const ValueKey<String>('delivery-agent-sheet-reject-ship-5')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('delivery-agent-job-ship-5')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('delivery-agent-sheet-reject-ship-5')));
    // The snackbar slides in; settling it is what makes the undo reachable, or the
    // tap lands where the action is about to be rather than where it is.
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('delivery-agent-job-ship-5')), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('delivery-agent-undo')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('delivery-agent-job-ship-5')), findsOneWidget);
  });

  testWidgets('a service that is switched off shows no jobs, and says where the switch is',
      (WidgetTester tester) async {
    // His design: «الخدمات» in settings, one switch per service, and only the
    // switched-on services appear in the jobs list.
    await tester.pumpWidget(
      _app(jobs: <Shipment>[_parcel('ship-3')], available: false),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('delivery-agent-service-off')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('delivery-agent-job-ship-3')), findsNothing);
  });
}

/// Accepts whatever it is asked for: the board's job is to hand the parcel to
/// the tracking screen, and the demo repository only knows its own fixtures.
class _AcceptingRepository extends DemoShipmentRepository {
  final List<String> accepted = <String>[];

  @override
  Future<ShipmentActionOutcome> acceptShipment(String shipmentId) async {
    accepted.add(shipmentId);
    return ShipmentActionOutcome(
      ok: true,
      paymentStatus: ShipmentPaymentStatus.codToCarrier,
    );
  }
}

/// Records what the settings switch would write.
class DemoDeliveryAgentRepository extends DeliveryAgentRepository {
  DemoDeliveryAgentRepository() : super(demo: true);

  bool? written;

  @override
  Future<void> setServiceOn(bool value) async {
    written = value;
  }
}

/// The switch itself: demo mode round-trips, and a missing row is not an error.
void _repositoryTests() {
  test('the service switch round-trips in demo mode', () async {
    final DeliveryAgentRepository repo = DeliveryAgentRepository(demo: true);
    DeliveryAgentRepository.demoServiceOn = false;
    expect(await repo.serviceOn(), isFalse);
    await repo.setServiceOn(true);
    expect(await repo.serviceOn(), isTrue);
    await repo.setServiceOn(false);
    expect(await repo.serviceOn(), isFalse);
  });
}
