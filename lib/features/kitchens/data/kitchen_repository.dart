import 'dart:typed_data';

import '../domain/entities/kitchen_models.dart';

/// A kitchen data failure, carried as a stable code rather than a sentence.
///
/// The code is either the `error` the database function returned
/// (`dish_unavailable`, `below_min_order`, …) or a local one (`offline`,
/// `unauthorized`). The screen turns it into Arabic with `kitchenErrorText`, so
/// the same failure reads the same way on every surface and no Arabic string is
/// hard-coded in the data layer.
class KitchenException implements Exception {
  const KitchenException(this.code, {this.detail});

  final String code;
  final String? detail;

  @override
  String toString() => detail == null ? code : '$code ($detail)';
}

/// Data contract behind the kitchen list, one kitchen, the cart and checkout.
///
/// Two implementations: [DemoKitchenRepository] (in memory, seeded with three
/// kitchens in Faisal) and [SupabaseKitchenRepository] (`kitchen_cards`,
/// `kitchen_dishes`, `kitchen_orders` and the `place_kitchen_order` RPC from
/// migration 20270107).
abstract class KitchenRepository {
  /// Live kitchens, optionally narrowed to one area. `area == null` is every
  /// kitchen the operator has published.
  Future<List<Kitchen>> kitchens({String? area});

  /// `null` when the id does not exist or the kitchen is no longer published.
  Future<Kitchen?> kitchenById(String id);

  /// The kitchen's menu, ordered by section then `sort_order`.
  Future<List<KitchenDish>> dishes(String kitchenId);

  /// The units a dish may be sold by, from the admin's `dish_units` list
  /// (20270138). Names, not ids: every screen prints the word, and the cook
  /// picks from this list rather than typing one, so «كيلو» cannot become
  /// «كيلوجرام» on a second dish and split the customer's filter in two.
  Future<List<String>> dishUnits();

  /// The deposit on an order of this total, from the panel's three rows
  /// (20270218). Null when the panel cannot price it — the screen then shows no
  /// payment step rather than a number nobody chose.
  Future<double?> depositFor(double total);

  /// Every dish's sizes and extras in one kitchen, keyed by dish id (20270215).
  /// One call for the whole menu: the dish page needs both, and a round trip per
  /// dish would make a menu of twenty dishes twenty round trips.
  Future<Map<String, DishExtras>> dishExtras(String kitchenId);

  /// The categories a dish may be filed under, from the admin's `dish_sections`
  /// list (20270138, seeded 20270214). The same rows the customer filters by, so
  /// a category the cook picks is a chip the customer can press.
  Future<List<String>> dishSections();

  /// The public rating: a count and an average, from `kitchen_rating(uuid)`.
  /// `KitchenRating.empty` is the honest answer for a kitchen nobody has rated.
  Future<KitchenRating> rating(String kitchenId);

  /// Sends the cook's application. Throws [KitchenException] with the backend's
  /// code when it refuses.
  Future<String> submitApplication(KitchenApplicationDraft draft);

  /// The food-safety declaration's own words, from the database, so the text she
  /// accepts and the text stored on her row cannot drift (20270205).
  Future<String?> declarationText();

  /// Records that she accepted it. Called straight after a successful submit,
  /// because a declaration that exists only as a function is one nobody made.
  Future<void> recordDeclaration(String applicationId);

  /// Creates the order and returns the stored row, with the server's receipt.
  Future<KitchenOrder> placeOrder(KitchenOrderDraft draft);

  /// The signed-in customer's kitchen orders, newest first.
  Future<List<KitchenOrder>> orders();

  /// One order, live. A missing or unreadable row emits `null`.
  Stream<KitchenOrder?> watchOrder(String id);

  /// Snapshot of one order, used by the polling fallback.
  Future<KitchenOrder?> orderById(String id);

  // ── The cook's side ───────────────────────────────────────────────────────

  /// The kitchens the signed-in cook belongs to, from `my_kitchens()`. Empty for
  /// everyone else, and empty for a cook the operator has not linked yet — which
  /// is exactly what her activation gate reads.
  Future<List<CookKitchen>> myKitchens();

  /// One kitchen's orders, newest first. The database scopes this by membership,
  /// so a kitchen id she is not part of returns nothing rather than an error.
  Future<List<KitchenOrder>> kitchenOrdersFor(String kitchenId);

  /// Her store edits, newest first: what is waiting and what came back.
  ///
  /// Every change to a live shop goes to the operator, so this is how the
  /// settings screen knows which state to draw — and how a rejection's note
  /// reaches her.
  Future<List<KitchenChangeRequest>> myKitchenChangeRequests();

  /// Asks for a change. Returns the stored request.
  ///
  /// The server validates the payload's keys against its own allow-list and
  /// refuses a second request while one is pending (`already_pending`); this
  /// side only ever sends [kKitchenChangeFields], so an unknown key is not
  /// something the screen can produce.
  Future<KitchenChangeRequest> submitKitchenChange(String kitchenId, KitchenChangeDraft draft);

  /// Takes a pending request back, so a mistyped price does not wait for an
  /// operator.
  Future<void> withdrawKitchenChange(String requestId);

  /// Moves an order through the transition table in `set_kitchen_order_status`
  /// and returns the state it landed on. Throws [KitchenException] with the
  /// backend's code (`invalid_transition`, `unauthorized`, …) when refused.
  Future<String> setOrderStatus(String orderId, String status);

  /// Hands the order to the captain auction — the same function the operator's
  /// button calls — and returns the delivery request id.
  Future<String> dispatchOrder(String orderId);

  /// Moves the promise for one order: how long it needs from now, in minutes
  /// (migration 20270174). The dish is not touched, and the customer is told the
  /// new time by the same call.
  Future<DateTime?> reviseReadyTime(String orderId, int prepMinutes);

  /// Where this signed-in user stands with her own kitchen: none, under review,
  /// approved, or rejected with the operator's note. One call, one answer — the
  /// entry point on the storefront renders off this and nothing else.
  Future<KitchenOwnerStatus> myKitchenStatus();

  /// Her menu, including the dishes a customer cannot see yet.
  Future<List<KitchenDish>> cookMenu(String kitchenId);

  /// Creates a dish, or updates the one [KitchenDishDraft.id] names, and returns
  /// the stored row so the screen shows what the database kept.
  Future<KitchenDish> saveDish(KitchenDishDraft draft);

  Future<void> deleteDish(String dishId);

  /// The per-dish switch: sold out today, back tomorrow. The row stays, so the
  /// price and photo survive the day she turns it off.
  Future<void> setDishAvailable(String dishId, bool available);

  /// Today's switch for the whole kitchen. Customers see it as closed and the
  /// place-order function refuses new orders.
  Future<void> setKitchenOpen(String kitchenId, bool open);

  /// Her week. Replaces the whole set in one call, because a half-saved week is
  /// a kitchen closed on a day she cooks.
  Future<void> setKitchenHours(String kitchenId, List<KitchenHoursDay> days);

  /// Her week as stored. An empty list means she has not set one, and then the
  /// open switch alone decides — the same rule `kitchen_open_now` follows.
  Future<List<KitchenHoursDay>> kitchenHours(String kitchenId);

  /// Uploads one dish photo and returns its public URL. The path is
  /// `kitchens/<kitchen_id>/<random>.<ext>`: the storage policy reads the kitchen
  /// out of it, so this is also what keeps her inside her own kitchen.
  Future<String> uploadKitchenPhoto(
    String kitchenId,
    Uint8List bytes,
    String extension,
    String contentType,
  );
}

/// Run before any submit so the demo and the backend reject the same input with
/// the same code instead of trusting the screen.
void validateKitchenDraft(KitchenOrderDraft draft) {
  if (draft.items.isEmpty) {
    throw const KitchenException('empty_cart');
  }
  if (draft.kitchenId.isEmpty) {
    throw const KitchenException('kitchen_not_found');
  }
  if (draft.address.details.trim().isEmpty) {
    throw const KitchenException('missing_address');
  }
  if (draft.paymentMethod.trim().isEmpty) {
    throw const KitchenException('invalid_payment_method');
  }
  for (final KitchenOrderItem item in draft.items) {
    if (item.qty <= 0) throw const KitchenException('invalid_qty');
  }
}
