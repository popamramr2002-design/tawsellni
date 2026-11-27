/// One open SOS alert per ride (F0.3 / DEBT-031).
///
/// `triggerSos` sets `requests.sos_triggered_at` and then creates an
/// `emergency_alerts` row. Pressing the button twice within one ride must not
/// put two rows in the admin queue, so the repository asks this policy — fed by
/// the "is there already an open alert" query — before inserting.
///
/// It is a separate object so the rule is unit-testable without a Supabase
/// client; the live query and the real insert remain an E2E step (Part G).
class SosAlertPolicy {
  SosAlertPolicy({required this.hasOpenAlert});

  /// Result of the repository's `status = 'open'` lookup.
  final bool hasOpenAlert;

  bool get shouldCreateAlert => !hasOpenAlert;

  /// The alert row the repository would insert, or null when one is open.
  Map<String, dynamic>? plan({
    required String userId,
    required String rideId,
  }) {
    if (!shouldCreateAlert) return null;
    return <String, dynamic>{
      'user_id': userId,
      'request_id': rideId,
      'kind': 'sos',
      'status': 'open',
    };
  }
}
