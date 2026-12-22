import '../domain/entities/handyman_models.dart';

/// The seam between the صنايعي screens and whatever stores the data.
///
/// There is no handyman table in the schema yet, so the only implementation is
/// [DemoHandymanRepository]. When the backend lands it is one more class here
/// plus a provider switch — the screens do not change. The tables it will need:
///
///   * `handyman_trades`   id, name_key, icon, sort_order, active
///   * `handymen`          id, user_id, trade_id, bio, min_price, max_price,
///                         rating, jobs_done, available, active
///   * `handyman_areas`    handyman_id, area_name
///   * `handyman_work`     id, handyman_id, title, area, price, done_at,
///                         photo_path (a `handyman-work` storage bucket)
///   * `handyman_requests` id, handyman_id, customer_id, description, address,
///                         when_label, budget, accepted, created_at
///
/// The request row is the one that needs a policy decision (who may read a
/// request: the handyman and the customer only), which is why it is listed
/// rather than assumed.
abstract class HandymanRepository {
  /// Every active trade, with how many handymen offer it.
  Future<List<HandymanTrade>> trades();

  /// Handymen, optionally narrowed to one trade.
  Future<List<Handyman>> handymen({String? tradeId});

  /// One handyman, or null when the id is unknown.
  Future<Handyman?> handyman(String id);

  /// The signed-in handyman's own profile.
  Future<Handyman?> myProfile();

  /// Saves the fields the handyman owns: his price range, his areas and whether
  /// he takes jobs today.
  Future<Handyman> updateProfile({
    double? minPrice,
    double? maxPrice,
    List<String>? areas,
    bool? available,
  });

  /// Sends a job request. Throws [HandymanException] when the draft is not
  /// usable, so the screen never reports a request that was not recorded.
  Future<HandymanJobRequest> requestJob(HandymanRequestDraft draft);

  /// The requests waiting for the signed-in handyman, newest first.
  Future<List<HandymanJobRequest>> incomingRequests();

  /// Accepts or declines one request.
  Future<HandymanJobRequest> respondToRequest(String id, {required bool accept});
}

/// Why a handyman read or write could not be completed.
///
/// The failure is a code, not a sentence: the screen owns the wording, so this
/// file holds no user-facing text and the repository stays translatable.
enum HandymanFailure {
  /// The draft is missing the problem or the address.
  invalidDraft,

  /// The handyman or the request no longer exists.
  notFound,
}

class HandymanException implements Exception {
  const HandymanException(this.failure);

  final HandymanFailure failure;

  @override
  String toString() => 'HandymanException($failure)';
}
