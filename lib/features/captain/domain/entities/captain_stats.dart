/// Aggregates for the captain statistics screen.
///
/// Kept as a plain value object (no JSON here) because the demo and the
/// Supabase implementations arrive at the same numbers from different sources,
/// and the screen must not care which one it got.
library;

/// The three windows the stats screen offers.
enum CaptainPeriod {
  today(label: 'اليوم', days: 1),
  week(label: 'آخر 7 أيام', days: 7),
  month(label: 'آخر 30 يومًا', days: 30);

  const CaptainPeriod({required this.label, required this.days});

  final String label;
  final int days;

  /// Start of the window, inclusive. `today` starts at midnight local time so
  /// "اليوم" means the calendar day, not the last 24 hours.
  DateTime from(DateTime now) {
    // Calendar arithmetic, not `subtract(Duration(days: …))`: a Duration is an
    // absolute span, so it lands on 01:00 instead of midnight whenever the
    // window crosses a DST change (Egypt is UTC+2/+3). `DateTime` normalises an
    // out-of-range day into the previous month, so this stays exact.
    return DateTime(now.year, now.month, now.day - (days - 1));
  }
}

/// One star rating shown at the bottom of the stats screen.
class RatingEntry {
  const RatingEntry({required this.stars, this.comment, this.approvedAt});

  /// One row of `my_approved_ratings`: the stars, the words, and the approval
  /// date. There is no author field and no trip field to forget to hide.
  factory RatingEntry.fromMap(Map<String, dynamic> map) {
    final Object? rawComment = map['comment'];
    final String? comment =
        rawComment is String && rawComment.trim().isNotEmpty ? rawComment.trim() : null;
    final Object? rawApproved = map['approved_at'];
    return RatingEntry(
      stars: map['stars'] is int
          ? map['stars'] as int
          : int.tryParse('${map['stars']}') ?? 5,
      comment: comment,
      approvedAt: rawApproved == null ? null : DateTime.tryParse('$rawApproved')?.toLocal(),
    );
  }

  final int stars;
  final String? comment;

  /// When a reviewer approved this rating — **not** when the trip ended.
  ///
  /// Since 20270310 the only ratings a person reads about themselves are the
  /// approved ones, and they arrive without an author and without a trip. The
  /// approval date is the one date the owner allowed, because it says nothing
  /// about which trip produced it.
  final DateTime? approvedAt;
}

/// Everything the stats screen renders for one [CaptainPeriod].
class CaptainStats {
  const CaptainStats({
    required this.period,
    this.trips = 0,
    this.gross = 0,
    this.commission = 0,
    this.distanceKm = 0,
    this.acceptanceRate = 0,
    this.averageRating = 0,
    this.ratingCount = 0,
    this.hourlyTrips = const <int>[],
    this.recentRatings = const <RatingEntry>[],
  });

  final CaptainPeriod period;

  /// Completed trips inside the window.
  final int trips;

  /// Sum of `trips.final_price` — what the rider paid.
  final double gross;

  /// Sum of `trips.commission_amount` — what the platform kept.
  final double commission;

  final double distanceKm;

  /// Accepted offers ÷ all offers created in the window, 0..1.
  final double acceptanceRate;

  final double averageRating;
  final int ratingCount;

  /// 24 entries (index = local hour) counting completed trips by start hour.
  final List<int> hourlyTrips;

  final List<RatingEntry> recentRatings;

  double get net => _round2(gross - commission);

  double get acceptancePercent => _round2(acceptanceRate * 100);

  /// Average paid per trip, 0 when there are no trips.
  double get averageFare => trips == 0 ? 0 : _round2(gross / trips);

  /// Busiest hour of the window, or `null` when nothing ran yet.
  int? get peakHour {
    int? best;
    int bestCount = 0;
    for (int hour = 0; hour < hourlyTrips.length; hour++) {
      if (hourlyTrips[hour] > bestCount) {
        bestCount = hourlyTrips[hour];
        best = hour;
      }
    }
    return best;
  }

  /// Largest bucket, used to normalise the heatmap's opacity.
  int get maxHourly => hourlyTrips.isEmpty
      ? 0
      : hourlyTrips.reduce((int a, int b) => a > b ? a : b);

  bool get isEmpty => trips == 0 && ratingCount == 0 && gross == 0;

  static const CaptainStats empty = CaptainStats(period: CaptainPeriod.today);

  /// Builds the 24-bucket histogram from trip start times. Hours outside
  /// 0..23 are ignored rather than clamped, so a bad timestamp cannot inflate
  /// the busiest hour.
  static List<int> hourlyFrom(Iterable<DateTime?> starts) {
    final List<int> hours = List<int>.filled(24, 0);
    for (final DateTime? start in starts) {
      if (start == null) continue;
      final int hour = start.toLocal().hour;
      if (hour < 0 || hour > 23) continue;
      hours[hour]++;
    }
    return hours;
  }

  static double _round2(double value) => (value * 100).roundToDouble() / 100;
}

/// The one number an archive prints at its top: the caller's standing over the
/// newest [window] approved ratings — the same column the profile shows, so a
/// person never reads two different numbers for himself.
class RatingSummary {
  const RatingSummary({required this.rating, required this.count, required this.window});

  final double rating;
  final int count;
  final int window;

  factory RatingSummary.fromMap(Map<String, dynamic> map) => RatingSummary(
        rating: map['rating'] is num ? (map['rating'] as num).toDouble() : 5,
        count: map['ratings_count'] is num ? (map['ratings_count'] as num).toInt() : 0,
        window: map['window_trips'] is num ? (map['window_trips'] as num).toInt() : 100,
      );
}
