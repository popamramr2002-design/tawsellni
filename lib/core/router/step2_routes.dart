import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../features/_placeholders/placeholder_screen.dart';
import '../../features/captain/presentation/captain_stats_screen.dart';
import '../../features/captain/presentation/captain_vehicle_screen.dart';
import '../../features/captain/presentation/pin_entry_screen.dart';
import '../../features/grocery/presentation/cart_screen.dart';
import '../../features/grocery/presentation/checkout_screen.dart';
import '../../features/grocery/presentation/grocery_home_screen.dart';
import '../../features/grocery/presentation/order_tracking_screen.dart';
import '../../features/grocery/presentation/product_detail_screen.dart';
import '../../features/kitchens/presentation/cook_apply_screen.dart';
import '../../features/kitchens/presentation/kitchen_cart_screen.dart';
import '../../features/kitchens/presentation/kitchen_checkout_screen.dart';
import '../../features/kitchens/presentation/kitchen_order_screen.dart';
import '../../features/kitchens/presentation/kitchen_screen.dart';
import '../../features/kitchens/presentation/kitchens_home_screen.dart';
import '../../features/handyman/presentation/handyman_profile_screen.dart';
import '../../features/handyman/presentation/handyman_provider_screen.dart';
import '../../features/handyman/presentation/handyman_request_screen.dart';
import '../../features/rides/presentation/ride_booking_screen.dart';
import '../../features/order_chat/presentation/order_chat_screen.dart';
import '../../features/rides/presentation/ride_chat_screen.dart';
import '../../features/rides/presentation/ride_rating_screen.dart';
import '../../features/rides/presentation/ride_tracking_screen.dart';
import '../logic/tier_detector.dart';
import '../../features/school/presentation/absence_report_screen.dart';
import '../../features/school/presentation/add_student_screen.dart';
import '../../features/school/presentation/captain_school_trip_screen.dart';
import '../../features/school/presentation/invoices_screen.dart';
import '../../features/school/presentation/parent_chat_screen.dart';
import '../../features/school/presentation/parent_dashboard_screen.dart';
import '../../features/school/presentation/student_tracking_screen.dart';
import '../../features/shipping/presentation/ship_tracking_screen.dart';
import '../../features/shipping/presentation/delivery_agent_screen.dart';
import '../../features/shipping/presentation/delivery_agent_work_screen.dart';
import '../../features/shipping/presentation/shipping_parcels_screen.dart';
import '../../features/wallet/presentation/withdraw_screen.dart';
import 'routes.dart';

/// Pulls the id out of whichever typed extra the caller sent, falling back to
/// the path parameter so a plain deep link (no `extra`) still works.
String routeReferenceId(GoRouterState state, {String parameter = 'id'}) {
  final Object? extra = state.extra;
  if (extra is RideRouteArgs) return extra.id;
  if (extra is ShipRouteArgs) return extra.id;
  if (extra is GroceryRouteArgs) return extra.id;
  if (extra is RideRatingArgs) return extra.id;
  if (extra is StudentRouteArgs) return extra.id;
  if (extra is HandymanRouteArgs) return extra.id;
  if (extra is CaptainTripRouteArgs) return extra.id;
  return state.pathParameters[parameter] ?? '';
}

/// Every route introduced in Phase A — Step 2.
///
/// They are ordinary top-level `GoRoute`s (never nested inside the old shells)
/// so the six-tab navigation stays intact.
///
/// ⚠️ **No feature flag decides which screen a route opens.** The rollout
/// switches (`ride_booking_enabled` …) are still in [FeatureFlags] for the
/// admin dashboard and the docs, but a stale `false` row in `app_settings`
/// previously replaced released screens with [PlaceholderScreen] — which is why
/// riders kept seeing «قيد التطوير» on the ride and shipping flows. The only
/// placeholders left are the two screens that genuinely do not exist yet
/// (`/coupons`, `/parent/student/:id`).
///
/// ⚠️ Duplicate locations — do **not** compare paths literally.
///
/// The same screen is reachable from more than one path once the flag is on:
///
/// | screen   | legacy path  | new shell path          |
/// |----------|--------------|-------------------------|
/// | wallet   | `/wallet`    | `/rider/wallet`         |
/// | account  | `/account`   | `/rider/profile`        |
/// | home     | `/home`      | `/rider/home`           |
/// | captain  | `/captain/*` | `/cpt/*`                |
///
/// So any code that decides "which tab/section am I in?" must normalise through
/// [AppRoutes] (or the shell branch index) instead of matching strings such as
/// `location == '/wallet'`.
/// [FeatureFlags.shellRedirectFor] only rewrites the legacy paths when the flag
/// is on, so both sets stay live in the same build.
List<RouteBase> step2PlaceholderRoutes() => <RouteBase>[
      // ---- Ride ----
      // Part I: `/ride` keeps working for old links but opens the in-city
      // product; the two real entry points are `/ride/intra` and `/ride/inter`.
      GoRoute(
        path: AppRoutes.ride,
        builder: (_, GoRouterState state) => RideBookingScreen(
          referenceId: routeReferenceId(state),
          mode: RideMode.any,
        ),
      ),
      GoRoute(
        path: AppRoutes.rideIntra,
        builder: (_, GoRouterState state) => RideBookingScreen(
          referenceId: routeReferenceId(state),
          mode: RideMode.intra,
        ),
      ),
      GoRoute(
        path: AppRoutes.rideInter,
        builder: (_, GoRouterState state) => RideBookingScreen(
          referenceId: routeReferenceId(state),
          mode: RideMode.inter,
        ),
      ),
      GoRoute(
        path: AppRoutes.rideGuest,
        builder: (_, GoRouterState state) => const RideBookingScreen(
          mode: RideMode.any,
          forSomeoneElse: true,
        ),
      ),
      GoRoute(
        path: AppRoutes.rideTrackingPattern,
        builder: (_, GoRouterState state) => RideTrackingScreen(rideId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.rideChatPattern,
        builder: (_, GoRouterState state) => RideChatScreen(rideId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.rideRatingPattern,
        builder: (_, GoRouterState state) => RideRatingScreen(rideId: routeReferenceId(state)),
      ),

      // ---- Shipping ----
      GoRoute(
        path: AppRoutes.ship,
        builder: (_, GoRouterState state) => ShippingParcelsScreen(referenceId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.deliveryAgent,
        builder: (_, GoRouterState state) =>
            DeliveryAgentScreen(referenceId: routeReferenceId(state)),
      ),
      // The courier's board. `/delivery-agent` above stays the customer's page:
      // the role's landing was that page because it was the only screen the
      // route had, which is the defect this fixes.
      GoRoute(
        path: AppRoutes.deliveryAgentWork,
        builder: (_, __) => const DeliveryAgentWorkScreen(),
      ),
      GoRoute(
        path: AppRoutes.shipDelivery,
        builder: (_, GoRouterState state) =>
            DeliveryAgentScreen(referenceId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.delivery,
        builder: (_, GoRouterState state) =>
            DeliveryAgentScreen(referenceId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.shipTrackingPattern,
        builder: (_, GoRouterState state) => ShipTrackingScreen(shipmentId: routeReferenceId(state)),
      ),

      // ---- Grocery ----
      GoRoute(
        path: AppRoutes.grocery,
        builder: (_, GoRouterState state) => const GroceryHomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.groceryProductPattern,
        builder: (_, GoRouterState state) =>
            GroceryProductDetailScreen(productId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.groceryOrderPattern,
        builder: (_, GoRouterState state) =>
            GroceryOrderTrackingScreen(orderId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.cart,
        builder: (_, GoRouterState state) => const CartScreen(),
      ),
      GoRoute(
        path: AppRoutes.checkout,
        builder: (_, GoRouterState state) => const CheckoutScreen(),
      ),

      // ---- Home kitchens ----
      // `/kitchens/cart`, `/kitchens/checkout` and `/kitchens/apply` are
      // declared before the `:id` route so they can never be read as a kitchen.
      GoRoute(
        path: AppRoutes.kitchens,
        builder: (_, GoRouterState state) => const KitchensHomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.kitchensCart,
        builder: (_, GoRouterState state) => const KitchenCartScreen(),
      ),
      GoRoute(
        path: AppRoutes.kitchensCheckout,
        builder: (_, GoRouterState state) => const KitchenCheckoutScreen(),
      ),
      GoRoute(
        path: AppRoutes.kitchensApply,
        builder: (_, GoRouterState state) => const CookApplyScreen(),
      ),
      GoRoute(
        path: AppRoutes.kitchenPattern,
        builder: (_, GoRouterState state) =>
            KitchenScreen(kitchenId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.kitchenDishPattern,
        builder: (_, GoRouterState state) => KitchenScreen(
          kitchenId: state.pathParameters['id'] ?? '',
          openDishId: state.pathParameters['dishId'],
        ),
      ),
      GoRoute(
        path: AppRoutes.kitchenOrderPattern,
        builder: (_, GoRouterState state) =>
            KitchenOrderScreen(orderId: state.pathParameters['id'] ?? ''),
      ),

      // ---- The conversation on one order ----
      // Declared before any `:id` route that could swallow `/order-chat`.
      GoRoute(
        path: AppRoutes.orderChatPattern,
        builder: (_, GoRouterState state) => OrderChatScreen.fromRoute(
          kind: state.pathParameters['kind'],
          id: state.pathParameters['id'],
        ),
      ),

      // ---- School (the `/school` root already exists) ----
      GoRoute(
        path: AppRoutes.schoolAddStudent,
        builder: (_, GoRouterState state) => const AddStudentScreen(),
      ),
      GoRoute(
        path: AppRoutes.schoolTrackingPattern,
        builder: (_, GoRouterState state) => StudentTrackingScreen(studentId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.schoolInvoices,
        builder: (_, GoRouterState state) => const InvoicesScreen(),
      ),

      // ---- Parent ----
      GoRoute(
        path: AppRoutes.parentDashboard,
        builder: (_, GoRouterState state) => const ParentDashboardScreen(),
      ),
      // `/parent/student/:id` stays a placeholder: Step 9's eight screens open
      // the child's day and bills, not a separate profile editor.
      GoRoute(
        path: AppRoutes.parentStudentPattern,
        builder: (_, GoRouterState state) => PlaceholderScreen(
          title: 'بيانات الطالب',
          referenceId: routeReferenceId(state),
          icon: Icons.badge_rounded,
        ),
      ),
      GoRoute(
        path: AppRoutes.parentAbsencePattern,
        builder: (_, GoRouterState state) => AbsenceReportScreen(studentId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.parentChatPattern,
        builder: (_, GoRouterState state) => ParentChatScreen(lineId: routeReferenceId(state)),
      ),

      // Settings: `/settings/safety` and `/settings/emergency` open the real
      // screens (lib/features/safety/safety_routes.dart), not placeholders.

      // ---- Extras ----
      // The coupon wallet is the one customer-facing screen that has not been
      // built yet (no `coupons` table); everything else on this list is real.
      GoRoute(
        path: AppRoutes.coupons,
        builder: (_, GoRouterState state) => PlaceholderScreen(
          title: 'الكوبونات',
          referenceId: routeReferenceId(state),
          icon: Icons.local_offer_rounded,
        ),
      ),

      // ---- Captain ( `/captain/trip/:id` already exists ) ----
      GoRoute(
        path: AppRoutes.captainPinPattern,
        builder: (_, GoRouterState state) => PinEntryScreen(tripId: routeReferenceId(state)),
      ),
      // `/captain/dashboard` moved to app_router.dart in Part J: it is a drawer
      // destination now, not a flag-gated Step 10 extra, so it is declared once
      // there (a duplicate path makes go_router assert at construction).
      GoRoute(
        path: AppRoutes.captainSchoolTripPattern,
        builder: (_, GoRouterState state) => CaptainSchoolTripScreen(lineId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.captainVehicle,
        builder: (_, GoRouterState state) => const CaptainVehicleScreen(),
      ),
      GoRoute(
        path: AppRoutes.captainStats,
        builder: (_, GoRouterState state) => const CaptainStatsScreen(),
      ),
      GoRoute(
        path: AppRoutes.captainWithdraw,
        builder: (_, GoRouterState state) => const WithdrawScreen(captain: true),
      ),

      // ---- الصنايعي (`/handyman` itself is declared in app_router.dart) ----
      GoRoute(
        path: AppRoutes.handymanProfilePattern,
        builder: (_, GoRouterState state) =>
            HandymanProfileScreen(handymanId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.handymanRequestPattern,
        builder: (_, GoRouterState state) =>
            HandymanRequestScreen(handymanId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.handymanProvider,
        builder: (_, GoRouterState state) => const HandymanProviderScreen(),
      ),
    ];
