import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'request_alert_base.dart';

/// The browser's own notification, a beep, and the count in the tab title.
///
/// What it does: a captain whose tab is open gets a system notification (which
/// Chrome shows even when the window is behind another one), a sound, and a
/// number in the tab title. What it cannot do, and the app must not pretend
/// otherwise: wake a closed browser, or reach a phone whose browser is not
/// running. There is no web push subscription here (the project has no FCM web
/// config), so this is an open-tab alert, not a push.
class _WebRequestAlert implements RequestAlert {
  web.AudioContext? _audio;
  String? _blocked;
  bool _asked = false;

  static const String _denied = 'المتصفح رافض إشعارات عمهم، فهتسمع الصوت وتشوف '
      'الطلب في الشاشة بس، ومش هتشوف إشعار بره التاب. اسمح بالإشعارات من '
      'إعدادات الموقع في المتصفح واضغط «جرّب تاني».';

  @override
  bool get canNotifyWhenHidden => web.Notification.permission == 'granted';

  @override
  String? get blockedReason => _blocked;

  @override
  Future<void> prepare() async {
    _unlockAudio();
    try {
      if (web.Notification.permission == 'granted') {
        _blocked = null;
        return;
      }
      if (web.Notification.permission == 'denied') {
        _blocked = _denied;
        return;
      }
      if (_asked) return;
      _asked = true;
      final JSString answer = await web.Notification.requestPermission().toDart;
      _blocked = answer.toDart == 'granted' ? null : _denied;
    } catch (_) {
      // A browser that refuses the question outright (private mode, an embedded
      // webview) still gets the sound and the badge.
      _blocked = _denied;
    }
  }

  @override
  Future<void> ring({required String title, required String body}) async {
    _beep();
    if (web.Notification.permission != 'granted') return;
    try {
      web.Notification(
        title,
        web.NotificationOptions(body: body, tag: 'tawsellni-request'),
      );
    } catch (_) {
      // The sound already went; a refused banner is not worth failing over.
    }
  }

  @override
  Future<void> setBadge(int count) async {
    try {
      web.document.title = count > 0 ? '($count) عمهم' : 'عمهم';
    } catch (_) {
      // A document without a title is not a reason to break the board.
    }
  }

  /// A browser only starts sound after the person has touched the page, so the
  /// context is created and resumed on the first real tap, not at load.
  void _unlockAudio() {
    try {
      final web.AudioContext audio = _audio ??= web.AudioContext();
      if (audio.state == 'suspended') unawaited(audio.resume().toDart);
    } catch (_) {
      _audio = null;
    }
  }

  void _beep() {
    try {
      final web.AudioContext audio = _audio ??= web.AudioContext();
      if (audio.state == 'suspended') unawaited(audio.resume().toDart);
      final web.OscillatorNode tone = audio.createOscillator();
      final web.GainNode gain = audio.createGain();
      tone.type = 'sine';
      tone.frequency.value = 880;
      gain.gain.value = 0.25;
      tone.connect(gain);
      gain.connect(audio.destination);
      tone.start();
      tone.stop(audio.currentTime + 0.4);
    } catch (_) {
      // No audio context (a browser with sound locked down): the notification
      // and the badge still carry the alert.
    }
  }
}

RequestAlert createRequestAlert() => _WebRequestAlert();
