/// Shared shape of the realtime → polling fallback (DEBT-013).
///
/// Every live screen has two paths: the Supabase `.stream()` channel when
/// `realtime_enabled` is on, and a periodic re-query when it is off. The flag
/// only covers the *manual* switch. This helper covers the other failure: a
/// channel that is opened but errors (table missing from the
/// `supabase_realtime` publication, RLS denial on the replica, a dropped
/// websocket). Without it the screen keeps the last snapshot forever.
///
/// The handover happens once, and only after the realtime stream errors: values
/// that arrive normally are passed straight through, and a channel that simply
/// stays quiet is not mistaken for a broken one — that would poll every screen
/// on a backend where nothing is happening.
Stream<T> withPollFallback<T>(Stream<T> realtime, Stream<T> Function() poll) async* {
  bool failed = false;
  final Stream<T> guarded = realtime.handleError((Object error, StackTrace stack) {
    failed = true;
  });
  await for (final T value in guarded) {
    yield value;
  }
  if (failed) {
    yield* poll();
  }
}
