import 'package:supabase_flutter/supabase_flutter.dart';

/// The one place a user-facing failure becomes a row in `client_errors`.
///
/// The owner's words: every error that appears on a screen should be recorded
/// so it can be reviewed and fixed later. The table, the RPC and the panel page
/// exist; this is the app's half.
///
/// Three rules, and they are the whole design:
///
///   * **It never throws.** A reporter that can fail turns one visible error
///     into a crash, so every call here is wrapped and its failure swallowed.
///   * **It sends five fields and nothing else** — screen, kind, target, code,
///     app version. No message body, no ids, no user text. The database also
///     scrubs digit runs, and this does not lean on that: the right amount to
///     send is nothing that could be a phone number in the first place.
///   * **One report per distinct failure per session.** These are called from
///     build paths, and a widget that rebuilds would otherwise post the same
///     row on every frame. The database collapses repeats with `occurrences`,
///     which is the right place to count them — not the client.
class ClientErrorLog {
  const ClientErrorLog._();

  /// The build the row came from. Bumped with the release, not per commit.
  static const String appVersion = '1.0.0';

  static final Set<String> _seen = <String>{};

  /// Records one failure. Safe to call from anywhere, including a build.
  static void record({
    required String screen,
    required String kind,
    String? target,
    String? code,
  }) {
    final String key = '$screen|$kind|$target|$code';
    if (!_seen.add(key)) return;
    // Deliberately not awaited: the caller is drawing a screen and must not
    // wait on a log write, and `unawaited` would still surface the future's
    // error to the zone, which is what `catch` below is for.
    _send(screen: screen, kind: kind, target: target, code: code);
  }

  static Future<void> _send({
    required String screen,
    required String kind,
    String? target,
    String? code,
  }) async {
    try {
      final SupabaseClient client = Supabase.instance.client;
      await client.rpc('log_client_error', params: <String, dynamic>{
        'p_screen': screen,
        'p_kind': kind,
        'p_target': target,
        'p_code': code,
        'p_app_version': appVersion,
      });
    } catch (_) {
      // A reporter that fails is not the user's problem, and not a second error
      // to report.
    }
  }

  /// For tests: forget what this session has already sent.
  static void resetForTest() => _seen.clear();
}
