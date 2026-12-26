/// صنايعي: the customer names a starting price, the artisan answers with his.
///
/// His example, 26 Dec: the customer thinks the job is worth 200, the artisan
/// replies with 400, and the customer chooses. So a request carries the
/// customer's own number ([ArtisanRequest.expectedPrice]) and every answer
/// carries the artisan's ([ArtisanQuote.amount]) — two numbers about one job,
/// side by side, and the order is created at the one the customer accepted.
library;

/// Where a request is in its life.
enum ArtisanRequestStatus {
  searching,
  awarded,
  cancelled,
  expired;

  static ArtisanRequestStatus fromDb(Object? raw) => switch (raw) {
        'awarded' => ArtisanRequestStatus.awarded,
        'cancelled' => ArtisanRequestStatus.cancelled,
        'expired' => ArtisanRequestStatus.expired,
        _ => ArtisanRequestStatus.searching,
      };

  String get db => name;
}

/// One answer from one artisan: his price and his message.
class ArtisanQuote {
  const ArtisanQuote({
    required this.id,
    required this.requestId,
    required this.artisanId,
    required this.amount,
    required this.status,
    required this.expiresAt,
    this.note = '',
    this.artisanName = '',
    this.artisanRating = 0,
  });

  final String id;
  final String requestId;
  final String artisanId;
  final double amount;

  /// His message with the price. Empty when he sent a price alone.
  final String note;
  final String status;
  final DateTime expiresAt;
  final String artisanName;
  final double artisanRating;

  bool get isPending => status == 'pending';

  /// What he answered, against what the customer asked for. Negative means the
  /// artisan came down, positive means he asked for more.
  double gapAgainst(double expectedPrice) => amount - expectedPrice;

  /// «زي اللي طلبته» is a plain acceptance of the customer's number, not a
  /// counter, so the screen says so instead of drawing a 0 as a difference.
  bool isPlainAcceptance(double expectedPrice) =>
      expectedPrice > 0 && (amount - expectedPrice).abs() < 0.01;
}

/// The customer's job.
class ArtisanRequest {
  const ArtisanRequest({
    required this.id,
    required this.title,
    required this.description,
    required this.address,
    required this.expectedPrice,
    required this.status,
    required this.createdAt,
    this.quotes = const <ArtisanQuote>[],
  });

  final String id;
  final String title;
  final String description;
  final String address;

  /// The number the customer had in mind. It is a starting offer, never the
  /// price of the order.
  final double expectedPrice;
  final ArtisanRequestStatus status;
  final DateTime createdAt;
  final List<ArtisanQuote> quotes;

  bool get isOpen => status == ArtisanRequestStatus.searching;

  ArtisanRequest withQuotes(List<ArtisanQuote> next) => ArtisanRequest(
        id: id,
        title: title,
        description: description,
        address: address,
        expectedPrice: expectedPrice,
        status: status,
        createdAt: createdAt,
        quotes: next,
      );
}

/// What the customer fills in to post a job.
class ArtisanRequestDraft {
  const ArtisanRequestDraft({
    required this.title,
    required this.description,
    required this.address,
    required this.expectedPrice,
  });

  final String title;
  final String description;
  final String address;
  final double expectedPrice;

  /// A draft is usable when it says what the job is, where it is, and what the
  /// customer thinks it is worth.
  bool get isComplete =>
      title.trim().isNotEmpty &&
      description.trim().isNotEmpty &&
      address.trim().isNotEmpty &&
      expectedPrice > 0;
}
