import 'routes.dart';

/// Where a cook belongs, and where everyone else may not go.
///
/// Pure, so it can be stated in a test without building a router: the guard in
/// `app_router.dart` is one call to this function and nothing else.
///
/// The reason it redirects in both directions: she has no home tile to fall back
/// to (the rider home would show her a customer's app), and her screens show
/// customers' names and orders, so they are hers alone.
String? cookRouteRedirect({required bool isCook, required String location}) {
  final bool onCookRoute =
      location == AppRoutes.cook || location.startsWith('${AppRoutes.cook}/');
  if (onCookRoute && !isCook) return AppRoutes.home;
  if (isCook && !onCookRoute) return AppRoutes.cook;
  return null;
}
