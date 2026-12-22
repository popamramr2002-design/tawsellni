import 'package:shared_preferences/shared_preferences.dart';

import '../../features/wallet/domain/payment_gateway.dart';
import '../config/feature_flags.dart';

/// The rider's preferred payment method, with **cash** as the shipped default.
///
/// Cash is preselected on the ride booking flow, the choice is remembered in
/// SharedPreferences, and every `createRide` / `createShipment` call reads
/// [resolve] so a draft that was never touched still books as cash instead of
/// failing validation.
class PaymentPreference {
  const PaymentPreference._();

  /// Code stored in Supabase / the drafts for «كاش (نقداً)».
  static const String cash = 'cash';

  static const String preferenceKey = 'user_preferred_payment_method';

  /// The remembered code, read synchronously after [load]. Defaults to cash so
  /// a booking started before storage answers still selects cash.
  static String _cached = cash;

  static String get cached => _cached;

  /// The stored preference, or [cash] on a first run (and on any storage error).
  /// Call once during startup so [cached] and the booking default agree.
  static Future<String> load() async {
    String value = cash;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? stored = prefs.getString(preferenceKey);
      if (stored != null && stored.trim().isNotEmpty) value = stored;
    } catch (_) {
      value = cash;
    }
    _cached = value;
    return value;
  }

  static Future<void> save(String code) async {
    final String value = resolve(code);
    _cached = value;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(preferenceKey, value);
    } catch (_) {
      // A failed preference write must never block a booking.
    }
  }

  /// The method a booking should use: the rider's pick, otherwise cash.
  static String resolve(String? selected) {
    final String? code = selected?.trim();
    if (code == null || code.isEmpty) return cash;
    if (!FeatureFlags.cardPaymentsEnabled &&
        PaymentMethodX.cardCodes.contains(code.toLowerCase())) {
      return cash;
    }
    return code;
  }
}
