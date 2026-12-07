import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;

/// Runs [onResume] every time the app comes back to the foreground.
///
/// The permission prompts (contacts and location) use it so a rider who grants
/// the permission in the system Settings app sees the flow continue the moment
/// they return, instead of staying on a stale «مرفوض» message forever.
///
/// `WidgetsBindingObserver` is extended (not mixed in) so the class works on
/// every Flutter version the app supports.
class ResumeListener extends WidgetsBindingObserver {
  ResumeListener({required this.onResume});

  final void Function()? onResume;

  bool _attached = false;

  /// Registers the listener with the binding. Safe to call twice.
  ResumeListener attach() {
    if (!_attached) {
      WidgetsBinding.instance.addObserver(this);
      _attached = true;
    }
    return this;
  }

  /// Removes the listener. Always called from `dispose` / `finally`.
  void detach() {
    if (_attached) {
      WidgetsBinding.instance.removeObserver(this);
      _attached = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume?.call();
  }
}
