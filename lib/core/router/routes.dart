import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Every location the app can navigate to.
///
/// Phase A — Step 2 keeps the original locations untouched and adds the new
/// ones as separate constants, so old deep links keep resolving. Typed helpers
/// (`context.pushRide(...)`) live at the bottom of this file.
abstract final class AppRoutes {
  // ---- Auth / onboarding ----
  static const String splash = '/splash';
  static const String login = '/login';
  static const String otp = '/otp';
  static const String role = '/role';
  static const String roleActivation = '/role-activation';
  static const String roleDetails = '/role-details';
  static const String onboarding = '/onboarding';
  /// Gender + national-ID verification (sign-up and «حسابي»).
  static const String verifyIdentity = '/verify-identity';
  /// Comprehensive passenger registration (profile + gender verification).
  static const String riderRegistration = '/register/rider';
  /// Comprehensive captain registration (identity + documents + vehicle).
  static const String captainRegistration = '/register/captain';
  /// Screen for an admin-added platform service without a dedicated flow.
  static const String platformServiceBase = '/service';
  static String platformService(String code) => '$platformServiceBase/$code';
  static const String platformServicePattern = '$platformServiceBase/:code';

  /// What a service is, how it is priced and what it needs, before its flow.
  static String serviceDetails(String code) => '$platformServiceBase/$code/details';
  /// Device-local Supabase link screen (Project URL + anon key).
  static const String connect = '/connect';

  /// Raw-HTTP probe of `request-otp` / `verify-otp` (status + body).
  static const String diagnostics = '/diagnostics';

  /// The design system page, admin-only.
  ///
  /// Unlinked from every entry point, and gated on an admin session as well:
  /// unlinked is not unreachable. The URL is guessable, and a page that shows
  /// every component in the system with no context is not something a customer
  /// should be able to find. Everyone else is sent to the home screen.
  static const String designSystem = '/design-system';

  // ---- Existing rider destinations ----
  static const String home = '/home';

  /// Where a link to a service the admin has switched off lands.
  static const String serviceUnavailable = '/service-unavailable';
  static const String createOrder = '/order/create';
  static const String confirmOrder = '/order/confirm';
  static const String deliveries = '/deliveries';
  static const String market = '/market';
  static const String account = '/account';
  static const String guide = '/guide';
  static const String news = '/news';
  static const String more = '/more';
  static const String captainMode = '/captain-mode';

  // ---- Existing captain destinations ----
  static const String captainHome = '/captain';
  static const String captainScheduled = '/captain/scheduled';
  static const String captainWallet = '/captain/wallet';
  static const String captainProfile = '/captain/profile';
  static const String captainLevels = '/captain/levels';
  static const String captainGuide = '/captain/guide';
  static const String captainNews = '/captain/news';
  static const String captainMore = '/captain/more';

  /// The captain's half of one kitchen order: collect here, deliver there,
  /// collect this much. Keyed by the delivery request, which is what the captain
  /// is assigned to.
  static const String captainKitchenDelivery = '/captain/kitchen-delivery';
  static String captainKitchenDeliveryFor(String requestId) =>
      '$captainKitchenDelivery/$requestId';
  static const String captainKitchenDeliveryPattern =
      '$captainKitchenDelivery/:requestId';

  // ---- Existing shared destinations ----
  static const String wallet = '/wallet';
  static const String walletTopUp = '/wallet/topup';
  static const String walletWithdraw = '/wallet/withdraw';
  static const String walletReport = '/wallet/report';
  static const String support = '/support';
  /// `/support/chat` — the person's one conversation with the admin.
  static const String supportChat = '/support/chat';
  static const String notifications = '/notifications';
  static const String addresses = '/addresses';
  static const String myNumbers = '/my-numbers';
  static const String paymentMethods = '/payment-methods';
  static const String editProfile = '/profile/edit';

  // ---- الصنايعي (handyman) ----
  static const String handymanProfileBase = '/handyman/profile';
  static const String handymanRequestBase = '/handyman/request';
  static const String handymanProvider = '/handyman/provider';

  // ---- Existing school transport ----
  static const String school = '/school';
  static const String schoolBooking = '/school/booking';
  static const String captainSchool = '/captain/school';

  // ---- Step 2: four-tab shell branches (Rider) ----
  static const String riderShellHome = '/rider/home';
  static const String riderShellOrders = '/rider/orders';
  static const String riderShellWallet = '/rider/wallet';
  static const String riderShellProfile = '/rider/profile';

  // ---- Step 2: four-tab shell branches (Captain) ----
  static const String captainShellDashboard = '/cpt/dashboard';
  static const String captainShellTrips = '/cpt/trips';
  static const String captainShellWallet = '/cpt/wallet';
  static const String captainShellProfile = '/cpt/profile';

  // ---- Step 2: four-tab shell branches (Parent) ----
  static const String parentChildren = '/parent/children';
  static const String parentInvoices = '/parent/invoices';
  static const String parentProfile = '/parent/profile';

  // ---- Step 2: four-tab shell branches (Admin, dark) ----
  static const String adminOverview = '/admin/overview';
  static const String adminServices = '/admin/services';
  static const String adminUsers = '/admin/users';
  static const String adminSettings = '/admin/settings';
  static const String adminVehicles = '/admin/vehicles';
  static const String adminServiceArt = '/admin/service-art';
  static const String adminDashboard = '/admin';

  // ---- Step 2: new ride routes ----
  static const String ride = '/ride';

  // ---- Part I: one screen per ride product ----
  /// `/ride/intra` — inside the city (same governorate).
  static const String rideIntra = '/ride/intra';

  /// `/ride/inter` — between cities and governorates.
  static const String rideInter = '/ride/inter';
  static const String rideGuest = '/ride/guest';

  // ---- Part I: drawer services and account shortcuts ----
  static const String handyman = '/handyman';
  static const String orders = '/orders';
  static const String settings = '/settings';
  static const String rideTrackingBase = '/ride/tracking';
  static const String rideChatBase = '/ride/chat';
  static const String rideRatingBase = '/ride/rating';

  // ---- Step 2: new shipping routes ----
  static const String ship = '/ship';
  static const String shipTrackingBase = '/ship/tracking';
  static const String deliveryAgent = '/delivery-agent';
  /// The courier's own board: the parcels he can take, not the page a customer
  /// uses to order one. `/delivery-agent` stays the customer's booking screen.
  static const String deliveryAgentWork = '/delivery-agent/work';
  static const String shipDelivery = '/ship/delivery';
  static const String delivery = '/delivery';

  // ---- Step 2: new grocery routes ----
  static const String grocery = '/grocery';
  static const String groceryProductBase = '/grocery/product';
  static const String groceryOrderBase = '/grocery/order';
  static const String cart = '/cart';
  static const String checkout = '/checkout';

  // ---- Home kitchens (home food) ----
  static const String kitchens = '/kitchens';
  static const String kitchensCart = '/kitchens/cart';
  static const String kitchensCheckout = '/kitchens/checkout';
  /// The cook's application form. Public: the link is sent on WhatsApp to a
  /// woman who does not have an account.
  static const String kitchensApply = '/kitchens/apply';

  // ---- The cook's own screens ----
  /// Her landing screen: her orders, or the activation gate when the operator
  /// has not linked her kitchen yet. Not under `/kitchens` on purpose — that
  /// branch is the customer's, and a cook is not a customer here.
  static const String cook = '/cook';
  static const String cookMenu = '/cook/menu';
  /// Her shop settings: what customers see, and the queue every edit goes
  /// through. Reached from her own panel, never from the customer drawer.
  static const String cookSettings = '/cook/settings';

  /// Her opening hours, on their own screen: one save, and a row here that
  /// shows the week without opening anything.
  static const String cookHours = '/cook/hours';
  static const String kitchenBase = '/kitchens/k';
  static const String kitchenOrderBase = '/kitchens/order';

  /// One dish, addressable on its own so a cook can send a single dish on
  /// WhatsApp instead of the whole storefront. The page is a sheet over her
  /// kitchen: the URL is what makes it shareable, the sheet is what makes it
  /// feel like part of the menu.
  static const String kitchenDishPattern = '/kitchens/k/:id/dish/:dishId';

  // ---- Step 2: new school routes ----
  static const String schoolAddStudent = '/school/add-student';
  static const String schoolTrackingBase = '/school/tracking';
  static const String schoolInvoices = '/school/invoices';

  // ---- Step 2: parent routes ----
  static const String parentDashboard = '/parent/dashboard';
  static const String parentStudentBase = '/parent/student';
  static const String parentAbsenceBase = '/parent/absence';
  static const String parentChatBase = '/parent/chat';

  // ---- Step 2: settings & extras ----
  static const String safetySettings = '/settings/safety';
  static const String emergencySettings = '/settings/emergency';
  static const String coupons = '/coupons';

  // ---- Step 2: new captain routes ----
  static const String captainPinBase = '/captain/pin';
  static const String captainSchoolTripBase = '/captain/school-trip';
  static const String captainVehicle = '/captain/vehicle';
  static const String captainStats = '/captain/stats';
  static const String captainWithdraw = '/captain/withdraw';
  static const String captainDashboard = '/captain/dashboard';

  // ---- Part J: one captain screen per drawer row (no bottom bar) ----
  static const String captainRideRequests = '/captain/ride-requests';
  static const String captainShipRequests = '/captain/ship-requests';
  static const String captainSchoolTrips = '/captain/school-trips';
  static const String captainEarnings = '/captain/earnings';
  static const String captainTripsHistory = '/captain/trips-history';
  static const String captainNotifications = '/captain/notifications';
  static const String captainSettings = '/captain/settings';

  /// Legacy captain deep links kept alive by redirects.
  static const String captainRideLegacy = '/captain/ride';
  static const String captainShipLegacy = '/captain/ship';

  // ---- Legacy path builders ----
  static String offers(String requestId) => '/order/$requestId/offers';
  static String track(String requestId) => '/order/$requestId/track';
  static String rate(String tripId) => '/rate/$tripId';
  static String captainRequest(String requestId) => '/captain/request/$requestId';
  static String captainTrip(String tripId) => '/captain/trip/$tripId';

  /// The record of a finished trip — a different screen from
  /// [captainTrip], which is the live one. One `s`: `/captain/trip/<id>` is a
  /// trip in progress, `/captain/trips/<id>` is what it was.
  static String captainTripDetails(String tripId) => '/captain/trips/$tripId';

  // ---- Step 2 path builders ----
  static String rideTracking(String id) => '$rideTrackingBase/$id';
  static String rideChat(String id) => '$rideChatBase/$id';
  static String rideRating(String id) => '$rideRatingBase/$id';
  static String shipTracking(String id) => '$shipTrackingBase/$id';
  static String groceryProduct(String id) => '$groceryProductBase/$id';
  static String groceryOrder(String id) => '$groceryOrderBase/$id';
  static String kitchen(String id) => '$kitchenBase/$id';
  static String kitchenDish(String kitchenId, String dishId) =>
      '${kitchen(kitchenId)}/dish/$dishId';
  static String kitchenOrder(String id) => '$kitchenOrderBase/$id';
  static String schoolTracking(String id) => '$schoolTrackingBase/$id';
  static String parentStudent(String id) => '$parentStudentBase/$id';
  static String parentAbsence(String id) => '$parentAbsenceBase/$id';
  static String parentChat(String lineId) => '$parentChatBase/$lineId';
  static String handymanProfile(String id) => '$handymanProfileBase/$id';
  static String handymanRequest(String id) => '$handymanRequestBase/$id';
  static String captainPin(String id) => '$captainPinBase/$id';
  static String captainSchoolTrip(String id) => '$captainSchoolTripBase/$id';

  // ---- Route patterns (used by GoRoute definitions) ----
  static const String rideTrackingPattern = '$rideTrackingBase/:id';
  static const String rideChatPattern = '$rideChatBase/:id';
  static const String rideRatingPattern = '$rideRatingBase/:id';
  static const String shipTrackingPattern = '$shipTrackingBase/:id';
  static const String groceryProductPattern = '$groceryProductBase/:id';
  static const String groceryOrderPattern = '$groceryOrderBase/:id';
  static const String kitchenPattern = '$kitchenBase/:id';

  // ---- One conversation per order ----
  // A route, not a sheet: the conversation is part of the order's record and
  // is reachable from more than one screen (customer, cook, captain, courier),
  // so it needs an address of its own rather than a fourth copy of the sheet.
  static const String orderChatBase = '/order-chat';
  static String orderChat(String kind, String id) => '$orderChatBase/$kind/$id';
  static const String orderChatPattern = '$orderChatBase/:kind/:id';
  static const String kitchenOrderPattern = '$kitchenOrderBase/:id';
  static const String schoolTrackingPattern = '$schoolTrackingBase/:id';
  static const String parentStudentPattern = '$parentStudentBase/:id';
  static const String parentAbsencePattern = '$parentAbsenceBase/:id';
  static const String parentChatPattern = '$parentChatBase/:id';
  static const String handymanProfilePattern = '$handymanProfileBase/:id';
  static const String handymanRequestPattern = '$handymanRequestBase/:id';
  static const String captainPinPattern = '$captainPinBase/:id';
  static const String captainSchoolTripPattern = '$captainSchoolTripBase/:id';
}

/// Arguments handed over through `GoRouterState.extra` for `/ride*` routes.
@immutable
class RideRouteArgs {
  const RideRouteArgs({this.id = '', this.label});

  final String id;
  final String? label;
}

/// Arguments for `/ship` and `/ship/tracking/:id`.
@immutable
class ShipRouteArgs {
  const ShipRouteArgs({this.id = '', this.label});

  final String id;
  final String? label;
}

/// Arguments for `/grocery/product/:id` and `/cart`.
@immutable
class GroceryRouteArgs {
  const GroceryRouteArgs({this.id = '', this.label});

  final String id;
  final String? label;
}

/// Arguments for `/handyman/profile/:id` and `/handyman/request/:id`.
@immutable
class HandymanRouteArgs {
  const HandymanRouteArgs({this.id = '', this.name});

  final String id;
  final String? name;
}

/// Arguments for `/ride/rating/:id` (trip being rated).
@immutable
class RideRatingArgs {
  const RideRatingArgs({required this.id, this.captainName});

  final String id;
  final String? captainName;
}

/// Arguments for `/parent/student/:id` and `/parent/absence/:id`.
@immutable
class StudentRouteArgs {
  const StudentRouteArgs({required this.id, this.name});

  final String id;
  final String? name;
}

/// Arguments for `/captain/pin/:id` and `/captain/school-trip/:id`.
@immutable
class CaptainTripRouteArgs {
  const CaptainTripRouteArgs({required this.id, this.pin});

  final String id;
  final String? pin;
}

/// Typed navigation helpers so screens never hard-code strings.
///
/// Each helper returns the `push` future so callers can `await` it (the project
/// enables `unawaited_futures`, so returning the future keeps the lints happy).
extension AppNavigation on BuildContext {
  GoRouterPush get _push => GoRouterPush(this);

  Future<void> pushRide({String id = ''}) =>
      _push(AppRoutes.ride, RideRouteArgs(id: id));

  Future<void> pushShip({String id = ''}) =>
      _push(AppRoutes.ship, ShipRouteArgs(id: id));

  Future<void> pushDeliveryAgent({String id = ''}) =>
      _push(AppRoutes.deliveryAgent, ShipRouteArgs(id: id));

  Future<void> pushRideTracking(String id) =>
      _push(AppRoutes.rideTracking(id), RideRouteArgs(id: id));

  Future<void> pushRideChat(String id) =>
      _push(AppRoutes.rideChat(id), RideRouteArgs(id: id));

  Future<void> pushRideRating(String id) =>
      _push(AppRoutes.rideRating(id), RideRatingArgs(id: id));

  Future<void> pushShipTracking(String id) =>
      _push(AppRoutes.shipTracking(id), ShipRouteArgs(id: id));

  Future<void> pushGrocery() => _push(AppRoutes.grocery, null);

  Future<void> pushGroceryProduct(String id) =>
      _push(AppRoutes.groceryProduct(id), GroceryRouteArgs(id: id));

  Future<void> pushGroceryOrder(String id) =>
      _push(AppRoutes.groceryOrder(id), GroceryRouteArgs(id: id));

  Future<void> pushCart() => _push(AppRoutes.cart, null);

  Future<void> pushCheckout() => _push(AppRoutes.checkout, null);

  Future<void> pushKitchens() => _push(AppRoutes.kitchens, null);

  Future<void> pushKitchen(String id) => _push(AppRoutes.kitchen(id), null);

  Future<void> pushCookSettings() => _push(AppRoutes.cookSettings, null);

  Future<void> pushKitchenCart() => _push(AppRoutes.kitchensCart, null);

  Future<void> pushKitchenCheckout() => _push(AppRoutes.kitchensCheckout, null);

  Future<void> pushKitchenOrder(String id) => _push(AppRoutes.kitchenOrder(id), null);

  Future<void> pushCookApply() => _push(AppRoutes.kitchensApply, null);

  Future<void> pushCook() => _push(AppRoutes.cook, null);

  Future<void> pushCookMenu() => _push(AppRoutes.cookMenu, null);

  Future<void> pushSchoolAddStudent() =>
      _push(AppRoutes.schoolAddStudent, null);

  Future<void> pushSchoolTracking(String id) =>
      _push(AppRoutes.schoolTracking(id), StudentRouteArgs(id: id));

  Future<void> pushParentChat(String lineId) =>
      _push(AppRoutes.parentChat(lineId), null);

  Future<void> pushSchoolInvoices() => _push(AppRoutes.schoolInvoices, null);

  Future<void> pushParentDashboard() =>
      _push(AppRoutes.parentDashboard, null);

  Future<void> pushParentStudent(String id) =>
      _push(AppRoutes.parentStudent(id), StudentRouteArgs(id: id));

  Future<void> pushParentAbsence(String id) =>
      _push(AppRoutes.parentAbsence(id), StudentRouteArgs(id: id));

  Future<void> pushHandymanProfile(String id) =>
      _push(AppRoutes.handymanProfile(id), HandymanRouteArgs(id: id));

  Future<void> pushHandymanRequest(String id) =>
      _push(AppRoutes.handymanRequest(id), HandymanRouteArgs(id: id));

  Future<void> pushHandymanProvider() => _push(AppRoutes.handymanProvider, null);

  Future<void> pushSafetySettings() => _push(AppRoutes.safetySettings, null);

  Future<void> pushEmergencySettings() =>
      _push(AppRoutes.emergencySettings, null);

  Future<void> pushNotifications() => _push(AppRoutes.notifications, null);

  Future<void> pushCoupons() => _push(AppRoutes.coupons, null);

  Future<void> pushCaptainPin(String id) =>
      _push(AppRoutes.captainPin(id), CaptainTripRouteArgs(id: id));

  Future<void> pushCaptainSchoolTrip(String id) =>
      _push(AppRoutes.captainSchoolTrip(id), CaptainTripRouteArgs(id: id));

  Future<void> pushCaptainVehicle() => _push(AppRoutes.captainVehicle, null);

  Future<void> pushCaptainStats() => _push(AppRoutes.captainStats, null);

  Future<void> pushCaptainWithdraw() => _push(AppRoutes.captainWithdraw, null);
}

/// Tiny indirection so the extension above reads as one line per route and the
/// `push` future is returned instead of dropped.
class GoRouterPush {
  const GoRouterPush(this.context);

  final BuildContext context;

  Future<void> call(String location, Object? extra) => GoRouter.of(context)
      .push<void>(location, extra: extra)
      .then<void>((void _) {});
}
