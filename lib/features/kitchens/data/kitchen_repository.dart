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
/// The declaration version this build shows and asks the server to record.
///
/// It is one string in one place on purpose: `kitchen_declaration_text(version)`
/// has a case per version, and a version the function has no case for comes back
/// null - the form then shows no declaration instead of one it invented. When the
/// words change, the function gets a new case and this constant moves with it.
const String kCookDeclarationVersion = '2027-01';

abstract class KitchenRepository {
  /// Live kitchens, optionally narrowed to one area. `area == null` is every
  /// kitchen the operator has published.
  Future<List<Kitchen>> kitchens({String? area});

  /// What the customer pays now for an order of this total: the عربون.
  ///
  /// Asked of the server rather than computed here, because the number the
  /// screen prints has to be the number the order is charged. `null` means the
  /// panel has not priced a deposit (or the read failed), and the checkout then
  /// shows no amount at all: a money figure that cannot be read must say so
  /// rather than fall back to a plausible one.
  ///
  /// Zero means the owner has switched the deposit off, and the checkout draws
  /// no payment step.
  Future<double?> depositFor(double total);

  /// Attaches the customer's transfer screenshot to an order and asks the
  /// server to record it as a claim.
  ///
  /// The order's `deposit_status` stays `claimed` until an admin confirms it —
  /// this call cannot pay anything, which is the point.
  Future<void> submitDepositProof({
    required String orderId,
    required Uint8List bytes,
    required String extension,
  });

  /// `null` when the id does not exist or the kitchen is no longer published.
  Future<Kitchen?> kitchenById(String id);

  /// The kitchen's menu, ordered by section then `sort_order`.
  ///
  /// Includes the unit rows: a dish sold in three units is three rows, and the
  /// screen groups them under the head dish rather than listing them twice.
  Future<List<KitchenDish>> dishes(String kitchenId);

  /// The units a dish may be sold by, from the admin's `dish_units` list. The
  /// cook picks from it and cannot invent one.
  Future<List<String>> dishUnits();

  /// The sections a dish may sit in, from the admin's `dish_sections` list. The
  /// column is a foreign key to `dish_sections(name)`, so this is a list to pick
  /// from, not a text field: free text is what let an unresolvable value reach
  /// the key.
  Future<List<String>> dishSections();

  /// The public rating: a count and an average, from `kitchen_rating(uuid)`.
  /// `KitchenRating.empty` is the honest answer for a kitchen nobody has rated.
  Future<KitchenRating> rating(String kitchenId);

  /// Sends the cook's application. Throws [KitchenException] with the backend's
  /// code when it refuses.
  Future<String> submitApplication(KitchenApplicationDraft draft);

  /// The declaration's words as the server holds them for [version].
  ///
  /// Null when the server does not know that version, and the form then shows no
  /// declaration at all. A form must never invent the words of something a cook
  /// agrees to: a text the app wrote and the server never stored is an agreement
  /// nobody can produce later.
  Future<String?> declarationText(String version);

  /// Records that the cook accepted [version].
  ///
  /// [applicationId] is the application the form just created. The documents
  /// screen has no application in hand — it is a list of papers, not a form — so
  /// it passes nothing and the server attaches the acceptance to the caller's
  /// latest application itself.
  ///
  /// The server writes the words it holds for that version, not words the app
  /// sends, so the row always says what was actually agreed.
  Future<void> recordDeclaration(String version, {String? applicationId});

  /// Creates the order and returns the stored row, with the server's receipt.
  Future<KitchenOrder> placeOrder(KitchenOrderDraft draft);

  /// The customer cancels their own order (item 86).
  ///
  /// Returns true when the cancel happened after the kitchen had started
  /// cooking, which is the case that locks cash on this person. The lock itself
  /// is the server's: the screen only reports what the server decided.
  Future<bool> cancelMyOrder(String orderId, {String? reason});

  /// The signed-in customer's kitchen orders, newest first.
  Future<List<KitchenOrder>> orders();

  /// One order, live. A missing or unreadable row emits `null`.
  Stream<KitchenOrder?> watchOrder(String id);

  /// Snapshot of one order, used by the polling fallback.
  Future<KitchenOrder?> orderById(String id);

  /// Reports a problem with an order and stops its money where it stands.
  ///
  /// Nothing is decided here and nothing moves: the hold is the default state
  /// of a disputed order, and an admin names the cause before any money does
  /// anything (20270355).
  Future<void> reportOrderFailure(String orderId, {String? note});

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

  /// Her week: one row per day she is open.
  ///
  /// Empty is a real answer and it does not mean "closed" — it means nobody has
  /// told the storefront when she shuts, so the card keeps its day-level wording
  /// rather than inventing an hour.
  Future<List<KitchenHours>> myKitchenHours(String kitchenId);

  /// Replaces her whole week in one call, so a half-saved week is impossible.
  /// Writes her week and answers **how many days it wrote**. A week with every
  /// day closed writes nothing, and the screen has to be able to say that
  /// instead of showing the same silence a failed save shows.
  Future<int> saveKitchenHours(String kitchenId, List<KitchenHours> hours);

  /// Asks for a change. Returns the stored request.
  ///
  /// The server validates the payload's keys against its own allow-list and
  /// refuses a second request while one is pending (`already_pending`); this
  /// side only ever sends [kKitchenChangeFields], so an unknown key is not
  /// something the screen can produce.
  Future<KitchenChangeRequest> submitKitchenChange(
      String kitchenId, KitchenChangeDraft draft);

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

  /// Uploads one dish photo as two copies and returns the public URL. The path
  /// is `kitchens/<kitchen_id>/<random>.<ext>`: the storage policy reads the
  /// kitchen out of it, so this is also what keeps her inside her own kitchen.
  /// [ownerKind] says what the photo belongs to so the private original is
  /// recorded against the right thing.
  Future<String> uploadKitchenPhoto(
    String kitchenId,
    Uint8List bytes,
    String extension,
    String contentType, {
    String ownerKind = 'kitchen',
    String? ownerId,
  });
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
