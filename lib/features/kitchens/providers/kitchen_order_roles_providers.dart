import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_providers.dart';
import '../data/kitchen_order_roles_api.dart';
import '../domain/entities/kitchen_order_roles.dart';

/// The two server reads behind the split order screen.
///
/// Kept out of `kitchen_providers.dart` because these are not part of the
/// kitchen catalogue: one of them is the captain's, and both exist only to answer
/// "who is on this order, and what may I know about them".
///
/// Typed as the reader, not the implementation: a widget test and a golden give
/// it a fixed answer instead of a Supabase client, and neither should have to
/// know how the HTTP call is shaped.
final Provider<KitchenOrderRolesReader> kitchenOrderRolesApiProvider =
    Provider<KitchenOrderRolesReader>(
  (ref) => KitchenOrderRolesApi(ref.watch(supabaseClientProvider)),
);

/// The cook's half, per order.
///
/// `autoDispose` and refreshed on the sheet's own clock: she opens one order at a
/// time and the answer changes while she looks at it, which is the whole point of
/// the block — «جاي يستلم» has to become «وصل» without her closing and reopening.
final AutoDisposeFutureProviderFamily<KitchenHandover?, String>
    kitchenHandoverProvider =
    FutureProvider.autoDispose.family<KitchenHandover?, String>(
  (ref, String orderId) =>
      ref.watch(kitchenOrderRolesApiProvider).handover(orderId),
);

/// The captain's half, per request.
final AutoDisposeFutureProviderFamily<KitchenDelivery?, String>
    kitchenDeliveryProvider =
    FutureProvider.autoDispose.family<KitchenDelivery?, String>(
  (ref, String requestId) =>
      ref.watch(kitchenOrderRolesApiProvider).delivery(requestId),
);

/// What the captain collects, per request — the number, not the price.
///
/// Its own provider because it is its own read: `kitchen_delivery_view` cannot
/// answer it, and a null here is a real answer ("could not be read") that the
/// screen must show rather than paper over with the total.
final AutoDisposeFutureProviderFamily<KitchenDeliveryDue?, String>
    kitchenDeliveryDueProvider =
    FutureProvider.autoDispose.family<KitchenDeliveryDue?, String>(
  (ref, String requestId) =>
      ref.watch(kitchenOrderRolesApiProvider).deliveryDue(requestId),
);
