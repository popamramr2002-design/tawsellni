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
import '../../features/rides/presentation/ride_booking_screen.dart';
import '../../features/rides/presentation/ride_chat_screen.dart';
import '../../features/rides/presentation/ride_rating_screen.dart';
import '../../features/rides/presentation/ride_tracking_screen.dart';
import '../../features/rides/providers/ride_providers.dart';
import '../../features/safety/screens/ride_safety_entry_screen.dart';
import '../../features/school/presentation/absence_report_screen.dart';
import '../../features/school/presentation/add_student_screen.dart';
import '../../features/school/presentation/captain_school_trip_screen.dart';
import '../../features/school/presentation/invoices_screen.dart';
import '../../features/school/presentation/parent_chat_screen.dart';
import '../../features/school/presentation/parent_dashboard_screen.dart';
import '../../features/school/presentation/student_tracking_screen.dart';
import '../../features/shipping/presentation/ship_tracking_screen.dart';
import '../../features/shipping/presentation/shipping_booking_screen.dart';
import '../../features/wallet/presentation/withdraw_screen.dart';
import '../config/feature_flags.dart';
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
  if (extra is CaptainTripRouteArgs) return extra.id;
  return state.pathParameters[parameter] ?? '';
}

/// Every route introduced in Phase A — Step 2.
///
/// They are ordinary top-level `GoRoute`s (never nested inside the old shells)
/// so the six-tab navigation stays byte-for-byte intact. Each one opens
/// [PlaceholderScreen] until its real screen ships in Steps 5+.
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
/// `location == '/wallet'`. A literal comparison silently loses the selection,
/// the highlighted tab and the page title once `use_new_shells` is true, and it
/// breaks again the moment the flag flips back for staged rollouts.
/// [FeatureFlags.shellRedirectFor] only rewrites the legacy paths when the flag
/// is on, so both sets stay live in the same build.
List<RouteBase> step2PlaceholderRoutes() => <RouteBase>[
      // ---- Ride ----
      // `/ride` adds nothing by default: with `safety_panel_enabled` off the
      // builder still returns the same [PlaceholderScreen]. The panel is only a
      // header there until the real booking screen lands in Steps 6–7.
      // Step 6 screens. Each route keeps its pre-Step-6 target as the fallback
      // until its flag is turned on (`ride_booking_enabled` …), so enabling one
      // screen never changes another.
      // Part I: `/ride` keeps working for old links but opens the in-city
      // product; the two real entry points are `/ride/intra` and `/ride/inter`.
      GoRoute(path: AppRoutes.ride, redirect: (_, __) => AppRoutes.rideIntra),
      GoRoute(
        path: AppRoutes.rideIntra,
        builder: (_, GoRouterState state) => FeatureFlags.rideBookingEnabled
            ? RideBookingScreen(referenceId: routeReferenceId(state), mode: RideMode.intra)
            : RideSafetyEntryScreen(referenceId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.rideInter,
        builder: (_, GoRouterState state) => FeatureFlags.rideBookingEnabled
            ? RideBookingScreen(referenceId: routeReferenceId(state), mode: RideMode.inter)
            : RideSafetyEntryScreen(referenceId: routeReferenceId(state)),
      ),
      GoRoute(
        path: AppRoutes.rideTrackingPattern,
        builder: (_, GoRouterState state) => FeatureFlags.rideTrackingEnabled
            ? RideTrackingScreen(rideId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'تتبع المشوار',
                referenceId: routeReferenceId(state),
                icon: Icons.near_me_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.rideChatPattern,
        builder: (_, GoRouterState state) => FeatureFlags.rideChatEnabled
            ? RideChatScreen(rideId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'محادثة المشوار',
                referenceId: routeReferenceId(state),
                icon: Icons.chat_bubble_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.rideRatingPattern,
        builder: (_, GoRouterState state) => FeatureFlags.rideRatingEnabled
            ? RideRatingScreen(rideId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'تقييم المشوار',
                referenceId: routeReferenceId(state),
                icon: Icons.star_rounded,
              ),
      ),

      // ---- Shipping ----
      // Step 7 screens. Same pattern as the ride routes above: each flag keeps
      // the Step 2 placeholder as its fallback, so one screen can be enabled
      // without the other.
      GoRoute(
        path: AppRoutes.ship,
        builder: (_, GoRouterState state) => FeatureFlags.shipBookingEnabled
            ? ShippingBookingScreen(referenceId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'اطلب شحنة',
                referenceId: routeReferenceId(state),
                icon: Icons.local_shipping_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.shipTrackingPattern,
        builder: (_, GoRouterState state) => FeatureFlags.shipTrackingEnabled
            ? ShipTrackingScreen(shipmentId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'تتبع الشحنة',
                referenceId: routeReferenceId(state),
                icon: Icons.pin_drop_rounded,
              ),
      ),

      // ---- Grocery ----
      // Step 8. One flag for all four routes (`grocery_enabled`): the flow only
      // makes sense as a whole, so it ships dark as a unit and each route keeps
      // its Step 2 placeholder while the flag is off.
      GoRoute(
        path: AppRoutes.grocery,
        builder: (_, GoRouterState state) => FeatureFlags.groceryEnabled
            ? const GroceryHomeScreen()
            : PlaceholderScreen(
                title: 'طازة',
                referenceId: routeReferenceId(state),
                icon: Icons.shopping_basket_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.groceryProductPattern,
        builder: (_, GoRouterState state) => FeatureFlags.groceryEnabled
            ? GroceryProductDetailScreen(productId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'تفاصيل المنتج',
                referenceId: routeReferenceId(state),
                icon: Icons.local_grocery_store_rounded,
              ),
      ),
      // Phase 12 (D4): the order tracking screen has its own switch so the
      // checkout can ship while the timeline is still dark.
      GoRoute(
        path: AppRoutes.groceryOrderPattern,
        builder: (_, GoRouterState state) =>
            FeatureFlags.groceryEnabled && FeatureFlags.groceryTrackingEnabled
                ? GroceryOrderTrackingScreen(orderId: routeReferenceId(state))
                : PlaceholderScreen(
                    title: 'تتبع الطلب',
                    referenceId: routeReferenceId(state),
                    icon: Icons.timeline_rounded,
                  ),
      ),
      GoRoute(
        path: AppRoutes.cart,
        builder: (_, GoRouterState state) => FeatureFlags.groceryEnabled
            ? const CartScreen()
            : PlaceholderScreen(
                title: 'سلة المشتريات',
                referenceId: routeReferenceId(state),
                icon: Icons.shopping_cart_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.checkout,
        builder: (_, GoRouterState state) => FeatureFlags.groceryEnabled
            ? const CheckoutScreen()
            : PlaceholderScreen(
                title: 'إتمام الطلب',
                referenceId: routeReferenceId(state),
                icon: Icons.payments_rounded,
              ),
      ),

      // ---- School (the `/school` root already exists) ----
      // Step 9 screens. The parent flow sits behind `school_parent_enabled`,
      // the live view behind `school_tracking_enabled`, so the parent flow can
      // be enabled without promising a GPS feed that does not exist yet.
      GoRoute(
        path: AppRoutes.schoolAddStudent,
        builder: (_, GoRouterState state) => FeatureFlags.schoolParentEnabled
            ? const AddStudentScreen()
            : PlaceholderScreen(
                title: 'إضافة طالب',
                referenceId: routeReferenceId(state),
                icon: Icons.person_add_alt_1_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.schoolTrackingPattern,
        builder: (_, GoRouterState state) => FeatureFlags.schoolTrackingEnabled
            ? StudentTrackingScreen(studentId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'تتبع رحلة المدرسة',
                referenceId: routeReferenceId(state),
                icon: Icons.school_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.schoolInvoices,
        builder: (_, GoRouterState state) => FeatureFlags.schoolParentEnabled
            ? const InvoicesScreen()
            : PlaceholderScreen(
                title: 'فواتير المدرسة',
                referenceId: routeReferenceId(state),
                icon: Icons.receipt_long_rounded,
              ),
      ),

      // ---- Parent ----
      GoRoute(
        path: AppRoutes.parentDashboard,
        builder: (_, GoRouterState state) => FeatureFlags.schoolParentEnabled
            ? const ParentDashboardScreen()
            : PlaceholderScreen(
                title: 'لوحة ولي الأمر',
                referenceId: routeReferenceId(state),
                icon: Icons.family_restroom_rounded,
              ),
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
        builder: (_, GoRouterState state) => FeatureFlags.schoolParentEnabled
            ? AbsenceReportScreen(studentId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'إبلاغ عن غياب',
                referenceId: routeReferenceId(state),
                icon: Icons.event_busy_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.parentChatPattern,
        builder: (_, GoRouterState state) => FeatureFlags.schoolParentEnabled
            ? ParentChatScreen(lineId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'محادثة الخط',
                referenceId: routeReferenceId(state),
                icon: Icons.chat_bubble_outline_rounded,
              ),
      ),

      // Settings: `/settings/safety` and `/settings/emergency` now open the real
      // screens (lib/features/safety/safety_routes.dart), not placeholders.

      // ---- Extras ----
      GoRoute(
        path: AppRoutes.coupons,
        builder: (_, GoRouterState state) => PlaceholderScreen(
          title: 'الكوبونات',
          referenceId: routeReferenceId(state),
          icon: Icons.local_offer_rounded,
        ),
      ),

      // ---- Captain ( `/captain/trip/:id` already exists ) ----
      // Step 10 screens. Each keeps its Step 2 placeholder while its flag is
      // off, so the six switches can be turned on one at a time.
      GoRoute(
        path: AppRoutes.captainPinPattern,
        builder: (_, GoRouterState state) => FeatureFlags.captainPinEnabled
            ? PinEntryScreen(tripId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'رمز الرحلة',
                referenceId: routeReferenceId(state),
                icon: Icons.password_rounded,
              ),
      ),
      // `/captain/dashboard` moved to app_router.dart in Part J: it is a drawer
      // destination now, not a flag-gated Step 10 extra, so it is declared once
      // there (a duplicate path makes go_router assert at construction).
      GoRoute(
        path: AppRoutes.captainSchoolTripPattern,
        builder: (_, GoRouterState state) => FeatureFlags.schoolCaptainEnabled
            ? CaptainSchoolTripScreen(lineId: routeReferenceId(state))
            : PlaceholderScreen(
                title: 'رحلة مدرسية',
                referenceId: routeReferenceId(state),
                icon: Icons.directions_bus_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.captainVehicle,
        builder: (_, GoRouterState state) => FeatureFlags.captainVehicleEnabled
            ? const CaptainVehicleScreen()
            : PlaceholderScreen(
                title: 'بيانات المركبة',
                referenceId: routeReferenceId(state),
                icon: Icons.directions_car_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.captainStats,
        builder: (_, GoRouterState state) => FeatureFlags.captainStatsEnabled
            ? const CaptainStatsScreen()
            : PlaceholderScreen(
                title: 'إحصائياتي',
                referenceId: routeReferenceId(state),
                icon: Icons.insights_rounded,
              ),
      ),
      GoRoute(
        path: AppRoutes.captainWithdraw,
        builder: (_, GoRouterState state) => FeatureFlags.captainWithdrawEnabled
            ? const WithdrawScreen(captain: true)
            : PlaceholderScreen(
                title: 'طلب سحب',
                referenceId: routeReferenceId(state),
                icon: Icons.account_balance_wallet_rounded,
              ),
      ),
    ];
