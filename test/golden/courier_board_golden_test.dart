@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/theme/theme_tokens.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/data/delivery_agent_repository.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/presentation/delivery_agent_work_screen.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';

import 'golden_harness.dart';

/// The courier board in the two themes the owner signed off: the default green
/// and موكا. A token's hex value is not evidence that a card reads on it — these
/// two images are.
const AppUser _courier = AppUser(
  id: 'courier-1',
  phone: '201000000099',
  name: 'منصور',
  role: UserRole.deliveryAgent,
  roles: <UserRole>[UserRole.rider, UserRole.deliveryAgent],
  roleSelected: true,
);

Shipment _parcel(String id,
    {String from = 'شارع الجمهورية', String to = 'كورنيش النيل'}) {
  return Shipment(
    id: id,
    size: ShipmentSize.small,
    from: RidePlace(label: from, lat: 30.0, lng: 31.0),
    to: RidePlace(label: to, lat: 30.1, lng: 31.1),
    price: 45,
    paymentChannel: ShipmentPaymentChannel.cod,
  );
}

Widget _app(
    {required List<Shipment> jobs, List<Shipment> mine = const <Shipment>[]}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      currentUserProvider.overrideWithValue(_courier),
      availableShipmentsProvider
          .overrideWith((Ref ref) => Stream<List<Shipment>>.value(jobs)),
      myShipmentsProvider
          .overrideWith((Ref ref) => Stream<List<Shipment>>.value(mine)),
      shipmentRepositoryProvider.overrideWithValue(_NoopRepository()),
      deliveryServiceOnProvider.overrideWith((Ref ref) async => true),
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
            const Scaffold(body: Text('marker')),
      ),
    ],
  );
  return goldenRouterApp(router, container: container, theme: AppTheme.light());
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final String id in <String>['green', 'mocha']) {
    testWidgets('courier board, $id', (WidgetTester tester) async {
      ThemeRegistry.select(id);
      addTearDown(() => ThemeRegistry.select('green'));
      useGoldenScreen(tester);

      final Shipment carried =
          _parcel('ship-carried', from: '٦ أكتوبر', to: 'المهندسين').copyWith(
        status: ShipmentStatus.assigned,
        carrierId: 'courier-1',
        paymentStatus: ShipmentPaymentStatus.codToCarrier,
        paymentChannel: ShipmentPaymentChannel.cod,
      );

      await tester.pumpWidget(
        _app(
          jobs: <Shipment>[
            _parcel('ship-1'),
            _parcel('ship-2', from: 'الدقي', to: 'الزمالك'),
          ],
          mine: <Shipment>[carried],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));

      await expectLater(
        find.byType(DeliveryAgentWorkScreen),
        matchesGoldenFile('baselines/courier_board_$id.png'),
      );
    });
  }
}

class _NoopRepository extends DemoShipmentRepository {
  @override
  Future<ShipmentActionOutcome> acceptShipment(String shipmentId) async =>
      const ShipmentActionOutcome(ok: true);
}
