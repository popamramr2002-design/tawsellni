import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/debug/unknown_values_banner.dart';
import 'package:tawsellni/core/router/role_routing.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/core/network/supabase_providers.dart';
import 'package:tawsellni/core/utils/json_utils.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/providers/cook_orders_channel.dart';

/// The cook's role, the loud fallback, and where she is routed.
///
/// The failure this file is built around: `enumByName(..., UserRole.rider)`
/// turned an unknown role into a rider with no error, so a cook signed in and
/// saw the customer home with nobody the wiser. The value is known now, and the
/// fallback says so out loud when it happens again.
void main() {
  setUp(debugUnknownValues.clear);

  group('the cook role exists and round-trips', () {
    test('parsing "cook" gives the cook, not a rider', () {
      expect(enumByName(UserRole.values, 'cook', UserRole.rider), UserRole.cook);
      expect(UserRole.cook.apiValue, 'cook');
      expect(UserRole.cook.label, isNotEmpty);
    });

    test('a user row with role "cook" is a cook', () {
      final AppUser user = AppUser.fromMap(<String, dynamic>{
        'id': 'u1',
        'phone': '+201000000000',
        'role': 'cook',
        'roles': <String>['cook'],
      });
      expect(user.isCook, isTrue);
      expect(user.isCaptain, isFalse);
      expect(user.role, UserRole.cook);
    });

    test('the roles list keeps the cook too', () {
      final AppUser user = AppUser.fromMap(<String, dynamic>{
        'id': 'u1',
        'phone': '+201000000000',
        'role': 'cook',
        'roles': <String>['rider', 'cook'],
      });
      expect(user.roles, contains(UserRole.cook));
      expect(user.hasRole(UserRole.cook), isTrue);
    });
  });

  group('an unknown value is loud, and still safe', () {
    test('an unknown role falls back to rider', () {
      final UserRole role = enumByName(UserRole.values, 'chef', UserRole.rider);
      expect(role, UserRole.rider);
    });

    test('and the fallback is recorded with the value it did not know', () {
      enumByName(UserRole.values, 'chef', UserRole.rider);
      expect(debugUnknownValues, hasLength(1));
      expect(debugUnknownValues.single, contains('chef'));
      expect(debugUnknownValues.single, contains('UserRole'));
    });

    test('the same value twice is recorded once, and the list is bounded', () {
      for (int i = 0; i < 40; i++) {
        enumByName(UserRole.values, 'value-$i', UserRole.rider);
      }
      enumByName(UserRole.values, 'value-0', UserRole.rider);
      expect(debugUnknownValues.length, kDebugUnknownValuesLimit);
      expect(debugUnknownValues.where((String m) => m.contains('value-0')), hasLength(1));
    });

    test('an unknown order status is recorded, not silently pending', () {
      expect(kitchenOrderStatusFrom('pending'), KitchenOrderStatus.pending);
      expect(debugUnknownValues, isEmpty);

      expect(kitchenOrderStatusFrom('teleported'), KitchenOrderStatus.pending);
      expect(debugUnknownValues.single, contains('teleported'));
    });
  });

  group('the two new order states parse', () {
    test('dispatching', () {
      expect(kitchenOrderStatusFrom('dispatching'), KitchenOrderStatus.dispatching);
      expect(KitchenOrderStatus.dispatching.labelKey, 'kitchenOrderStatus_dispatching');
    });

    test('dispatch_stalled', () {
      expect(kitchenOrderStatusFrom('dispatch_stalled'), KitchenOrderStatus.dispatchStalled);
      expect(
        KitchenOrderStatus.dispatchStalled.labelKey,
        'kitchenOrderStatus_dispatch_stalled',
      );
    });

    test('settled means she has nothing left to do', () {
      expect(KitchenOrderStatus.delivered.isSettled, isTrue);
      expect(KitchenOrderStatus.onTheWay.isSettled, isTrue);
      expect(KitchenOrderStatus.dispatching.isSettled, isFalse);
      expect(KitchenOrderStatus.preparing.isSettled, isFalse);
    });
  });

  group('routing sends the cook to her own screens and keeps others out', () {
    test('a cook lands on her panel from an entry route', () {
      for (final String location in <String>[
        AppRoutes.home,
        AppRoutes.riderShellHome,
      ]) {
        expect(
          cookRouteRedirect(isCook: true, location: location, isEntry: true),
          AppRoutes.cook,
          reason: location,
        );
      }
    });

    test('a cook is not caged outside her panel', () {
      // She may order from any kitchen, so she may stand where a customer may.
      // The redirect used to fire on every route outside /cook, which is what
      // made browsing a storefront read as a permission error.
      for (final String location in <String>[
        AppRoutes.kitchens,
        AppRoutes.market,
        AppRoutes.account,
        AppRoutes.support,
      ]) {
        expect(
          cookRouteRedirect(isCook: true, location: location),
          isNull,
          reason: location,
        );
      }
    });

    test('a cook stays on her own screens', () {
      expect(cookRouteRedirect(isCook: true, location: AppRoutes.cook), isNull);
      expect(cookRouteRedirect(isCook: true, location: AppRoutes.cookMenu), isNull);
    });

    test('nobody else opens them, once the answer is a known no', () {
      // A known non-owner is refused. An unknown answer is not a no: see the
      // tri-state case below, which is the one that cost the owner his panel.
      expect(
        cookRouteRedirect(
          isCook: false,
          ownerAnswer: KitchenOwnerAnswer.notOwner,
          location: AppRoutes.cook,
        ),
        AppRoutes.home,
      );
      expect(
        cookRouteRedirect(
          isCook: false,
          ownerAnswer: KitchenOwnerAnswer.notOwner,
          location: AppRoutes.cookMenu,
        ),
        AppRoutes.home,
      );
    });

    test('a failed or unread answer lets an owner through, a known no does not', () {
      // The guard cannot tell "she has no kitchen" from "I could not ask" unless
      // it says so. Unknown must not lock her out of her own panel.
      expect(
        cookRouteRedirect(isCook: false, location: AppRoutes.cook),
        isNull,
        reason: 'unknown must not be read as notOwner',
      );
      expect(
        cookRouteRedirect(
          isCook: false,
          ownerAnswer: KitchenOwnerAnswer.unknown,
          location: AppRoutes.cookMenu,
        ),
        isNull,
      );
      expect(
        cookRouteRedirect(
          isCook: false,
          ownerAnswer: KitchenOwnerAnswer.notOwner,
          location: AppRoutes.cook,
        ),
        AppRoutes.home,
      );
    });

    test('an approved owner may open her own panel', () {
      // Approval does not make her a `cook` account; the operator links her
      // later. Until then the storefront entry is her only door to her panel,
      // and the storefront's kitchen page is the customer's view, not hers.
      expect(
        cookRouteRedirect(isCook: false, ownerAnswer: KitchenOwnerAnswer.owner, location: AppRoutes.cook),
        isNull,
      );
      expect(
        cookRouteRedirect(isCook: false, ownerAnswer: KitchenOwnerAnswer.owner, location: AppRoutes.cookMenu),
        isNull,
      );
      // The owner flag opens the cook screens and nothing else.
      expect(
        cookRouteRedirect(isCook: false, ownerAnswer: KitchenOwnerAnswer.owner, location: AppRoutes.kitchens),
        isNull,
      );
    });

    test('and everyone else is left alone', () {
      expect(cookRouteRedirect(isCook: false, location: AppRoutes.kitchens), isNull);
      expect(cookRouteRedirect(isCook: false, location: AppRoutes.home), isNull);
    });
  });

  group('her kitchen carries an area and no street', () {
    test('my_kitchens() row parses', () {
      final CookKitchen kitchen = CookKitchen.fromMap(<String, dynamic>{
        'kitchen_id': 'k1',
        'name': 'مطبخ',
        'area': 'فيصل',
        'is_open': false,
        'member_role': 'cook',
      });
      expect(kitchen.id, 'k1');
      expect(kitchen.area, 'فيصل');
      expect(kitchen.isOpen, isFalse);
    });
  });

  group('the debug strip', () {
    testWidgets('is invisible while nothing went wrong', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: UnknownValuesBanner(child: Text('body', textDirection: TextDirection.rtl)),
        ),
      );
      expect(find.text('body'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>(UnknownValuesBanner.textKey)), findsNothing);
    });

    testWidgets('appears when a value fell back, and names it', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: UnknownValuesBanner(child: Text('body', textDirection: TextDirection.rtl)),
        ),
      );
      enumByName(UserRole.values, 'chef', UserRole.rider);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byKey(const ValueKey<String>(UnknownValuesBanner.textKey)), findsOneWidget);
      expect(find.textContaining('chef'), findsOneWidget);
    });
  });

  group('the channel tells the screen how it is keeping the list current', () {
    test('no backend means polling, and the interval is stated', () {
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[supabaseClientProvider.overrideWithValue(null)],
      );
      addTearDown(container.dispose);
      final CookChannelState state =
          container.read(cookOrdersChannelProvider('kitchen-1'));
      expect(state, CookChannelState.polling);
      expect(CookOrdersChannelController.pollInterval.inSeconds, 25);
    });

    test('the two states read differently on screen', () {
      // Both keys exist in both languages: a state with no sentence would show
      // its raw key on her screen.
      expect(kArabicStrings['cookChannelLive'], isNotNull);
      expect(kArabicStrings['cookChannelPolling'], isNotNull);
      expect(kArabicStrings['cookChannelLive'], isNot(kArabicStrings['cookChannelPolling']));
    });
  });
}
