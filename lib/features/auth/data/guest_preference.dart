import 'package:shared_preferences/shared_preferences.dart';

/// The guest's own session, written down.
///
/// "Continue as guest" was a Riverpod `StateProvider` and nothing else, so the
/// flag lived exactly as long as the widget tree did: reload the tab and the
/// router saw `false`, sent her to the login screen, and asked her to sign up
/// again. On a phone that is every return to the tab, and it looked to the
/// customer like the app had thrown her out.
///
/// Same shape as [LocalePreference]: a static load at startup, then reads that
/// never touch storage again.
class GuestPreference {
  GuestPreference._();

  static const String _activeKey = 'guest_mode';
  static const String _nameKey = 'guest_name';
  static const String _phoneKey = 'guest_phone';

  static bool _active = false;
  static String _name = '';
  static String _phone = '';

  static bool get active => _active;
  static String get name => _name;
  static String get phone => _phone;

  static Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _active = prefs.getBool(_activeKey) ?? false;
      _name = prefs.getString(_nameKey) ?? '';
      _phone = prefs.getString(_phoneKey) ?? '';
    } catch (_) {
      // First run, or storage unavailable: no guest session, which is what the
      // app did before this existed.
    }
  }

  static Future<void> save({required String name, required String phone}) async {
    _active = true;
    _name = name;
    _phone = phone;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_activeKey, true);
      await prefs.setString(_nameKey, name);
      await prefs.setString(_phoneKey, phone);
    } catch (_) {
      // Best effort: the session still works for this visit.
    }
  }

  static Future<void> clear() async {
    _active = false;
    _name = '';
    _phone = '';
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_activeKey);
      await prefs.remove(_nameKey);
      await prefs.remove(_phoneKey);
    } catch (_) {
      // See save().
    }
  }
}
