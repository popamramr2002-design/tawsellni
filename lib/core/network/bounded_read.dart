/// A read that never answers must not become a screen that never says anything.
///
/// On the live storefront a `kitchen_cards` request was issued, the CORS
/// preflight answered 200, and the GET then never returned: no response, no
/// error, nothing. The screen stayed in its loading state forever, which on a
/// still image is indistinguishable from a blank page, and on a phone looks
/// exactly like a broken app. On a mobile network a request that never answers
/// is ordinary weather, so the fix belongs at the seam every screen read passes
/// through rather than in one screen.
library;

/// How long a screen read may take before it is a failure.
///
/// Long enough for a slow 3G round trip on a large response, short enough that
/// a customer is not left looking at a skeleton wondering whether the app died.
const Duration kScreenReadTimeout = Duration(seconds: 12);

/// Thrown when a read ran past [kScreenReadTimeout]. It is deliberately its own
/// type: a screen has to be able to tell "the answer was empty" from "the answer
/// never came", because those two deserve different words and only one of them
/// is worth retrying.
class ReadTimedOut implements Exception {
  const ReadTimedOut(this.operation);

  final String operation;

  @override
  String toString() => 'ReadTimedOut($operation)';
}

/// Runs [future] under a bounded wait. Anything slower than [timeout] throws
/// [ReadTimedOut] instead of hanging, so the caller's error branch can speak.
Future<T> boundedRead<T>(
  Future<T> future, {
  String operation = 'read',
  Duration timeout = kScreenReadTimeout,
}) =>
    future.timeout(
      timeout,
      onTimeout: () => throw ReadTimedOut(operation),
    );
