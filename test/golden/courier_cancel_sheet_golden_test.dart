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

/// The cancel sheet over the board he actually taps it on, in both themes, at
/// both steps: the two routes, and the reason list behind «رجّع الشحنة».
const AppUser _courier = AppUser(
  id: 'courier-1',
  phone: '201000000099',
  name: 'منصور',
  role: UserRole.deliveryAgent,
  roles: <UserRole>[UserRole.rider, UserRole.deliveryAgent],
  roleSelected: true,
);

Shipment _carried() => Shipment(
      id: 'ship-carried',
      size: ShipmentSize.small,
      from: const RidePlace(label: '٦ أكتوبر', lat: 30.0, lng: 31.0),
      to: const RidePlace(label: 'المهندسين', lat: 30.1, lng: 31.1),
      price: 45,
      paymentChannel: ShipmentPaymentChannel.cod,
    ).copyWith(
      status: ShipmentStatus.assigned,
      carrierId: 'courier-1',
      paymentStatus: ShipmentPaymentStatus.codToCarrier,
    );

Widget _board() {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      currentUserProvider.overrideWithValue(_courier),
      availableShipmentsProvider.overrideWith(
          (Ref ref) => Stream<List<Shipment>>.value(const <Shipment>[])),
      myShipmentsProvider.overrideWith(
          (Ref ref) => Stream<List<Shipment>>.value(<Shipment>[_carried()])),
      shipmentRepositoryProvider.overrideWithValue(_Demo()),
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

class _Demo extends DemoShipmentRepository {}

void main() {
  setUpAll(loadGoldenFonts);

  for (final String id in <String>['green', 'mocha']) {
    testWidgets('cancel routes, $id', (WidgetTester tester) async {
      ThemeRegistry.select(id);
      addTearDown(() => ThemeRegistry.select('green'));
      useGoldenScreen(tester);

      await tester.pumpWidget(_board());
      await tester.pumpAndSettle();
      await tester.tap(find
          .byKey(const ValueKey<String>('delivery-agent-cancel-ship-carried')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('cancel-route-return')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('cancel-route-bear')),
          findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('baselines/courier_cancel_routes_$id.png'),
      );

      await tester
          .tap(find.byKey(const ValueKey<String>('cancel-route-return')));
      await tester.pumpAndSettle();
      expect(
          find.byKey(
              const ValueKey<String>('cancel-reason-recipient_unreachable')),
          findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('baselines/courier_cancel_reasons_$id.png'),
      );
    });
  }
}
