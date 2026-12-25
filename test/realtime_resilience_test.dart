import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show RealtimeSubscribeException, RealtimeSubscribeStatus;
import 'package:tawsellni/core/network/realtime.dart';

/// The field bug, as a test.
///
/// `SupabaseStreamBuilder` delivers the rows first and joins the channel second.
/// A refused join — an access token that expired while the app was closed — is
/// reported as an error on a stream that has already delivered, and every
/// provider watching it threw away the data it had. The screen blinked and
/// blamed the connection.
///
/// What has to stay true: a channel failure never removes a value that has
/// already been delivered, the stream keeps listening, and the failure can still
/// be observed by whoever wants to log it.
void main() {
  test('a channel failure keeps the delivered value and keeps listening', () async {
    final StreamController<int> channel = StreamController<int>();
    final List<int> seen = <int>[];
    final List<Object> observed = <Object>[];

    final StreamSubscription<int> sub =
        channel.stream.keepOnChannelFailure(onError: observed.add).listen(seen.add);

    channel.add(1);
    await Future<void>.delayed(Duration.zero);

    // The join is refused, after the data.
    channel.addError(const RealtimeSubscribeException(
      RealtimeSubscribeStatus.channelError,
      'JwtSignatureError: Failed to validate JWT signature',
    ));
    await Future<void>.delayed(Duration.zero);

    expect(seen, <int>[1], reason: 'the value that arrived stays');
    expect(observed, hasLength(1), reason: 'the failure is still observable');

    channel.add(2);
    await Future<void>.delayed(Duration.zero);
    expect(seen, <int>[1, 2], reason: 'the stream is still listening');

    await sub.cancel();
    await channel.close();
  });

  test('a refused read still surfaces: only the channel is absorbed', () async {
    final StreamController<int> channel = StreamController<int>();
    final List<Object> observed = <Object>[];
    final List<Object> reachedListener = <Object>[];

    final StreamSubscription<int> sub = channel.stream
        .keepOnChannelFailure(onError: observed.add)
        .listen((int _) {}, onError: reachedListener.add);

    // Not the channel's failure: a dropped table or a policy that says no. The
    // screen must be told, because a silently stale screen is worse than a blink.
    channel.addError(StateError('PGRST205: could not find the table'));
    await Future<void>.delayed(Duration.zero);

    expect(observed, isEmpty, reason: 'the hook is for the channel failure only');
    expect(reachedListener, hasLength(1));
    expect(reachedListener.single, isA<StateError>());

    await sub.cancel();
    await channel.close();
  });

  test('an error before any data is swallowed too, and does not close the stream', () async {
    final StreamController<int> channel = StreamController<int>();
    final List<int> seen = <int>[];
    final StreamSubscription<int> sub = channel.stream.keepOnChannelFailure().listen(seen.add);

    channel.addError(
      const RealtimeSubscribeException(RealtimeSubscribeStatus.timedOut),
    );
    await Future<void>.delayed(Duration.zero);
    channel.add(7);
    await Future<void>.delayed(Duration.zero);

    expect(seen, <int>[7]);
    await sub.cancel();
    await channel.close();
  });
}
