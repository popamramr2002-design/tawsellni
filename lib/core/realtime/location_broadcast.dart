import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Captain position over Supabase Realtime **broadcast** (ADR-002).
///
/// `postgres_changes` is the wrong tool for a 3–5 second position stream: every
/// tick becomes a replication event that Postgres decodes, checks against RLS
/// and fans out, and `trip_locations` is one row per trip updated in place, so
/// the stream mostly re-sends the same row. Broadcast is fire-and-forget, never
/// touches a table and costs one websocket message per tick.
///
/// What stays on `postgres_changes`: the low-frequency ride events (accepted,
/// started, completed, cancelled) that must be durable and are already in the
/// tables. Broadcast is only the fast path for positions.
///
/// Failure is silent by design: if the channel is down the captain keeps writing
/// `trip_locations` through the repository, and the rider's screen still updates
/// on the slower path (see `watchRide`).
class LocationBroadcastPayload {
  const LocationBroadcastPayload({
    required this.lat,
    required this.lng,
    this.heading,
    required this.at,
  });

  final double lat;
  final double lng;
  final double? heading;
  final DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'lat': lat,
        'lng': lng,
        if (heading != null) 'heading': heading,
        'at': at.toUtc().millisecondsSinceEpoch,
      };

  /// Null for anything that is not a usable position — a malformed message must
  /// not put the car in the ocean.
  static LocationBroadcastPayload? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final double? lat = _coord(raw['lat'], 90);
    final double? lng = _coord(raw['lng'], 180);
    if (lat == null || lng == null) return null;
    final Object? headingRaw = raw['heading'];
    final double? heading = headingRaw is num ? headingRaw.toDouble() : null;
    final Object? atRaw = raw['at'];
    final DateTime at = atRaw is num
        ? DateTime.fromMillisecondsSinceEpoch(atRaw.toInt(), isUtc: true)
        : DateTime.tryParse('${atRaw ?? ''}')?.toUtc() ?? DateTime.now().toUtc();
    return LocationBroadcastPayload(lat: lat, lng: lng, heading: heading, at: at);
  }

  static double? _coord(Object? value, double limit) {
    if (value is! num || !value.isFinite) return null;
    final double v = value.toDouble();
    if (v < -limit || v > limit) return null;
    return v;
  }

  @override
  String toString() => 'LocationBroadcastPayload($lat, $lng)';
}

/// Rate gate shared by the sender and its tests. 3 seconds is below the
/// screen's 4-second tick but still absorbs a burst of GPS callbacks.
class LocationThrottle {
  LocationThrottle({
    this.minInterval = const Duration(seconds: 3),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration minInterval;
  final DateTime Function() _clock;
  DateTime? _last;

  /// True when a send may happen now, and records it. The state changes only
  /// when the caller actually has a channel to send on: a position dropped
  /// because the socket is not open must not consume the window.
  bool tryAcquire() {
    final DateTime now = _clock();
    final DateTime? last = _last;
    if (last != null && now.difference(last) < minInterval) return false;
    _last = now;
    return true;
  }

  void reset() => _last = null;
}

/// The slice of a realtime channel this file needs.
///
/// It exists so the readiness rule ("never send before the join is acknowledged")
/// is exercised by a unit test without a websocket: `LocationBroadcast` opens the
/// channel through a factory and tests pass a fake.
abstract class LocationChannel {
  void listen(void Function(LocationChannelState state) onState);
  Future<void> send(String event, Map<String, dynamic> payload);
  Future<void> close();
}

enum LocationChannelState { subscribed, failed, closed }

typedef LocationChannelFactory = LocationChannel Function(String topic);

/// Real channel: `subscribe` itself returns immediately, so the join verdict is
/// read from its status callback. `timedOut`, `channelError` and `closed` all
/// mean the fast path is unusable; the DB row remains the source of truth.
class SupabaseLocationChannel implements LocationChannel {
  SupabaseLocationChannel(this._client, this.topic);

  final SupabaseClient _client;
  final String topic;
  RealtimeChannel? _channel;

  @override
  void listen(void Function(LocationChannelState state) onState) {
    final RealtimeChannel channel =
        _client.channel(topic, opts: const RealtimeChannelConfig(self: false));
    _channel = channel;
    channel.subscribe((RealtimeSubscribeStatus status, Object? error) {
      switch (status) {
        case RealtimeSubscribeStatus.subscribed:
          onState(LocationChannelState.subscribed);
        case RealtimeSubscribeStatus.channelError:
        case RealtimeSubscribeStatus.timedOut:
          onState(LocationChannelState.failed);
        case RealtimeSubscribeStatus.closed:
          onState(LocationChannelState.closed);
      }
    });
  }

  @override
  Future<void> send(String event, Map<String, dynamic> payload) async {
    final RealtimeChannel? channel = _channel;
    if (channel == null) return;
    await channel.sendBroadcastMessage(event: event, payload: payload);
  }

  @override
  Future<void> close() async {
    final RealtimeChannel? channel = _channel;
    _channel = null;
    if (channel == null) return;
    try {
      await _client.removeChannel(channel);
    } catch (_) {
      // already gone
    }
  }
}

class LocationBroadcast {
  LocationBroadcast(
    this._client, {
    Duration minInterval = const Duration(seconds: 3),
    Duration subscribeTimeout = const Duration(seconds: 10),
    DateTime Function()? clock,
    LocationChannelFactory? channelFactory,
  })  : _throttle = LocationThrottle(minInterval: minInterval, clock: clock),
        _subscribeTimeout = subscribeTimeout,
        _openChannel = channelFactory ??
            ((String topic) => SupabaseLocationChannel(_client, topic));

  final SupabaseClient _client;
  final LocationThrottle _throttle;
  final Duration _subscribeTimeout;
  final LocationChannelFactory _openChannel;

  LocationChannel? _outbound;
  StreamSubscription<Map<String, dynamic>>? _positions;
  LocationChannelState _state = LocationChannelState.closed;

  /// Bumped on every start/stop so a late status callback from a channel that
  /// was already abandoned cannot mark the new one subscribed (or send on it).
  int _generation = 0;

  bool get isSubscribed => _state == LocationChannelState.subscribed;

  /// Opens `ride:<id>` and relays every throttled position once the join is
  /// acknowledged. Returns false when the channel could not be opened in
  /// [subscribeTimeout], so a caller can keep the DB path only.
  Future<bool> startBroadcasting(
    String rideId,
    Stream<Map<String, dynamic>> positions,
  ) async {
    await stopBroadcasting();
    final int generation = ++_generation;
    final LocationChannel channel = _openChannel('ride:$rideId');
    _outbound = channel;
    final Completer<bool> ready = Completer<bool>();

    channel.listen((LocationChannelState state) {
      if (generation != _generation) return;
      if (state == LocationChannelState.subscribed) {
        _state = LocationChannelState.subscribed;
        if (!ready.isCompleted) ready.complete(true);
      } else {
        _state = LocationChannelState.failed;
        if (!ready.isCompleted) ready.complete(false);
      }
    });

    final bool subscribed = await ready.future.timeout(
      _subscribeTimeout,
      onTimeout: () => false,
    );
    if (generation != _generation) return false;
    if (!subscribed) {
      await _close();
      return false;
    }

    _positions = positions.listen(
      (Map<String, dynamic> position) => unawaited(send(position)),
      // A broken positions stream must not leave an unhandled async error.
      onError: (Object _) {},
    );
    return true;
  }

  /// Sends one position if the channel is joined and the throttle allows it.
  /// Never throws.
  Future<void> send(Map<String, dynamic> position) async {
    final LocationChannel? channel = _outbound;
    if (_state != LocationChannelState.subscribed || channel == null) return;
    final LocationBroadcastPayload? payload =
        LocationBroadcastPayload.tryParse(position);
    if (payload == null) return;
    if (!_throttle.tryAcquire()) return;
    try {
      await channel.send('location', payload.toJson());
    } catch (_) {
      // best-effort: the DB row remains the source of truth
    }
  }

  /// Positions of one ride, for the rider's tracking screen. The channel is
  /// removed when the listener cancels, so a screen that closes leaves nothing
  /// open.
  Stream<LocationBroadcastPayload> subscribeToLocation(String rideId) {
    late final StreamController<LocationBroadcastPayload> controller;
    RealtimeChannel? channel;
    controller = StreamController<LocationBroadcastPayload>.broadcast(
      onListen: () {
        try {
          final RealtimeChannel opened =
              _client.channel('ride:$rideId', opts: const RealtimeChannelConfig(self: false));
          channel = opened;
          opened.onBroadcast(
            event: 'location',
            callback: (Map<String, dynamic> payload) {
              final LocationBroadcastPayload? parsed =
                  LocationBroadcastPayload.tryParse(payload);
              if (parsed != null && !controller.isClosed) controller.add(parsed);
            },
          );
          opened.subscribe((RealtimeSubscribeStatus status, Object? error) {
            if (status == RealtimeSubscribeStatus.channelError && !controller.isClosed) {
              controller.addError(StateError('location_channel_failed'));
            }
          });
        } catch (error, stack) {
          if (!controller.isClosed) controller.addError(error, stack);
        }
      },
      onCancel: () async {
        final RealtimeChannel? opened = channel;
        channel = null;
        if (opened != null) {
          try {
            await _client.removeChannel(opened);
          } catch (_) {
            // already gone
          }
        }
      },
    );
    return controller.stream;
  }

  Future<void> stopBroadcasting() async {
    _generation++;
    await _positions?.cancel();
    _positions = null;
    await _close();
  }

  Future<void> _close() async {
    _state = LocationChannelState.closed;
    _throttle.reset();
    final LocationChannel? channel = _outbound;
    _outbound = null;
    if (channel != null) {
      try {
        await channel.close();
      } catch (_) {
        // already gone
      }
    }
  }

  Future<void> dispose() async {
    await stopBroadcasting();
  }
}
