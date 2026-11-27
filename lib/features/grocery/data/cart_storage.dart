import 'package:shared_preferences/shared_preferences.dart';

/// Where the grocery cart lives between launches.
///
/// SharedPreferences on a device, [MemoryCartStorage] in tests and in the
/// demo-on-a-temporary-device case (DEBT-016: the cart is per device, it is not
/// synced to the account).
abstract class CartStorage {
  Future<String?> read();

  Future<void> write(String raw);

  Future<void> clear();
}

class SharedPrefsCartStorage implements CartStorage {
  static const String key = 'grocery_cart_v1';

  @override
  Future<String?> read() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      return prefs.getString(key);
    } catch (_) {
      // A device where preferences are unavailable must not break checkout.
      return null;
    }
  }

  @override
  Future<void> write(String raw) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, raw);
    } catch (_) {
      // Best effort: losing persistence is better than failing the add-to-cart.
    }
  }

  @override
  Future<void> clear() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {
      // See write().
    }
  }
}

/// Test double that also lets a test simulate a cold start.
class MemoryCartStorage implements CartStorage {
  MemoryCartStorage([this._raw]);

  String? _raw;

  String? get raw => _raw;

  @override
  Future<String?> read() async => _raw;

  @override
  Future<void> write(String raw) async => _raw = raw;

  @override
  Future<void> clear() async => _raw = null;
}
