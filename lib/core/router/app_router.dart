import 'package:material_ui/material_ui.dart';
import '../../features/rider_orders/data/platform_services.dart';
import '../../features/home/presentation/service_unavailable_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/design/presentation/design_system_screen.dart';
import '../../features/auth/domain/entities/app_user.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/otp_screen.dart';
import '../../features/auth/presentation/providers/auth_controller.dart';
import '../../features/auth/presentation/gender_verification_screen.dart';
import '../../features/auth/presentation/rider_registration_screen.dart';
import '../../features/auth/presentation/role_selection_screen.dart';
import '../../features/auth/presentation/role_activation_screen.dart';
import '../../features/auth/presentation/role_details_screen.dart';
import '../../features/_placeholders/platform_service_screen.dart';
import '../../features/captain/presentation/active_trip_screen.dart';
import '../../features/captain/presentation/captain_mode_screen.dart';
import '../../features/captain/presentation/captain_dashboard_screen.dart';
import '../../features/captain/presentation/captain_profile_screen.dart';
import '../../features/captain/presentation/screens/captain_earnings_screen.dart';
import '../../features/captain/presentation/screens/captain_notifications_screen.dart';
import '../../features/captain/presentation/screens/captain_ride_requests_screen.dart';
import '../../features/captain/presentation/screens/captain_school_trips_screen.dart';
import '../../features/captain/presentation/screens/captain_ship_requests_screen.dart';
import '../../features/captain/presentation/screens/captain_trip_details_screen.dart';
import '../../features/captain/presentation/screens/captain_trips_history_screen.dart';
import '../../features/captain/presentation/screens/kitchen_delivery_screen.dart';
import '../../features/captain/presentation/levels_screen.dart';
import '../../features/captain/presentation/route_preview_screen.dart';
import '../../features/captain/presentation/scheduled_requests_screen.dart';
import '../../features/handyman/presentation/handyman_home_screen.dart';
import '../../features/docs/presentation/onboarding_flow_screen.dart';
import '../../features/docs/presentation/captain_registration_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/home/presentation/service_details_screen.dart';
import '../../features/kitchens/presentation/cook_menu_screen.dart';
import '../../features/kitchens/presentation/cook_hours_screen.dart';
import '../../features/kitchens/presentation/cook_settings_screen.dart';
import '../../features/kitchens/providers/kitchen_providers.dart';
import '../../features/kitchens/presentation/cook_orders_screen.dart';
import '../../features/kitchens/presentation/kitchens_home_screen.dart';
import '../../features/guide/presentation/guide_screen.dart';
import '../../features/news/presentation/news_screen.dart';
import '../../features/profile/presentation/account_screen.dart';
import '../../features/profile/presentation/edit_profile_screen.dart';
import '../../features/profile/presentation/more_screen.dart';
import '../../features/profile/presentation/payment_methods_screen.dart';
import '../../features/profile/presentation/settings_screen.dart';
import '../../features/profile/presentation/my_numbers_screen.dart';
import '../../features/profile/presentation/saved_addresses_screen.dart';
import '../../features/rider_orders/presentation/deliveries_screen.dart';
import '../../features/rider_orders/presentation/order_confirm_screen.dart';
import '../../features/rider_orders/presentation/offers_screen.dart';
import '../../features/rider_orders/presentation/rating_screen.dart';
import '../../features/safety/safety_routes.dart';
import '../../features/setup/presentation/connect_project_screen.dart';
import '../../features/setup/presentation/diagnostics_screen.dart';
import '../../features/school/presentation/captain_school_screen.dart';
import '../../features/school/presentation/school_booking_screen.dart';
import '../../features/school/presentation/school_home_screen.dart';
import '../../features/school/presentation/school_transport_screen.dart';
import '../../features/support/presentation/notifications_screen.dart';
import '../../features/support/presentation/support_chat_screen.dart';
import '../../features/support/presentation/support_screen.dart';
import '../../features/tracking/presentation/tracking_screen.dart';
import '../../features/wallet/presentation/top_up_screen.dart';
import '../../features/wallet/presentation/wallet_report_screen.dart';
import '../../features/wallet/presentation/wallet_screen.dart';
import '../../features/wallet/presentation/withdraw_screen.dart';
import '../config/feature_flags.dart';
import 'not_found_screen.dart';
import 'role_routing.dart';
import '../l10n/locale_controller.dart';
import 'routes.dart';
import 'shells.dart';
import 'splash_screen.dart';
import 'step2_routes.dart';

// Route constants live in `routes.dart` (typed routes). Re-exported so every
// existing `import '.../app_router.dart'` keeps seeing `AppRoutes`.
export 'routes.dart';

/// The messenger the router can reach without a widget context of its own.
///
/// A redirect that refuses a route used to move the person to another screen
/// with no explanation, which reads as a broken button. The redirect does have
/// a context, but not one under a ScaffoldMessenger, so the message goes
/// through this key, which `main.dart` hands to `MaterialApp.router`.
final GlobalKey<ScaffoldMessengerState> rootMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

void _refuse(BuildContext context, String key) {
  final ScaffoldMessengerState? messenger = rootMessengerKey.currentState;
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.l10n.t(key))));
}

final Provider<GoRouter> routerProvider = Provider<GoRouter>((ref) {
  final ValueNotifier<int> refresh = ValueNotifier<int>(0);
  ref.listen<AsyncValue<AppUser?>>(
    authControllerProvider,
    (AsyncValue<AppUser?>? previous, AsyncValue<AppUser?> next) => refresh.value++,
  );
  ref.listen<bool>(
    guestModeProvider,
    (bool? previous, bool next) => refresh.value++,
  );
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refresh,
    debugLogDiagnostics: false,
    // Without this, GoRouter draws its own debug page — the exception class and
    // the raw location in English, sized for a desktop — for any link this
    // build does not know. See [NotFoundScreen].
    errorBuilder: (BuildContext context, GoRouterState state) =>
        NotFoundScreen(location: state.uri.toString()),
    redirect: (BuildContext context, GoRouterState state) {
      final AsyncValue<AppUser?> auth = ref.read(authControllerProvider);
      final String location = state.matchedLocation;
      final bool onSplash = location == AppRoutes.splash;

      if (auth.isLoading && !auth.hasValue) return onSplash ? null : AppRoutes.splash;

      final AppUser? user = auth.valueOrNull;
      final bool isGuest = ref.read(guestModeProvider);
      // `roleActivation` is deliberately NOT public: after choosing roles the
      // user must stay on the activation gate instead of being sent to the
      // landing screen, and a signed-out visitor goes to login.
      final bool isPublic = location == AppRoutes.login ||
          location == AppRoutes.otp ||
          location == AppRoutes.role ||
          location == AppRoutes.connect ||
          location == AppRoutes.diagnostics ||
          // The cook's form is the one screen a stranger may open: it is sent
          // on WhatsApp to a woman who is not a rider and has no account.
          location == AppRoutes.kitchensApply ||
          // The storefront is browsable before an account exists. A food
          // marketplace that shows a login wall before it shows food loses
          // people at the door, and `kitchen_cards` already answers anon with
          // the full row. The wall stays where an account actually buys
          // something: the cart and the checkout below it are not public.
          location == AppRoutes.kitchens;

      // The design gallery is admin-only.
      //
      // Unlinked is not unreachable: the URL is guessable, and a page that
      // renders every component in the system with no context is not something
      // a customer should be able to find. Anyone else is sent to the home
      // screen rather than to a 404 - a 404 on a URL someone typed is a bug
      // report, a redirect is a product that does not have that page.
      if (location == AppRoutes.designSystem && user?.isAdmin != true) {
        return AppRoutes.home;
      }

      // Session restored and signed out: leave the splash for the login screen,
      // unless the rider chose "continue as guest".
      if (user == null) {
        // The role step needs a session to save the choice; a signed-out user
        // who lands on it goes back to login (where they create an account).
        if (location == AppRoutes.role) return AppRoutes.login;
        if (isGuest) {
          if (location.startsWith('/captain') || location.startsWith('/admin')) {
            return AppRoutes.login;
          }
          // A guest who opens the app cold lands on the splash, and this branch
          // used to answer "nothing to do" for it. The splash is not a public
          // location and it is not the login wall, so no other rule moved the
          // guest off it: the app sat on the brand screen with a spinner and
          // never opened. Every other route a guest may see is left alone.
          if (onSplash) return FeatureFlags.landingLocation(captain: false);
          return null;
        }
        return isPublic ? null : AppRoutes.login;
      }

      if (user.needsRoleSelection) {
        return location == AppRoutes.role ? null : AppRoutes.role;
      }

      // A cook lives on her own screens. Anywhere else sends her back, and
      // nobody else may open them — the same shape as the admin guard below,
      // but in both directions, because the rider home is not her home.
      // Read the owner answer only where it matters, and only when the entry
      // has already fetched it: the guard cannot await an RPC, and an unknown
      // answer must leave the guard exactly as strict as it was.
      final bool onCookRoute = location == AppRoutes.cook ||
          location.startsWith('${AppRoutes.cook}/');
      // The entry routes are the splash and whichever home the flags currently
      // land on. A cook is sent to her panel from those, once; anywhere else she
      // is a customer with a panel, not a visitor who may not stand there.
      final bool isEntry = onSplash ||
          location == AppRoutes.home ||
          location == FeatureFlags.landingLocation(captain: false) ||
          location == FeatureFlags.landingLocation(captain: true);
      final String? cookRedirect = cookRouteRedirect(
        isCook: user.isCook,
        location: location,
        isEntry: isEntry,
        ownerAnswer: onCookRoute
            ? ref.read(kitchenOwnerSnapshotProvider)
            : KitchenOwnerAnswer.unknown,
      );
      if (cookRedirect != null) {
        // Two different things come back from the same function. Landing her on
        // her panel is not a refusal - showing «الصفحة دي مش متاحة لحسابك» for it
        // told a working account it had been turned away, every time she tapped
        // a service in the drawer. Only a route she may not open at all is
        // refused out loud, and that is the owner check below.
        final bool refused = onCookRoute &&
            !user.isCook &&
            ref.read(kitchenOwnerSnapshotProvider) == KitchenOwnerAnswer.notOwner;
        if (refused) _refuse(context, 'routeNotAllowed');
        return cookRedirect;
      }

      // Admin area is admin-only.
      if (location.startsWith('/admin') && !user.isAdmin) {
        _refuse(context, 'routeNotAllowed');
        return AppRoutes.home;
      }

      // Handyman is rider-only while it is under development. A captain who
      // follows an old link (or a bookmark) lands on their dashboard instead -
      // and that is a redirect, not a refusal, so it says nothing. Telling a
      // signed-in captain she may not open a page she was never shown is the
      // same lie the cook guard used to tell.
      if (location == AppRoutes.handyman && user.isCaptain) {
        return AppRoutes.captainDashboard;
      }

      // `/kitchens/apply` is public in the sense that a stranger may open it,
      // but a signed-in rider tapping «افتحي مطبخك» must stay on it. Sending
      // every public location to the landing screen bounced her back to the
      // home screen with no message, which reads as a dead button.
      if ((isPublic &&
              location != AppRoutes.kitchensApply &&
              // A signed-in customer who opens the storefront stays on it: the
              // same dead-button shape the apply screen had.
              location != AppRoutes.kitchens) ||
          onSplash) {
        // The `use_new_shells` flag decides whether landing opens the original
        // home or the matching four-tab shell branch.
        return FeatureFlags.landingLocation(captain: user.isCaptain);
      }

      // A service the admin switched off is unreachable, not merely untinted.
      // The home rail already hides its tile; this is the door behind the tile,
      // because a bookmark or a forwarded link opens the real form and the form
      // creates a real order for a service nobody is offering.
      //
      // Only once the catalogue has actually been read: before that the list is
      // the local default, and refusing on it would hide a service the admin has
      // switched on. A failed read keeps the last list and the gate with it —
      // showing a service that turned out to be off is the safer failure.
      final String? serviceCode = _serviceCodeFor(location);
      if (serviceCode != null &&
          PlatformServicesCatalog.isRemoteLoaded &&
          !PlatformServicesCatalog.active.any((PlatformService service) => service.code == serviceCode)) {
        return AppRoutes.serviceUnavailable;
      }

      // With `use_new_shells` on, an old shell URL is forwarded to its four-tab
      // branch; with the flag off this returns null and nothing moves.
      return FeatureFlags.shellRedirectFor(location, captain: user.isCaptain);
    },
    routes: <RouteBase>[
      GoRoute(path: '/', redirect: (_, __) => AppRoutes.home),
      GoRoute(path: AppRoutes.splash, builder: (_, __) => const SplashScreen()),
      GoRoute(
        path: AppRoutes.serviceUnavailable,
        builder: (_, __) => const ServiceUnavailableScreen(),
      ),
      GoRoute(path: AppRoutes.login, builder: (_, __) => const LoginScreen()),
      GoRoute(path: AppRoutes.otp, builder: (_, __) => const OtpScreen()),
      GoRoute(
        path: AppRoutes.connect,
        builder: (_, __) => const ConnectProjectScreen(),
      ),
      GoRoute(
        path: AppRoutes.diagnostics,
        builder: (_, __) => const DiagnosticsScreen(),
      ),
      GoRoute(path: AppRoutes.role, builder: (_, __) => const RoleSelectionScreen()),
      // `?role=captain` opens the documents screen on that role, which is how
      // the role sheet's «أضف دور» hands over: the screen arrives already
      // asking about the role that was chosen instead of the active one.
      // The step between picking a role and uploading its papers: what the
      // person types. One job per screen.
      GoRoute(
        path: AppRoutes.roleDetails,
        builder: (_, GoRouterState state) => const RoleDetailsScreen(),
      ),
      GoRoute(
        path: AppRoutes.roleActivation,
        builder: (_, GoRouterState state) => RoleActivationScreen(
          initialRole: _roleFromQuery(state.uri.queryParameters['role']),
          initialNext: state.uri.queryParameters['next'],
        ),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, __) => const OnboardingFlowScreen(),
      ),
      GoRoute(
        path: AppRoutes.verifyIdentity,
        builder: (_, GoRouterState state) => GenderVerificationScreen(
          fromSignup: state.uri.queryParameters['signup'] == '1',
        ),
      ),
      GoRoute(
        path: AppRoutes.riderRegistration,
        builder: (_, GoRouterState state) => RiderRegistrationScreen(
          fromSignup: state.uri.queryParameters['signup'] == '1',
        ),
      ),
      GoRoute(
        path: AppRoutes.captainRegistration,
        builder: (_, __) => const CaptainRegistrationScreen(),
      ),
      GoRoute(
        path: AppRoutes.platformServicePattern,
        builder: (_, GoRouterState state) {
          final String code = state.pathParameters['code'] ?? '';
          // A service code the app has a real flow for opens that flow; the
          // placeholder stays for codes the operator adds from the panel.
          if (code == 'kitchens') return const KitchensHomeScreen();
          return PlatformServiceScreen(code: code);
        },
        routes: <RouteBase>[
          // The page a service tile opens: what it is, how its price is worked
          // out, what it needs, and the button that starts it.
          GoRoute(
            path: 'details',
            builder: (_, GoRouterState state) =>
                ServiceDetailsScreen(code: state.pathParameters['code'] ?? ''),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.cook,
        builder: (_, __) => const CookOrdersScreen(),
        routes: <RouteBase>[
          GoRoute(
            path: 'menu',
            builder: (_, __) => const CookMenuScreen(),
          ),
          // Her settings screen. Patch 09 added the row in her panel's bar and
          // the route constant; without this entry the row is a dead tap, so
          // the route lives here and a test taps the row to prove it lands.
          GoRoute(
            path: 'settings',
            builder: (_, __) => const CookSettingsScreen(),
          ),
          GoRoute(
            path: 'hours',
            builder: (_, __) => const CookHoursScreen(),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.confirmOrder,
        builder: (_, __) => const OrderConfirmScreen(),
      ),
      GoRoute(
        path: '/order/:id/offers',
        builder: (_, GoRouterState state) => OffersScreen(requestId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/order/:id/track',
        builder: (_, GoRouterState state) => TrackingScreen(requestId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/rate/:tripId',
        builder: (_, GoRouterState state) => RatingScreen(tripId: state.pathParameters['tripId'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.wallet,
        builder: (_, __) => const WalletScreen(),
      ),
      GoRoute(
        path: AppRoutes.walletTopUp,
        builder: (_, GoRouterState state) =>
            TopUpScreen(captain: state.uri.queryParameters['captain'] == '1'),
      ),
      GoRoute(
        path: AppRoutes.walletWithdraw,
        builder: (_, GoRouterState state) =>
            WithdrawScreen(captain: state.uri.queryParameters['captain'] == '1'),
      ),
      GoRoute(
        path: AppRoutes.walletReport,
        builder: (_, GoRouterState state) =>
            WalletReportScreen(captain: state.uri.queryParameters['captain'] == '1'),
      ),
      // «طازة ماركت» is retired: the owner kept «البقالة» and the drawer row
      // points there. The route is gone; the screen and `market_products` follow
      // in their own commits, so nothing is dropped in the commit that stops
      // using it.
      // No entry point anywhere in the app: this is for judging the system, not
      // for customers.
      GoRoute(
        path: AppRoutes.designSystem,
        builder: (_, __) => const DesignSystemScreen(),
      ),
      GoRoute(path: AppRoutes.handyman, builder: (_, __) => const HandymanHomeScreen()),
      GoRoute(
        path: AppRoutes.orders,
        builder: (_, GoRouterState state) => DeliveriesScreen(
          openShipments: state.uri.queryParameters['tab'] == 'shipments',
        ),
      ),
      GoRoute(path: AppRoutes.settings, builder: (_, __) => const SettingsScreen()),
      GoRoute(
        path: AppRoutes.school,
        builder: (_, __) => FeatureFlags.schoolParentEnabled
            ? const SchoolHomeScreen()
            : const SchoolTransportScreen(),
      ),
      GoRoute(
        path: AppRoutes.schoolBooking,
        builder: (_, GoRouterState state) =>
            SchoolBookingScreen(schoolId: state.uri.queryParameters['school']),
      ),
      GoRoute(path: AppRoutes.captainSchool, builder: (_, __) => const CaptainSchoolScreen()),
      GoRoute(path: AppRoutes.account, builder: (_, __) => const AccountScreen()),
      GoRoute(path: AppRoutes.support, builder: (_, __) => const SupportScreen()),
      GoRoute(path: AppRoutes.supportChat, builder: (_, __) => const SupportChatScreen()),
      GoRoute(path: AppRoutes.notifications, builder: (_, __) => const NotificationsScreen()),
      GoRoute(path: AppRoutes.addresses, builder: (_, __) => const SavedAddressesScreen()),
      GoRoute(path: AppRoutes.myNumbers, builder: (_, __) => const MyNumbersScreen()),
      GoRoute(path: AppRoutes.paymentMethods, builder: (_, __) => const PaymentMethodsScreen()),
      GoRoute(path: AppRoutes.editProfile, builder: (_, __) => const EditProfileScreen()),
      GoRoute(
        path: '/order/create',
        builder: (_, __) => const SplashRedirectToHome(),
      ),
      GoRoute(
        path: '/captain/request/:id',
        builder: (_, GoRouterState state) =>
            RoutePreviewScreen(requestId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/captain/trip/:tripId',
        builder: (_, GoRouterState state) =>
            ActiveTripScreen(tripId: state.pathParameters['tripId'] ?? ''),
      ),
      // The captain's half of a kitchen order. Its own route, not a branch of
      // the trip screen: what he needs is two doors and the money, and the trip
      // screen is built around a map, a PIN and a lifecycle he does not drive
      // here.
      GoRoute(
        path: AppRoutes.captainKitchenDeliveryPattern,
        builder: (_, GoRouterState state) => KitchenDeliveryScreen(
          requestId: state.pathParameters['requestId'] ?? '',
        ),
      ),

      // ---- Step 2: four-tab shells (behind `use_new_shells`) ----
      ...step2ShellRoutes(),

      // ---- Step 4: the real safety screens (replacing their placeholders) ----
      ...safetyRoutes(),

      // ---- Step 2: every other new route opens a placeholder for now ----
      ...step2PlaceholderRoutes(),

      // ---- Part J (J1): the rider routes, with no bottom bar ----
      // The six-tab shell is gone. Every path below is the one it used to own,
      // so bookmarks and deep links keep resolving; the difference is that each
      // screen now brings its own `ServiceScaffold` and drawer, and Back walks
      // the history instead of switching tabs.
      GoRoute(path: AppRoutes.home, builder: (_, __) => const HomeScreen()),
      GoRoute(path: AppRoutes.deliveries, builder: (_, __) => const DeliveriesScreen()),
      GoRoute(path: AppRoutes.guide, builder: (_, __) => const GuideScreen()),
      GoRoute(path: AppRoutes.news, builder: (_, __) => const NewsScreen()),
      GoRoute(path: AppRoutes.captainMode, builder: (_, __) => const CaptainModeScreen()),
      GoRoute(path: AppRoutes.more, builder: (_, __) => const MoreScreen()),

      // ---- Part J (J2): one route per captain drawer row ----
      // `/captain` keeps working for `landingLocation` and old links, then lands
      // on the dashboard. `/captain/ride` and `/captain/ship` are the legacy
      // names of the two request screens.
      GoRoute(path: AppRoutes.captainHome, redirect: (_, __) => AppRoutes.captainDashboard),
      GoRoute(path: AppRoutes.captainDashboard, builder: (_, __) => const CaptainDashboardScreen()),
      GoRoute(
        path: AppRoutes.captainRideRequests,
        builder: (_, __) => const CaptainRideRequestsScreen(),
      ),
      GoRoute(
        path: AppRoutes.captainShipRequests,
        builder: (_, __) => const CaptainShipRequestsScreen(),
      ),
      GoRoute(
        path: AppRoutes.captainSchoolTrips,
        builder: (_, __) => const CaptainSchoolTripsScreen(),
      ),
      GoRoute(path: AppRoutes.captainEarnings, builder: (_, __) => const CaptainEarningsScreen()),
      GoRoute(
        path: AppRoutes.captainTripsHistory,
        builder: (_, __) => const CaptainTripsHistoryScreen(),
      ),
      // The record of one finished trip. Registered beside the live trip route
      // and told apart by the `s`: `/captain/trip/<id>` is the screen he drives,
      // `/captain/trips/<id>` is what it was.
      GoRoute(
        path: '/captain/trips/:tripId',
        builder: (_, GoRouterState state) =>
            CaptainTripDetailsScreen(tripId: state.pathParameters['tripId'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.captainNotifications,
        builder: (_, __) => const CaptainNotificationsScreen(),
      ),
      GoRoute(path: AppRoutes.captainSettings, builder: (_, __) => const SettingsScreen()),
      GoRoute(path: AppRoutes.captainRideLegacy, redirect: (_, __) => AppRoutes.captainRideRequests),
      GoRoute(path: AppRoutes.captainShipLegacy, redirect: (_, __) => AppRoutes.captainShipRequests),
      GoRoute(
        path: AppRoutes.captainScheduled,
        builder: (_, __) => const ScheduledRequestsScreen(),
      ),
      GoRoute(path: AppRoutes.captainGuide, builder: (_, __) => const GuideScreen(captain: true)),
      GoRoute(path: AppRoutes.captainNews, builder: (_, __) => const NewsScreen()),
      GoRoute(path: AppRoutes.captainProfile, builder: (_, __) => const CaptainProfileScreen()),
      GoRoute(path: AppRoutes.captainMore, builder: (_, __) => const MoreScreen(captain: true)),
      GoRoute(
        path: AppRoutes.captainWallet,
        builder: (_, __) => const WalletScreen(captainView: true),
      ),
      GoRoute(path: AppRoutes.captainLevels, builder: (_, __) => const LevelsScreen()),
    ],
  );
});

/// `/order/create` is a legacy deep link kept for older builds; it just reopens home.
class SplashRedirectToHome extends StatelessWidget {
  const SplashRedirectToHome({super.key});

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) context.go(AppRoutes.home);
    });
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

/// A `UserRole` from its `apiValue`, or null when the query is absent or names
/// a role this build does not have. A bad link falls back to the active role
/// rather than failing the screen.
UserRole? _roleFromQuery(String? value) {
  if (value == null || value.isEmpty) return null;
  for (final UserRole role in UserRole.values) {
    if (role.apiValue == value) return role;
  }
  return null;
}

/// Which admin-owned service a route belongs to, or null for a route that is
/// not a service. One list, so a new service is gated by adding its line here
/// rather than by remembering to guard its screen.
String? _serviceCodeFor(String location) {
  bool under(String base) => location == base || location.startsWith('$base/');

  // The cook's application is open to a stranger who has no account and is
  // reached from a WhatsApp message; a closed kitchen service is exactly when
  // she is being recruited, so this one is never gated.
  if (location == AppRoutes.kitchensApply) return null;

  if (under(AppRoutes.ship)) return 'ship';
  if (under(AppRoutes.deliveryAgent)) return 'delivery_agent';
  if (under(AppRoutes.grocery)) return 'grocery';
  if (under(AppRoutes.kitchens)) return 'kitchens';
  if (under(AppRoutes.school)) return 'school';
  if (under(AppRoutes.market)) return 'grocery';
  return null;
}
