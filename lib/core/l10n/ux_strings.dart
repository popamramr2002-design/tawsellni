import 'package:material_ui/material_ui.dart';

/// Arabic/English copy for the rider-UX surfaces added in this package
/// (map-only location picker, phonebook picker, permission dialogs).
///
/// It is a plain lookup so the strings ship with the widget and need no
/// `flutter gen-l10n` round-trip; `context.l10n.t()` remains the source for the
/// rest of the app.
class UxStrings {
  const UxStrings._();

  static String of(BuildContext context, String key) {
    final String code = Localizations.localeOf(context).languageCode;
    final Map<String, String> table = code == 'en' ? _en : _ar;
    return table[key] ?? _ar[key] ?? key;
  }

  static const Map<String, String> _ar = <String, String>{
    'picker_title': 'اختر الموقع',
    'picker_search_hint': 'ابحث عن شارع أو مكان…',
    'picker_search_help': 'اكتب ٣ أحرف على الأقل — ستظهر الاقتراحات تلقائياً',
    'picker_no_results': 'لا نتائج — حرّك الخريطة لتحديد المكان بالدبوس',
    'picker_pin_hint': 'حرّك الخريطة لوضع الدبوس على موقعك بدقة',
    'picker_pin_ready': 'الموقع المحدد',
    'picker_confirm': 'تأكيد الموقع',
    'picker_my_location': 'موقعي الحالي',
    'picker_close': 'إغلاق',
    'picker_favorites': 'المفضلة',
    'picker_add_favorite': 'إضافة مكان',
    'picker_favorite_new': 'مكان جديد',
    'picker_favorite_name': 'اسم المكان',
    'picker_favorite_saved': 'تم حفظ المكان في المفضلة',
    'picker_save': 'حفظ',
    'picker_cancel': 'إلغاء',
    'picker_home': 'المنزل',
    'picker_work': 'العمل',
    'picker_searching': 'جارٍ البحث…',
    'picker_location_failed': 'تعذّر تحديد موقعك الآن. حرّك الخريطة وحدد المكان يدوياً.',
    'phonebook_title': 'جهات الاتصال',
    'phonebook_search': 'ابحث باسم أو رقم…',
    'phonebook_empty': 'لا توجد أرقام في دفتر الهاتف',
    'phonebook_permission_title': 'إذن جهات الاتصال',
    'phonebook_permission_message':
        'نحتاج الوصول إلى جهات الاتصال لاختيار رقم بسرعة. يمكنك إدخال الرقم يدوياً في أي وقت.',
    'phonebook_open_settings': 'فتح الإعدادات',
    'phonebook_retry': 'إعادة المحاولة',
    'phonebook_pick': 'اختيار من جهات الاتصال',
    'phonebook_manual': 'إدخال يدوي',
  };

  static const Map<String, String> _en = <String, String>{
    'picker_title': 'Choose a location',
    'picker_search_hint': 'Search a street or place…',
    'picker_search_help': 'Type at least 3 letters — suggestions appear automatically',
    'picker_no_results': 'No results — pan the map to place the pin',
    'picker_pin_hint': 'Pan the map to place the pin precisely',
    'picker_pin_ready': 'Selected location',
    'picker_confirm': 'Confirm location',
    'picker_my_location': 'My location',
    'picker_close': 'Close',
    'picker_favorites': 'Saved places',
    'picker_add_favorite': 'Add place',
    'picker_favorite_new': 'New place',
    'picker_favorite_name': 'Place name',
    'picker_favorite_saved': 'Saved to your places',
    'picker_save': 'Save',
    'picker_cancel': 'Cancel',
    'picker_home': 'Home',
    'picker_work': 'Work',
    'picker_searching': 'Searching…',
    'picker_location_failed': 'Could not get your location. Pan the map to pick it manually.',
    'phonebook_title': 'Contacts',
    'phonebook_search': 'Search by name or number…',
    'phonebook_empty': 'No phone numbers in the phonebook',
    'phonebook_permission_title': 'Contacts permission',
    'phonebook_permission_message':
        'We need access to your contacts to pick a number quickly. You can always type it instead.',
    'phonebook_open_settings': 'Open settings',
    'phonebook_retry': 'Try again',
    'phonebook_pick': 'Pick from contacts',
    'phonebook_manual': 'Enter manually',
  };
}
