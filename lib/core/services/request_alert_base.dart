/// A loud alert that a request landed, on whatever the app is running on.
///
/// The captain's board already updates live while the app is open. This is the
/// other half: telling him, out loud, that something arrived while his eyes are
/// somewhere else.
abstract class RequestAlert {
  /// Ask for what it needs (browser permission, audio unlock). Safe to call
  /// more than once, and it must be called from a tap the first time on web:
  /// a browser will not let a page start sound without one.
  Future<void> prepare();

  /// One or more requests landed.
  Future<void> ring({required String title, required String body});

  /// How many requests are waiting, for the tab title. Zero clears it.
  Future<void> setBadge(int count);

  /// Whether the person is really told when the app is not the window in front
  /// of him. On web this is the browser's notification permission, and when it
  /// is false the app says so instead of promising a notification it cannot
  /// deliver.
  bool get canNotifyWhenHidden;

  /// Why he will not be notified while he is on another tab, in his language,
  /// or null when there is nothing to warn him about.
  String? get blockedReason;
}
