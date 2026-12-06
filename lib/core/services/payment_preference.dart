import 'package:shared_preferences/shared_preferences.dart';

/// The rider's preferred payment method, with **cash** as the shipped default.
///
/// Cash is preselected on both the ride and the shipping booking screens, and
/// every `createRide` / `createShipment` call reads [resolve] so a draft that
/// was never touched still books as cash instead of failing validation.
class PaymentPreference {
  const PaymentPreference._();

  /// Code stored in Supabase / the drafts for «كاش (نقداً)».
  static const String cash = 'cash';

  static const String preferenceKey = 'user_preferred_payment_method';

  /// The stored preference, or [cash] on a first run (and on any storage error).
  static Future<String> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? stored = prefs.getString(preferenceKey);
      if (stored == null || stored.trim().isEmpty) return cash;
      return stored;
    } catch (_) {
      return cash;
    }
  }

  static Future<void> save(String code) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(preferenceKey, code);
    } catch (_) {
      // A failed preference write must never block a booking.
    }
  }

  /// The method a booking should use: the rider's pick, otherwise cash.
  static String resolve(String? selected) {
    final String? code = selected?.trim();
    return (code == null || code.isEmpty) ? cash : code;
  }
}
