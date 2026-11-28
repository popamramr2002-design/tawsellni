import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_localizations.dart';

/// Device-local language choice. No account row: a rider who switches to English
/// on a shared phone should not change the account's language for everyone.
class LocalePreference {
  LocalePreference._();

  static const String _key = 'app_locale';
  static const String _numeralsKey = 'app_arabic_numerals';
  static Locale _current = AppLocalizations.arabic;

  static Locale get current => _current;

  static Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? code = prefs.getString(_key);
      if (code == 'en') _current = AppLocalizations.english;
      if (code == 'ar') _current = AppLocalizations.arabic;
      ArabicNumerals.enabled = prefs.getBool(_numeralsKey) ?? false;
    } catch (_) {
      // first run / storage unavailable: keep Arabic
    }
  }

  static Future<void> save(Locale locale) async {
    _current = locale;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, locale.languageCode);
    } catch (_) {
      // best-effort; the in-memory value already changed
    }
  }

  static Future<void> saveArabicNumerals(bool enabled) async {
    ArabicNumerals.enabled = enabled;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_numeralsKey, enabled);
    } catch (_) {
      // best-effort; the in-memory value already changed
    }
  }
}

final StateProvider<Locale> localeProvider =
    StateProvider<Locale>((ref) => LocalePreference.current);

/// Arabic-Indic digits (`٠١٢٣`) on/off. Off by default: prices and phone numbers
/// are easier to copy in Latin digits, and the switch is in `/more`.
final StateProvider<bool> arabicNumeralsProvider =
    StateProvider<bool>((ref) => ArabicNumerals.enabled);

/// The one import a screen needs: `context.l10n.t('key')`.
extension L10nX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
