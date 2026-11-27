// F13 — the same five rules as `lib/features/fraud/fraud_rules.dart`.
//
// TypeScript and Dart cannot share a module, so the thresholds live in both
// places and both have tests that pin them. The Edge Function loads counts and
// evaluates; `fraud_alerts` (0045) stores one open row per (user, rule).

export type FraudSeverity = 'info' | 'warning' | 'critical';

export interface FraudSignal {
  rule: string;
  severity: FraudSeverity;
  details: Record<string, unknown>;
}

export interface FraudSnapshot {
  ridesLastHour?: number | null;
  accountsOnSameIp?: number | null;
  cancelledTrips?: number | null;
  totalTrips?: number | null;
  rating?: number | null;
  ratedTrips?: number | null;
  failedPaymentsLastHour?: number | null;
}

export const FRAUD_LIMITS = {
  ridesPerHour: 10,
  accountsPerIp: 5,
  cancellationRate: 0.3,
  lowRating: 3.5,
  lowRatingMinTrips: 10,
  failedPayments: 3,
} as const;

export function evaluateRideVelocity(value?: number | null): FraudSignal[] {
  if (value == null || value <= FRAUD_LIMITS.ridesPerHour) return [];
  return [{
    rule: 'ride_velocity',
    severity: 'warning',
    details: { rides_last_hour: value, limit: FRAUD_LIMITS.ridesPerHour },
  }];
}

export function evaluateSharedIp(value?: number | null): FraudSignal[] {
  if (value == null || value < FRAUD_LIMITS.accountsPerIp) return [];
  return [{
    rule: 'shared_ip',
    severity: 'critical',
    details: { accounts_on_ip: value, limit: FRAUD_LIMITS.accountsPerIp },
  }];
}

export function evaluateCancellationRate(
  cancelled?: number | null,
  total?: number | null,
): FraudSignal[] {
  if (cancelled == null || total == null || total < 5) return [];
  const rate = cancelled / total;
  if (rate <= FRAUD_LIMITS.cancellationRate) return [];
  return [{
    rule: 'captain_cancel_rate',
    severity: 'warning',
    details: { cancelled, total, rate: Number(rate.toFixed(3)), limit: FRAUD_LIMITS.cancellationRate },
  }];
}

export function evaluateRating(rating?: number | null, ratedTrips?: number | null): FraudSignal[] {
  if (rating == null || ratedTrips == null || ratedTrips < FRAUD_LIMITS.lowRatingMinTrips) return [];
  if (rating >= FRAUD_LIMITS.lowRating) return [];
  return [{
    rule: 'low_rating',
    severity: 'warning',
    details: { rating, rated_trips: ratedTrips, limit: FRAUD_LIMITS.lowRating },
  }];
}

export function evaluateFailedPayments(value?: number | null): FraudSignal[] {
  if (value == null || value <= FRAUD_LIMITS.failedPayments) return [];
  return [{
    rule: 'failed_payments',
    severity: 'critical',
    details: {
      failed_last_hour: value,
      limit: FRAUD_LIMITS.failedPayments,
      action: 'block_payments_5m',
    },
  }];
}

export function evaluateAll(snapshot: FraudSnapshot): FraudSignal[] {
  return [
    ...evaluateRideVelocity(snapshot.ridesLastHour),
    ...evaluateSharedIp(snapshot.accountsOnSameIp),
    ...evaluateCancellationRate(snapshot.cancelledTrips, snapshot.totalTrips),
    ...evaluateRating(snapshot.rating, snapshot.ratedTrips),
    ...evaluateFailedPayments(snapshot.failedPaymentsLastHour),
  ];
}
