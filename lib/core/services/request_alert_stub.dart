import 'request_alert_base.dart';

/// Off web the operating system's notification comes from FCM
/// (`notification_service.dart`), so this half stays quiet: the in-app badge and
/// the sound are the app's own, and the OS banner is Firebase's job.
class _NativeRequestAlert implements RequestAlert {
  @override
  Future<void> prepare() async {}

  @override
  Future<void> ring({required String title, required String body}) async {}

  @override
  Future<void> setBadge(int count) async {}

  @override
  bool get canNotifyWhenHidden => true;

  @override
  String? get blockedReason => null;
}

RequestAlert createRequestAlert() => _NativeRequestAlert();
