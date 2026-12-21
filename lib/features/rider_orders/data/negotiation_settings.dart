import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';

/// Whether a rider and a captain may negotiate a price, and how far each side
/// may move from the catalogue fare.
///
/// The three values are `app_settings` rows the dashboard writes (migration
/// 0072). They are a copy of the server's rules, never the rule itself: the
/// database clamps `requests.rider_price`, `offers.price` and
/// `trips.final_price` whatever the app sends. This class exists so the screens
/// can hide the price field and draw the allowed window.
class NegotiationSettings {
  const NegotiationSettings._();

  static const String enabledKey = 'negotiation_enabled';
  static const String minPercentKey = 'negotiation_min_percent';
  static const String maxPercentKey = 'negotiation_max_percent';

  static const bool enabledDefault = true;
  static const double minPercentDefault = 80;
  static const double maxPercentDefault = 120;

  static bool _enabled = enabledDefault;
  static double _minPercent = minPercentDefault;
  static double _maxPercent = maxPercentDefault;

  /// Whether the rider may move the fare and the captain may bid.
  static bool get enabled => _enabled;

  static double get minPercent => _minPercent;
  static double get maxPercent => _maxPercent;

  /// Lowest price the server will accept for a fare of [catalogue].
  static double minPriceFor(double catalogue) =>
      _round(catalogue * _minPercent / 100);

  /// Highest price the server will accept for a fare of [catalogue].
  static double maxPriceFor(double catalogue) =>
      _round(catalogue * _maxPercent / 100);

  /// [price] brought inside the window, so the amount charged and the amount
  /// the database stores are the same number. With negotiation off, or no price
  /// of the rider's own, the catalogue fare is the answer.
  static double clamp(double price, double catalogue) {
    if (catalogue <= 0) return price;
    if (!_enabled || price <= 0) return _round(catalogue);
    final double min = minPriceFor(catalogue);
    final double max = maxPriceFor(catalogue);
    if (price < min) return min;
    if (price > max) return max;
    return _round(price);
  }

  /// Re-reads the three rows; called at startup and on pull-to-refresh.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final List<dynamic> rows = await client
          .from('app_settings')
          .select('key, value')
          .inFilter('key', <String>[enabledKey, minPercentKey, maxPercentKey]);
      for (final dynamic raw in rows) {
        if (raw is! Map) continue;
        final String key = (raw['key'] ?? '').toString();
        final Object? value = raw['value'];
        if (key == enabledKey) {
          final bool? parsed = _asBool(value);
          if (parsed != null) _enabled = parsed;
        } else if (key == minPercentKey) {
          final double? parsed = _asDouble(value);
          if (parsed != null) _minPercent = parsed.clamp(10, 100).toDouble();
        } else if (key == maxPercentKey) {
          final double? parsed = _asDouble(value);
          if (parsed != null) _maxPercent = parsed.clamp(100, 500).toDouble();
        }
      }
      if (_maxPercent < _minPercent) _maxPercent = _minPercent;
    } catch (_) {
      // Offline, or a database that has not run 0072: keep the defaults
      // (negotiation on, 80–120%). The server still clamps.
    }
  }

  static bool? _asBool(Object? raw) {
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    if (raw is Map && raw['enabled'] is bool) return raw['enabled'] as bool;
    if (raw is String) {
      final String value = raw.trim().toLowerCase();
      if (value == 'true' || value == '1' || value == 'yes' || value == 'on') return true;
      if (value == 'false' || value == '0' || value == 'no' || value == 'off') return false;
    }
    return null;
  }

  static double? _asDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }

  static double _round(double value) => (value * 100).roundToDouble() / 100;

  /// Test-only override, so a widget test can prove the price field disappears
  /// when the admin switches negotiation off.
  @visibleForTesting
  static void debugOverride({bool? enabled, double? minPercent, double? maxPercent}) {
    if (enabled != null) _enabled = enabled;
    if (minPercent != null) _minPercent = minPercent;
    if (maxPercent != null) _maxPercent = maxPercent;
  }

  /// Test-only reset to the shipped defaults.
  @visibleForTesting
  static void debugReset() {
    _enabled = enabledDefault;
    _minPercent = minPercentDefault;
    _maxPercent = maxPercentDefault;
  }
}