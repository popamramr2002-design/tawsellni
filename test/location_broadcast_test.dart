import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/core/realtime/location_broadcast.dart';

/// ADR-002 — the parts of the broadcast that can be tested without a socket: the
/// payload contract (a bad message must never move the car), the throttle that
/// keeps a chatty GPS from flooding the channel, and the readiness rule (nothing
/// is sent before the join is acknowledged).
void main() {
  group('LocationBroadcastPayload', () {
    test('round-trips lat/lng/heading through json', () {
      final LocationBroadcastPayload original = LocationBroadcastPayload(
        lat: 30.0444,
        lng: 31.2357,
        heading: 90,
        at: DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
      );
      final LocationBroadcastPayload? parsed =
          LocationBroadcastPayload.tryParse(original.toJson());
      expect(parsed, isNotNull);
      expect(parsed!.lat, 30.0444);
      expect(parsed.lng, 31.2357);
      expect(parsed.heading, 90);
      expect(parsed.at.millisecondsSinceEpoch, 1000);
    });

    test('rejects out-of-range, non-numeric and missing coordinates', () {
      expect(LocationBroadcastPayload.tryParse(<String, dynamic>{'lat': 91, 'lng': 31}), isNull);
      expect(LocationBroadcastPayload.tryParse(<String, dynamic>{'lat': 30, 'lng': -181}), isNull);
      expect(LocationBroadcastPayload.tryParse(<String, dynamic>{'lat': '30', 'lng': 31}), isNull);
      expect(LocationBroadcastPayload.tryParse(<String, dynamic>{'lat': double.nan, 'lng': 31}), isNull);
      expect(LocationBroadcastPayload.tryParse(<String, dynamic>{'lat': 30}), isNull);
      expect(LocationBroadcastPayload.tryParse('not a map'), isNull);
    });

    test('throttle allows one acquisition per interval and resets', () {
      DateTime now = DateTime.utc(2026, 1, 1, 12);
      final LocationThrottle throttle =
          LocationThrottle(minInterval: const Duration(seconds: 3), clock: () => now);
      expect(throttle.tryAcquire(), isTrue);
      now = now.add(const Duration(seconds: 1));
      expect(throttle.tryAcquire(), isFalse);
      now = now.add(const Duration(seconds: 2));
      expect(throttle.tryAcquire(), isTrue);
      throttle.reset();
      expect(throttle.tryAcquire(), isTrue);
    });
  });

  group('LocationBroadcast readiness', () {
    late _FakeChannel fake;
    late LocationBroadcast broadcast;
    late int opened;

    setUp(() {
      fake = _FakeChannel();
      opened = 0;
      broadcast = LocationBroadcast(
        _NeverUsedClient(),
        subscribeTimeout: const Duration(milliseconds: 50),
        channelFactory: (String topic) {
          opened++;
          return fake;
        },
      );
    });

    test('startBroadcasting returns false until the channel reports subscribed', () async {
      final Future<bool> started =
          broadcast.startBroadcasting('ride-1', const Stream<Map<String, dynamic>>.empty());
      await Future<void>.delayed(Duration.zero);
      expect(broadcast.isSubscribed, isFalse);
      expect(fake.sent, isEmpty);

      await broadcast.send(<String, dynamic>{'lat': 30, 'lng': 31});
      expect(fake.sent, isEmpty, reason: 'no send before the join is acknowledged');

      fake.emit(LocationChannelState.subscribed);
      expect(await started, isTrue);
      expect(broadcast.isSubscribed, isTrue);

      await broadcast.send(<String, dynamic>{'lat': 30, 'lng': 31});
      expect(fake.sent, hasLength(1));
      expect(fake.sent.single.$1, 'location');
      expect(fake.sent.single.$2['lat'], 30);
    });

    test('a channel error ends the wait with false and closes the channel', () async {
      final Future<bool> started =
          broadcast.startBroadcasting('ride-2', const Stream<Map<String, dynamic>>.empty());
      await Future<void>.delayed(Duration.zero);
      fake.emit(LocationChannelState.failed);
      expect(await started, isFalse);
      expect(broadcast.isSubscribed, isFalse);
      expect(fake.closed, isTrue);
    });

    test('a join that never arrives times out instead of hanging', () async {
      final bool started = await broadcast.startBroadcasting(
        'ride-3',
        const Stream<Map<String, dynamic>>.empty(),
      );
      expect(started, isFalse);
      expect(fake.sent, isEmpty);
    });

    test('restarting closes the previous channel', () async {
      final Future<bool> first =
          broadcast.startBroadcasting('ride-4', const Stream<Map<String, dynamic>>.empty());
      await Future<void>.delayed(Duration.zero);
      fake.emit(LocationChannelState.subscribed);
      expect(await first, isTrue);

      final Future<bool> second =
          broadcast.startBroadcasting('ride-5', const Stream<Map<String, dynamic>>.empty());
      await Future<void>.delayed(Duration.zero);
      expect(fake.closed, isTrue);
      fake.emit(LocationChannelState.subscribed);
      expect(await second, isTrue);
      expect(opened, 2);
    });

    test('a stopped broadcast no longer sends', () async {
      final Future<bool> started =
          broadcast.startBroadcasting('ride-6', const Stream<Map<String, dynamic>>.empty());
      await Future<void>.delayed(Duration.zero);
      fake.emit(LocationChannelState.subscribed);
      expect(await started, isTrue);

      await broadcast.stopBroadcasting();
      await broadcast.send(<String, dynamic>{'lat': 30, 'lng': 31});
      expect(fake.sent, isEmpty);
    });
  });
}

/// Only the constructor is used: every channel is supplied by the factory, so a
/// real client is never touched.
class _NeverUsedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('no socket in tests');
}

class _FakeChannel implements LocationChannel {
  final List<(String, Map<String, dynamic>)> sent = <(String, Map<String, dynamic>)>[];
  void Function(LocationChannelState)? _onState;
  bool closed = false;

  @override
  void listen(void Function(LocationChannelState state) onState) => _onState = onState;

  void emit(LocationChannelState state) => _onState?.call(state);

  @override
  Future<void> send(String event, Map<String, dynamic> payload) async {
    sent.add((event, payload));
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}
