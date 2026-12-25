import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeSubscribeException;

/// A realtime stream that survives its channel failing.
///
/// `SupabaseStreamBuilder` does two things at once: it reads the rows over
/// PostgREST, then subscribes to the channel. The rows arrive first; the join
/// comes second, and it authenticates with the session token the client held at
/// connect time. A token that expired while the app was closed is refused —
/// `JwtSignatureError` — even though the REST read just succeeded with a
/// refreshed one, and the builder answers that refusal with `addError` on a
/// stream that has already delivered.
///
/// A `FutureProvider` or `StreamProvider` watching that stream then throws away
/// the value it had and shows an error, so the screen blinks: data, then
/// nothing, under a sentence about the connection. That is what the owner saw on
/// the emergency contacts screen, and the same builder feeds every realtime list
/// in the app.
///
/// This keeps what is already on screen and keeps listening. The next event, or
/// the next open of the screen, catches up; a channel that cannot join is a
/// missing live update, not a failed read.
///
/// Only the channel's own failure is absorbed. A refused read — a dropped table,
/// a policy that says no, a socket that never opened — is a different fact and
/// still surfaces, because trading a blink for a silent stale screen is worse:
/// nobody notices a stale screen.
extension RealtimeResilience<T> on Stream<T> {
  Stream<T> keepOnChannelFailure({void Function(Object error)? onError}) {
    return handleError((Object error) {
      if (error is! RealtimeSubscribeException) {
        throw error;
      }
      onError?.call(error);
    });
  }
}
