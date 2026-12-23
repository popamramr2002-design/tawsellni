import 'routes.dart';

/// Where a cook belongs, and where everyone else may not go.
///
/// Pure, so it can be stated in a test without building a router: the guard in
/// `app_router.dart` is one call to this function and nothing else.
///
/// The reason it redirects in both directions: she has no home tile to fall back
/// to (the rider home would show her a customer's app), and her screens show
/// customers' names and orders, so they are hers alone.
String? cookRouteRedirect({
  required bool isCook,
  required String location,
  bool isKitchenOwner = false,
}) {
  final bool onCookRoute =
      location == AppRoutes.cook || location.startsWith('${AppRoutes.cook}/');
  // Her panel is also the only place an approved owner can manage her kitchen.
  // Approval does not make her a `cook` account — the operator links her later
  // with `link_kitchen_member` — and the storefront's kitchen page is the
  // customer's view of it, not hers. So the door opens for her too, and only
  // for her: `isKitchenOwner` comes from `my_kitchen_status()` saying approved.
  if (onCookRoute && !isCook && !isKitchenOwner) return AppRoutes.home;
  if (isCook && !onCookRoute) return AppRoutes.cook;
  return null;
}
