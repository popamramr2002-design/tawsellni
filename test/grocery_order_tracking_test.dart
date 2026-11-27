import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/widgets/state_views.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/data/grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/grocery_order_model.dart';
import 'package:tawsellni/features/grocery/presentation/order_tracking_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';

/// D4: `/grocery/order/:id` — timeline, live status, receipt, empty/error/loading
/// and the polling fallback.
class _TrackingRepository extends DemoGroceryRepository {
  _TrackingRepository({this.order});

  GroceryOrder? order;
  final StreamController<GroceryOrder?> updates = StreamController<GroceryOrder?>.broadcast();

  bool failStream = false;
  bool failPoll = false;
  bool neverEmits = false;
  int orderByIdCalls = 0;

  @override
  Stream<GroceryOrder?> watchOrder(String id) async* {
    if (neverEmits) {
      await Completer<void>().future;
      return;
    }
    if (failStream) throw const GroceryException('offline');
    yield order;
    yield* updates.stream;
  }

  @override
  Future<GroceryOrder?> orderById(String id) async {
    orderByIdCalls++;
    if (failPoll) throw const GroceryException('offline');
    return order;
  }
}

GroceryOrder _order({
  GroceryOrderStatus status = GroceryOrderStatus.pending,
  String id = 'go-test-1',
}) =>
    GroceryOrder(
      id: id,
      userId: 'u-1',
      status: status,
      total: 96,
      items: const <GroceryOrderItem>[
        GroceryOrderItem(productId: 'gp-tomato', name: 'طماطم بلدي', qty: 2, unitPrice: 18.5),
        GroceryOrderItem(productId: 'gp-milk', name: 'لبن طازج', qty: 1, unitPrice: 22),
      ],
      address: DemoGroceryRepository.demoAddresses.first,
      paymentMethod: 'cash',
      createdAt: DateTime(2026, 11, 26, 12),
      slotLabel: 'في نفس اليوم',
    );

ProviderContainer _container(_TrackingRepository repository) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[groceryRepositoryProvider.overrideWithValue(repository)],
  );
  addTearDown(container.dispose);
  return container;
}

Widget _app(ProviderContainer container, Widget child) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      ),
    );

Widget _routerApp(ProviderContainer container, GoRouter router) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    );

Text _statusText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey<String>('grocery-tracking-status')));

void main() {
  setUp(() {
    FeatureFlags.setGroceryTrackingEnabled(true);
    FeatureFlags.setRealtimeEnabled(true);
  });

  tearDown(() {
    FeatureFlags.setGroceryTrackingEnabled(false);
    FeatureFlags.setRealtimeEnabled(true);
  });

  testWidgets('shows the three timeline steps', (WidgetTester tester) async {
    final _TrackingRepository repository = _TrackingRepository(order: _order());
    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
    ));
    await tester.pump();

    expect(find.text('تم الاستلام'), findsOneWidget);
    expect(find.text('جاري التجهيز'), findsOneWidget);
    expect(find.text('تم التوصيل'), findsOneWidget);
    for (int i = 0; i < 3; i++) {
      expect(find.byKey(ValueKey<String>('grocery-step-$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey<String>('grocery-tracking-eta')), findsOneWidget);
  });

  testWidgets('pending highlights the first step and shows the ETA', (WidgetTester tester) async {
    final _TrackingRepository repository = _TrackingRepository(order: _order());
    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
    ));
    await tester.pump();

    expect(_statusText(tester).data, GroceryOrderStatus.pending.label);
    expect(find.text('٣٠–٤٥ دقيقة'), findsOneWidget);
  });

  testWidgets('a status update rebuilds the timeline', (WidgetTester tester) async {
    final _TrackingRepository repository = _TrackingRepository(order: _order());
    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
    ));
    await tester.pump();
    expect(_statusText(tester).data, 'قيد المراجعة');

    repository.updates.add(_order(status: GroceryOrderStatus.preparing));
    await tester.pump();

    expect(_statusText(tester).data, GroceryOrderStatus.preparing.label);
  });

  testWidgets('delivered closes the timeline', (WidgetTester tester) async {
    final _TrackingRepository repository =
        _TrackingRepository(order: _order(status: GroceryOrderStatus.delivered));
    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
    ));
    await tester.pump();

    expect(_statusText(tester).data, GroceryOrderStatus.delivered.label);
    expect(find.text('تم التوصيل'), findsWidgets);
  });

  testWidgets('a cancelled order shows its own notice instead of the ETA', (WidgetTester tester) async {
    final _TrackingRepository repository =
        _TrackingRepository(order: _order(status: GroceryOrderStatus.cancelled));
    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
    ));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('grocery-tracking-cancelled')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('grocery-tracking-eta')), findsNothing);
  });

  testWidgets('lists the receipt lines and the total', (WidgetTester tester) async {
    final _TrackingRepository repository = _TrackingRepository(order: _order());
    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
    ));
    await tester.pump();

    expect(find.text('طماطم بلدي × 2'), findsOneWidget);
    expect(find.text('لبن طازج × 1'), findsOneWidget);
    expect(find.text('96 ج.م'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('grocery-tracking-items')), findsOneWidget);
  });

  testWidgets('an unknown order shows the empty state', (WidgetTester tester) async {
    final _TrackingRepository repository = _TrackingRepository();
    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-missing'),
    ));
    await tester.pump();

    expect(find.text('لا يوجد طلب بهذا الرقم'), findsOneWidget);
  });

  testWidgets('a broken channel and a broken poll show the error state',
      (WidgetTester tester) async {
    final _TrackingRepository repository = _TrackingRepository(order: _order())
      ..failStream = true
      ..failPoll = true;
    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
    ));
    await tester.pump();
    await tester.pump();

    expect(find.text('تعذّر تحميل الطلب.'), findsOneWidget);
    expect(find.byType(RetryButton), findsOneWidget);
  });

  testWidgets('a silent channel keeps the loading skeleton', (WidgetTester tester) async {
    final _TrackingRepository repository = _TrackingRepository()..neverEmits = true;
    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
    ));

    expect(find.byType(LoadingSkeleton), findsOneWidget);
  });

  testWidgets('realtime off falls back to the poll', (WidgetTester tester) async {
    FeatureFlags.setRealtimeEnabled(false);
    final _TrackingRepository repository = _TrackingRepository(order: _order());

    await tester.pumpWidget(_app(
      _container(repository),
      const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
    ));
    await tester.pump();

    expect(repository.orderByIdCalls, greaterThanOrEqualTo(1));
    expect(_statusText(tester).data, GroceryOrderStatus.pending.label);

    // The poll is a `Timer.periodic`: unmounting the screen lets `autoDispose`
    // cancel it, exactly like popping the route does in the app.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('the support button opens /support', (WidgetTester tester) async {
    final _TrackingRepository repository = _TrackingRepository(order: _order());
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, __) => const GroceryOrderTrackingScreen(orderId: 'go-test-1'),
        ),
        GoRoute(
          path: AppRoutes.support,
          builder: (_, __) => const Scaffold(body: Text('support-marker')),
        ),
      ],
    );

    await tester.pumpWidget(_routerApp(_container(repository), router));
    await tester.pump();

    final Finder support =
        find.byKey(const ValueKey<String>('grocery-tracking-support'));
    await tester.ensureVisible(support);
    await tester.pumpAndSettle();
    await tester.tap(support);
    await tester.pumpAndSettle();

    expect(find.text('support-marker'), findsOneWidget);
  });
}
