import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

/// Codegen-free localisation (F11.2 — structure only).
///
/// The ARB files in `lib/l10n/` are the source of truth and are shipped as
/// assets; the delegate loads the matching file and hands out a plain map. This
/// keeps the build free of a `gen-l10n` step while still giving every screen the
/// same API as the generated class (`AppLocalizations.of(context).t('key')`).
/// Full translation of the existing Arabic strings is Part H (DEBT-038).
class AppLocalizations {
  const AppLocalizations(this.locale, this._values);

  final Locale locale;
  final Map<String, String> _values;

  static const Locale arabic = Locale('ar', 'EG');
  static const Locale english = Locale('en');

  static const List<Locale> supportedLocales = <Locale>[arabic, english];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      const AppLocalizations(arabic, _arabicFallback);

  String t(String key) => _values[key] ?? _arabicFallback[key] ?? key;

  static bool isArabic(Locale locale) => locale.languageCode == 'ar';

  static TextDirection directionOf(Locale locale) =>
      isArabic(locale) ? TextDirection.rtl : TextDirection.ltr;

  /// Strips `@key` metadata entries and keeps only real strings.
  static Map<String, String> parseArb(String raw) {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) return const <String, String>{};
    return <String, String>{
      for (final MapEntry<Object?, Object?> entry in decoded.entries)
        if (!'${entry.key}'.startsWith('@') && entry.value is String)
          '${entry.key}': entry.value! as String,
    };
  }

  static AppLocalizations fromMap(Locale locale, Map<String, String> values) =>
      AppLocalizations(locale, values);

  /// Used only if the asset cannot be read; the same keys as `app_ar.arb`.
  static const Map<String, String> _arabicFallback = <String, String>{
    'appName': 'توصّلني',
    'language': 'اللغة',
    'retry': 'إعادة المحاولة',
    'cancel': 'إلغاء',
    'confirm': 'تأكيد',
    'loading': 'جارٍ التحميل…',
    'offlineBanner': 'وضع محدود — نعرض آخر بيانات محفوظة',
    'errorGeneric': 'حدث خطأ غير متوقع',
    'sosSent': 'تم إرسال التنبيه',
    'sosFailed': 'تعذّر إرسال التنبيه — اتصل بالطوارئ 122',
    'femaleDriverRequired': 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
    'noFemaleDriversOnline': 'لا سائقات متاحات حاليًا — قد يطول الانتظار',
    'rideTracking': 'تتبع المشوار',
    'rideStatus': 'حالة الرحلة',
    'requestRide': 'اطلب رحلة',
    'settings': 'الإعدادات',
    'signOut': 'تسجيل الخروج',
    'more': 'المزيد',
  };
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'ar' || locale.languageCode == 'en';

  @override
  Future<AppLocalizations> load(Locale locale) async {
    final String code = locale.languageCode == 'en' ? 'en' : 'ar';
    try {
      final String raw = await rootBundle.loadString('lib/l10n/app_$code.arb');
      return AppLocalizations(locale, AppLocalizations.parseArb(raw));
    } catch (_) {
      // A missing asset must not block the boot: fall back to Arabic strings.
      return AppLocalizations(locale, const <String, String>{});
    }
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
