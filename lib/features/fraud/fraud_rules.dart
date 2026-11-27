/// First-pass fraud rules (F13). Pure functions, no I/O: the Edge Function
/// `fraud-check` loads the counts, calls [FraudRules.evaluateAll] and writes the
/// resulting signals to `public.fraud_alerts`.
///
/// Thresholds are product decisions written down once, not numbers scattered
/// through the dashboard. Each rule says its own severity so the queue can sort
/// without knowing the rule names.
enum FraudSeverity { info, warning, critical }

class FraudSignal {
  const FraudSignal({
    required this.rule,
    required this.severity,
    required this.details,
  });

  final String rule;
  final FraudSeverity severity;
  final Map<String, Object?> details;

  @override
  String toString() => '${severity.name}:$rule $details';
}

/// Everything the rules need about one user in one window. Null counts mean
/// "not measured", and a rule never fires on missing data.
class FraudSnapshot {
  const FraudSnapshot({
    this.ridesLastHour,
    this.accountsOnSameIp,
    this.cancelledTrips,
    this.totalTrips,
    this.rating,
    this.ratedTrips,
    this.failedPaymentsLastHour,
  });

  final int? ridesLastHour;
  final int? accountsOnSameIp;
  final int? cancelledTrips;
  final int? totalTrips;
  final double? rating;
  final int? ratedTrips;
  final int? failedPaymentsLastHour;
}

class FraudRules {
  FraudRules._();

  static const int ridesPerHourLimit = 10;
  static const int accountsPerIpLimit = 5;
  static const double cancellationRateLimit = 0.30;
  static const double lowRating = 3.5;
  static const int lowRatingMinTrips = 10;
  static const int failedPaymentsLimit = 3;

  static List<FraudSignal> evaluateAll(FraudSnapshot snapshot) => <FraudSignal>[
        ...evaluateRideVelocity(snapshot.ridesLastHour),
        ...evaluateSharedIp(snapshot.accountsOnSameIp),
        ...evaluateCancellationRate(
          cancelled: snapshot.cancelledTrips,
          total: snapshot.totalTrips,
        ),
        ...evaluateRating(rating: snapshot.rating, ratedTrips: snapshot.ratedTrips),
        ...evaluateFailedPayments(snapshot.failedPaymentsLastHour),
      ];

  static List<FraudSignal> evaluateRideVelocity(int? ridesLastHour) {
    if (ridesLastHour == null || ridesLastHour <= ridesPerHourLimit) {
      return const <FraudSignal>[];
    }
    return <FraudSignal>[
      FraudSignal(
        rule: 'ride_velocity',
        severity: FraudSeverity.warning,
        details: <String, Object?>{'rides_last_hour': ridesLastHour, 'limit': ridesPerHourLimit},
      ),
    ];
  }

  static List<FraudSignal> evaluateSharedIp(int? accountsOnSameIp) {
    if (accountsOnSameIp == null || accountsOnSameIp < accountsPerIpLimit) {
      return const <FraudSignal>[];
    }
    return <FraudSignal>[
      FraudSignal(
        rule: 'shared_ip',
        severity: FraudSeverity.critical,
        details: <String, Object?>{
          'accounts_on_ip': accountsOnSameIp,
          'limit': accountsPerIpLimit,
        },
      ),
    ];
  }

  static List<FraudSignal> evaluateCancellationRate({int? cancelled, int? total}) {
    if (cancelled == null || total == null || total < 5) return const <FraudSignal>[];
    final double rate = cancelled / total;
    if (rate <= cancellationRateLimit) return const <FraudSignal>[];
    return <FraudSignal>[
      FraudSignal(
        rule: 'captain_cancel_rate',
        severity: FraudSeverity.warning,
        details: <String, Object?>{
          'cancelled': cancelled,
          'total': total,
          'rate': double.parse(rate.toStringAsFixed(3)),
          'limit': cancellationRateLimit,
        },
      ),
    ];
  }

  static List<FraudSignal> evaluateRating({double? rating, int? ratedTrips}) {
    if (rating == null || ratedTrips == null || ratedTrips < lowRatingMinTrips) {
      return const <FraudSignal>[];
    }
    if (rating >= lowRating) return const <FraudSignal>[];
    return <FraudSignal>[
      FraudSignal(
        rule: 'low_rating',
        severity: FraudSeverity.warning,
        details: <String, Object?>{'rating': rating, 'rated_trips': ratedTrips, 'limit': lowRating},
      ),
    ];
  }

  static List<FraudSignal> evaluateFailedPayments(int? failedLastHour) {
    if (failedLastHour == null || failedLastHour <= failedPaymentsLimit) {
      return const <FraudSignal>[];
    }
    return <FraudSignal>[
      FraudSignal(
        rule: 'failed_payments',
        severity: FraudSeverity.critical,
        details: <String, Object?>{
          'failed_last_hour': failedLastHour,
          'limit': failedPaymentsLimit,
          'action': 'block_payments_5m',
        },
      ),
    ];
  }
}
