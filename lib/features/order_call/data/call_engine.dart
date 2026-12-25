import 'dart:async';
import 'dart:convert';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'call_signaling.dart';

/// Where a call is, as the screen has to show it.
enum CallPhase {
  /// Nothing in progress.
  idle,

  /// The other side has not picked up yet.
  ringing,

  /// Both sides are in, and the media path is still being built.
  connecting,

  /// Audio is flowing.
  connected,

  /// It could not connect, or the microphone was refused. The screen says so
  /// and offers the chat: a call that never connects and never says so is the
  /// worst outcome, and on a mobile network it is the likeliest one.
  failed,

  /// Over, one way or another.
  ended,
}

/// The audio half of a call, behind an interface so the screen can be tested
/// without a microphone and demo mode can run with no media at all.
abstract class CallEngine {
  /// Fires on every change of [CallPhase].
  Stream<CallPhase> get phases;

  CallPhase get phase;

  /// Why it failed, as an ARB key the screen resolves: the data layer does not
  /// own copy, and a sentence written here is a second place to translate it.
  String? get failureKey;

  /// The caller: offer to the other side as soon as they pick up.
  Future<void> startCaller(String callId, String myUserId);

  /// The callee: answer the offer that is already waiting.
  Future<void> startCallee(String callId, String myUserId);

  /// The server says the call is answered. From here the two phones have to
  /// find each other and build the media path.
  Future<void> beginMedia();

  Future<void> hangUp();

  Future<void> dispose();
}

/// A real call: one peer connection, the microphone, and three signals.
///
/// Free STUN only. Two phones behind the same mobile carrier NAT can fail to
/// find each other with STUN alone; that is what the failure phase is for, and
/// a TURN relay is a cost the owner has not agreed to.
class WebRtcCallEngine implements CallEngine {
  WebRtcCallEngine({required this.signaling, RTCVideoRenderer? renderer})
      : _renderer = renderer;

  static const List<Map<String, String>> _iceServers = <Map<String, String>>[
    <String, String>{'urls': 'stun:stun.l.google.com:19302'},
    <String, String>{'urls': 'stun:stun1.l.google.com:19302'},
  ];

  final CallSignaling signaling;

  RTCVideoRenderer? _renderer;
  RTCPeerConnection? _pc;
  MediaStream? _local;
  StreamSubscription<CallSignal>? _signals;
  final StreamController<CallPhase> _phases = StreamController<CallPhase>.broadcast();

  CallPhase _phase = CallPhase.idle;
  String? _failureKey;
  String _callId = '';
  String _myUserId = '';
  bool _isCaller = false;
  Timer? _connectTimeout;
  bool _rendererReady = false;

  @override
  Stream<CallPhase> get phases => _phases.stream;

  @override
  CallPhase get phase => _phase;

  @override
  String? get failureKey => _failureKey;

  /// The sink the other side's audio plays through. On the web a video element
  /// carries audio too; on a phone the renderer is the sink.
  RTCVideoRenderer? get renderer => _renderer;

  void _set(CallPhase phase, {String? failureKey}) {
    _phase = phase;
    if (failureKey != null) _failureKey = failureKey;
    if (!_phases.isClosed) _phases.add(phase);
  }

  @override
  Future<void> startCaller(String callId, String myUserId) async {
    _callId = callId;
    _myUserId = myUserId;
    _isCaller = true;
    _set(CallPhase.ringing);
  }

  @override
  Future<void> startCallee(String callId, String myUserId) async {
    _callId = callId;
    _myUserId = myUserId;
    _isCaller = false;
    // The offer may already be waiting: the caller sends it the moment the call
    // is answered, and this side subscribes a moment later. `watch` replays what
    // is already in the table for exactly that reason.
    await _listen();
    _set(CallPhase.connecting);
  }

  @override
  Future<void> beginMedia() async {
    if (_pc != null) return;
    _set(CallPhase.connecting);
    await _listen();
    try {
      await _openPeer();
    } catch (_) {
      _fail('callFailureMedia');
      return;
    }
    // A call that never connects must not ring for ever in silence.
    _connectTimeout?.cancel();
    _connectTimeout = Timer(const Duration(seconds: 25), () {
      if (_phase != CallPhase.connected) {
        _fail('callFailureNetwork');
      }
    });
    if (_isCaller) {
      await _sendOffer();
    }
  }

  Future<void> _listen() async {
    _signals ??= signaling.watch(_callId).listen(_onSignal);
  }

  Future<void> _openPeer() async {
    final RTCVideoRenderer? renderer = _renderer;
    if (renderer != null && !_rendererReady) {
      await renderer.initialize();
      _rendererReady = true;
    }
    final RTCPeerConnection pc = await createPeerConnection(<String, dynamic>{
      'iceServers': _iceServers,
    });
    _pc = pc;

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      unawaited(signaling.send(
        callId: _callId,
        fromUser: _myUserId,
        kind: 'candidate',
        payload: jsonEncode(candidate.toMap()),
      ));
    };
    pc.onTrack = (RTCTrackEvent event) {
      if (renderer != null && event.streams.isNotEmpty) {
        renderer.srcObject = event.streams.first;
      }
    };
    pc.onConnectionState = (RTCPeerConnectionState state) {
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _connectTimeout?.cancel();
          _set(CallPhase.connected);
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _fail('callFailureNetwork');
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          // Not a failure yet: a tunnel or a lift drops the path and brings it
          // back. The timeout above decides, not this.
          break;
        default:
          break;
      }
    };

    // A browser will not hand over a microphone without a gesture, and this is
    // called from one: the press that started or answered the call.
    _local = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
      'audio': true,
      'video': false,
    });
    for (final MediaStreamTrack track in _local!.getAudioTracks()) {
      await pc.addTrack(track, _local!);
    }
  }

  Future<void> _sendOffer() async {
    final RTCPeerConnection? pc = _pc;
    if (pc == null) return;
    final RTCSessionDescription offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await signaling.send(
      callId: _callId,
      fromUser: _myUserId,
      kind: 'offer',
      payload: jsonEncode(offer.toMap()),
    );
  }

  Future<void> _onSignal(CallSignal signal) async {
    if (signal.fromUser == _myUserId) return;
    final RTCPeerConnection? pc = _pc;
    if (pc == null) return;
    final Map<String, dynamic> json =
        jsonDecode(signal.payload) as Map<String, dynamic>;
    switch (signal.kind) {
      case 'offer':
        await pc.setRemoteDescription(
          RTCSessionDescription(json['sdp'] as String?, json['type'] as String?),
        );
        final RTCSessionDescription answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        await signaling.send(
          callId: _callId,
          fromUser: _myUserId,
          kind: 'answer',
          payload: jsonEncode(answer.toMap()),
        );
      case 'answer':
        await pc.setRemoteDescription(
          RTCSessionDescription(json['sdp'] as String?, json['type'] as String?),
        );
      case 'candidate':
        await pc.addCandidate(RTCIceCandidate(
          json['candidate'] as String?,
          json['sdpMid'] as String?,
          (json['sdpMLineIndex'] as num?)?.toInt(),
        ));
      default:
        break;
    }
  }

  void _fail(String key) {
    _connectTimeout?.cancel();
    _set(CallPhase.failed, failureKey: key);
  }

  @override
  Future<void> hangUp() async {
    _connectTimeout?.cancel();
    await _teardown();
    _set(CallPhase.ended);
  }

  Future<void> _teardown() async {
    await _signals?.cancel();
    _signals = null;
    for (final MediaStreamTrack track in _local?.getTracks() ?? <MediaStreamTrack>[]) {
      await track.stop();
    }
    await _local?.dispose();
    _local = null;
    await _pc?.close();
    _pc = null;
  }

  @override
  Future<void> dispose() async {
    await _teardown();
    await _phases.close();
    final RTCVideoRenderer? renderer = _renderer;
    _renderer = null;
    if (renderer != null && _rendererReady) {
      await renderer.dispose();
    }
  }
}

/// Demo mode, and the tests: the phases without a microphone.
///
/// It walks the same states as the real engine so a screen test can drive a
/// ringing, connected and failed call without a device that has a mic.
class DemoCallEngine implements CallEngine {
  DemoCallEngine({this.failWith});

  /// When set, the call fails with this ARB key instead of connecting.
  final String? failWith;

  final StreamController<CallPhase> _phases = StreamController<CallPhase>.broadcast();
  CallPhase _phase = CallPhase.idle;

  @override
  Stream<CallPhase> get phases => _phases.stream;

  @override
  CallPhase get phase => _phase;

  @override
  String? get failureKey => failWith;

  void _set(CallPhase phase) {
    _phase = phase;
    if (!_phases.isClosed) _phases.add(phase);
  }

  @override
  Future<void> startCaller(String callId, String myUserId) async =>
      _set(failWith == null ? CallPhase.ringing : CallPhase.failed);

  @override
  Future<void> startCallee(String callId, String myUserId) async => _set(CallPhase.connecting);

  @override
  Future<void> beginMedia() async => _set(failWith == null ? CallPhase.connected : CallPhase.failed);

  @override
  Future<void> hangUp() async => _set(CallPhase.ended);

  @override
  Future<void> dispose() async {
    await _phases.close();
  }
}
