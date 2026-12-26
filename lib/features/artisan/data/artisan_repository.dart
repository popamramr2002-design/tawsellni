import '../domain/entities/artisan_models.dart';

/// Why an artisan request could not be posted or answered. A code, not a
/// sentence: the screen owns the wording.
enum ArtisanFailure { invalidDraft, notSignedIn, notFound, alreadyAwarded }

class ArtisanException implements Exception {
  const ArtisanException(this.failure);

  final ArtisanFailure failure;

  @override
  String toString() => 'ArtisanException($failure)';
}

/// The seam between the صنايعي customer screens and the database
/// (`artisan_requests`, `artisan_quotes`, `artisan_orders` — 20270351).
abstract class ArtisanRepository {
  /// Posts the job the customer described. The price he typed is his starting
  /// offer, stored on the request and never used as the order's amount.
  Future<ArtisanRequest> postRequest(ArtisanRequestDraft draft);

  /// The signed-in customer's own requests, newest first.
  Stream<List<ArtisanRequest>> watchMyRequests();

  /// Withdraws a request that is still open.
  Future<void> cancelRequest(String requestId);

  /// Accepts one answer. The order is created server-side at the accepted
  /// quote's amount, with the panel's commission on it.
  Future<void> acceptQuote(String quoteId);

  /// The jobs a craftsman can answer: every request still open, newest first,
  /// with the price the customer had in mind on it.
  Stream<List<ArtisanRequest>> watchOpenRequests();

  /// Sends his price and his message. Sending again before the customer
  /// answers replaces his own number rather than adding a second one.
  Future<void> sendQuote(String requestId, {required double amount, String note = ''});
}
