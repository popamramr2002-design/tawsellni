import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/navigation/widgets/delivery_agent_drawer.dart';
import 'package:tawsellni/features/navigation/widgets/service_drawer.dart';
import 'package:tawsellni/features/navigation/widgets/service_scaffold.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';
import 'package:tawsellni/features/support/presentation/notifications_screen.dart';

/// The menu follows the role, not the screen it was built for.
///
/// His words: «غيرت الدور الى مندوب لم يتم تحديث القائمة الجانبية وظهرت قائمة التى
/// تظهر للراكب» — he switched to مندوب, the «تبديل الدور» row said مندوب, and the
/// menu above it was still the rider's.
///
/// The account was never the problem: the switch wrote `users.role` and the role
/// row read it. The menu was decided by the screen (`ServiceScaffold` defaulted
/// to the customer's drawer, and a captain's screens passed `isCaptain: true`),
/// so a courier's screen had no way to say "this menu is mine". These tests pin
/// the rule that replaced it: one role, one menu, decided in one place.
///
/// The role is held in a provider here so a test can change it the way the
/// switch does — by writing the account — and then look at the same screen.
final StateProvider<UserRole> roleInForce =
    StateProvider<UserRole>((Ref ref) => UserRole.rider);

const AppUser _account = AppUser(
  id: 'account-1',
  phone: '201148414661',
  name: 'عمرو عبد السميع راكب',
  roles: <UserRole>[UserRole.rider, UserRole.deliveryAgent, UserRole.captain],
  roleSelected: true,
);

/// A service screen with nothing declared about whose menu it is — the shape
/// `/delivery-agent/work` had when it opened the customer's drawer.
Widget _app({required String serviceId}) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, __) => ServiceScaffold(
          serviceId: serviceId,
          title: 'شاشة',
          body: const Text('body'),
        ),
      ),
    ],
  );
  return ProviderScope(
    overrides: <Override>[
      currentUserProvider.overrideWith(
        (Ref ref) => _account.copyWith(role: ref.watch(roleInForce)),
      ),
      kitchenOwnerStatusProvider.overrideWith(
        (Ref ref) async => const KitchenOwnerStatus(state: KitchenOwnerState.none),
      ),
      notificationsProvider.overrideWith((Ref ref) async => const <AppNotification>[]),
    ],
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
  testWidgets('a courier opens his own menu, not the rider one he reported',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(serviceId: 'delivery_agent_work'));
    await tester.pump();

    // The account acts as a courier for this test.
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ServiceScaffold)));
    container.read(roleInForce.notifier).state = UserRole.deliveryAgent;
    await tester.pump();

    await tester.tap(
      find.byKey(const ValueKey<String>('delivery-agent-drawer-btn-delivery_agent_work')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DeliveryAgentDrawer), findsOneWidget);
    expect(find.byType(ServiceDrawer), findsNothing);
    // His work, named the way his board names it.
    expect(
      find.byKey(const ValueKey<String>('delivery-agent-drawer-item-delivery_agent_work')),
      findsOneWidget,
    );
    // And none of the customer rows he was looking at instead.
    expect(find.byKey(const ValueKey<String>('drawer-item-delivery')), findsNothing);
    expect(find.byKey(const ValueKey<String>('drawer-item-kitchens')), findsNothing);
  });

  testWidgets('switching the role swaps the menu on the same screen, with no restart',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(serviceId: 'home'));
    await tester.pump();

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ServiceScaffold)));

    // He starts as a rider: the customer menu.
    await tester.tap(find.byKey(const ValueKey<String>('drawer-btn-home')));
    await tester.pumpAndSettle();
    expect(find.byType(ServiceDrawer), findsOneWidget);
    expect(find.byType(DeliveryAgentDrawer), findsNothing);

    // Close it, switch the role the way `switchActiveRole` does, and open it
    // again from the very same screen.
    Navigator.of(tester.element(find.byType(ServiceDrawer))).pop();
    await tester.pumpAndSettle();

    container.read(roleInForce.notifier).state = UserRole.deliveryAgent;
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('delivery-agent-drawer-btn-home')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DeliveryAgentDrawer), findsOneWidget);
    expect(find.byType(ServiceDrawer), findsNothing);
  });

  testWidgets('the role row in the menu names the role that chose it',
      (WidgetTester tester) async {
    // The row and the menu read the same value, so they cannot disagree the way
    // his screenshot showed them disagreeing.
    await tester.pumpWidget(_app(serviceId: 'home'));
    await tester.pump();

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ServiceScaffold)));
    container.read(roleInForce.notifier).state = UserRole.deliveryAgent;
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('delivery-agent-drawer-btn-home')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('delivery-agent-drawer-item-switch-role')),
      findsOneWidget,
    );
    expect(find.text('مندوب'), findsWidgets);
  });

  // The button test above pumps a router with one route, so `canPop()` is
  // always false and the branch the live app takes is never walked. He found
  // the result on a device: a new customer's home showed a back arrow where the
  // menu button belongs, and the role switcher lives in that menu.
  testWidgets('home keeps the menu button even when the stack can pop',
      (WidgetTester tester) async {
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('root'))),
        GoRoute(
          path: '/home',
          builder: (_, __) => const ServiceScaffold(
            serviceId: 'home',
            title: 'الرئيسية',
            body: Text('body'),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          currentUserProvider.overrideWith((Ref ref) => _account),
          kitchenOwnerStatusProvider.overrideWith(
            (Ref ref) async => const KitchenOwnerStatus(state: KitchenOwnerState.none),
          ),
          notificationsProvider.overrideWith((Ref ref) async => const <AppNotification>[]),
        ],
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
    await tester.pumpAndSettle();

    // Push home on top of the root, the way the sign-up flow leaves the stack.
    router.push('/home');
    await tester.pumpAndSettle();

    expect(router.canPop(), isTrue, reason: 'this is the path the device takes');
    expect(find.byKey(const ValueKey<String>('drawer-btn-home')), findsOneWidget,
        reason: 'home is a root: the menu button must survive a poppable stack');
  });
}
