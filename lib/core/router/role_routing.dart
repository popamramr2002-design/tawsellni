import '../../features/kitchens/providers/kitchen_providers.dart';
import 'routes.dart';

/// Where a cook lands, and who may not open her screens.
///
/// Pure, so it can be stated in a test without building a router: the guard in
/// `app_router.dart` is one call to this function and nothing else.
///
/// Two different jobs, deliberately kept apart:
///
/// - **A landing decision.** A cook has no home tile to fall back to, so an
///   entry route (the splash, the rider home) sends her to her panel. It happens
///   once, on the way in, and it is not a statement about where she may stand.
/// - **A permission rule.** Her panel shows customers' names and orders, so
///   nobody else may open it. That is the only refusal in this file.
///
/// It used to do the first job on every route outside `/cook`, which caged her:
/// she could not browse a storefront, open another kitchen's page or follow a
/// link, and every attempt was rendered to her as «الصفحة دي مش متاحة لحسابك» -
/// a permission message for what was only a redirect. Both halves of that were
/// wrong. A cook may order from any kitchen, so she may stand anywhere a
/// customer may; only her own panel is hers alone.
String? cookRouteRedirect({
  required bool isCook,
  required String location,
  KitchenOwnerAnswer ownerAnswer = KitchenOwnerAnswer.unknown,
  bool isEntry = false,
}) {
  final bool onCookRoute =
      location == AppRoutes.cook || location.startsWith('${AppRoutes.cook}/');
  // Her panel is also the only place an approved owner can manage her kitchen.
  // Approval does not make her a `cook` account — the operator links her later
  // with `link_kitchen_member` — and the storefront's kitchen page is the
  // customer's view of it, not hers. So the door opens for her too, and only
  // for her: `isKitchenOwner` comes from `my_kitchen_status()` saying approved.
  // Refused only when the answer is a known "no". `unknown` is a read that has
  // not happened or has failed, and turning that into "not an owner" is how a
  // real owner gets locked out of her own panel during a network outage.
  if (onCookRoute && !isCook && ownerAnswer == KitchenOwnerAnswer.notOwner) {
    return AppRoutes.home;
  }
  // On the way in, not on every route: a landing decision, silent, and it stops
  // applying the moment she is inside the app.
  if (isCook && isEntry && !onCookRoute) return AppRoutes.cook;
  return null;
}
