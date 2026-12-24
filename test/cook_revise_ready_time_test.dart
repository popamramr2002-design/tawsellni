import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// «تعديل الوقت»: where she may move the promise, and what she is told after.
///
/// Two rules are pinned here, and both are promises to other people. The action
/// appears only in the states the RPC accepts (`accepted`, `preparing`) — offering
/// it after a captain is carrying the food would be a button that always fails.
/// And after it answers she is told the time the customer was told, because a
/// cook and a customer holding different times is the bug this feature exists to
/// prevent.
class _ReviseRepo extends DemoKitchenRepository {
  final List<(String, int)> calls = <(String, int)>[];

  @override
  Future<List<CookKitchen>> myKitchens() async => <CookKitchen>[
        const CookKitchen(id: 'k1', name: 'مطبخ الوعد', area: 'الجيزة', isOpen: true),
      ];

  @override
  Future<List<KitchenOrder>> kitchenOrdersFor(String kitchenId) async => <KitchenOrder>[
        _order('o1', KitchenOrderStatus.accepted),
        _order('o2', KitchenOrderStatus.preparing),
        _order('o3', KitchenOrderStatus.dispatching),
      ];

  @override
  Future<DateTime?> reviseReadyTime(String orderId, int prepMinutes) async {
    calls.add((orderId, prepMinutes));
    return DateTime(2026, 12, 24, 20, 30);
  }

  KitchenOrder _order(String id, KitchenOrderStatus status) => KitchenOrder(
        id: id,
        userId: 'demo-customer-9',
        kitchenId: 'k1',
        status: status,
        subtotal: 70,
        deliveryFee: 15,
        serviceFee: 3,
        total: 88,
        items: const <KitchenOrderItem>[
          KitchenOrderItem(dishId: 'dish-1', name: 'ملوخية', qty: 1, unitPrice: 70),
        ],
        address: const KitchenAddress(
          id: 'demo-address',
          label: 'البيت',
          details: 'فيصل، شارع الملك فيصل، عمارة 12',
          phone: '01012345678',
          isDefault: true,
        ),
        paymentMethod: 'cash',
        createdAt: DateTime(2026, 12, 24, 13, 20),
        customerName: 'منى إبراهيم',
        readyAt: DateTime(2026, 12, 24, 20, 0),
      );
}

void main() {
  Future<void> pump(WidgetTester tester, _ReviseRepo repo) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: GoRouter(
            initialLocation: '/',
            routes: <RouteBase>[
              GoRoute(path: '/', builder: (_, __) => const CookOrdersScreen()),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    // Three frames, because the card list arrives behind a skeleton: one pump
    // shows the placeholder, the next two let the future land and lay out.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the action is offered only where the RPC would accept it',
      (WidgetTester tester) async {
    await pump(tester, _ReviseRepo());

    expect(find.byKey(const ValueKey<String>('cook-order-revise-o1')), findsOneWidget,
        reason: 'accepted: the promise is still hers to move');
    expect(find.byKey(const ValueKey<String>('cook-order-revise-o2')), findsOneWidget,
        reason: 'preparing: still cooking, still hers');
    expect(find.byKey(const ValueKey<String>('cook-order-revise-o3')), findsNothing,
        reason: 'a captain is carrying it; the server would refuse, so the button must not exist');
  });

  testWidgets('she is told the time the customer was told', (WidgetTester tester) async {
    final _ReviseRepo repo = _ReviseRepo();
    await pump(tester, repo);

    await tester.tap(find.byKey(const ValueKey<String>('cook-order-revise-o2')));
    await tester.pumpAndSettle();

    final Finder field = find.byKey(const ValueKey<String>('cook-order-edit-time-field'));
    expect(field, findsOneWidget);
    await tester.enterText(field, '45');
    await tester.tap(find.byKey(const ValueKey<String>('cook-order-edit-time-save')));
    await tester.pumpAndSettle();

    expect(repo.calls, <(String, int)>[('o2', 45)],
        reason: 'minutes from now reach the repository; the server turns them into the instant');
    expect(find.textContaining('والعميل اتبلّغ'), findsOneWidget,
        reason: 'the confirmation carries the clock time he was given');
  });
}
