import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../config/app_config.dart';

/// Egyptian pound formatting and Arabic date helpers.
class Money {
  const Money._();

  static final NumberFormat _plain = NumberFormat('#,##0.00', 'ar_EG');
  static final NumberFormat _compact = NumberFormat('#,##0', 'ar_EG');

  static String format(num value, {bool withCurrency = true, bool compact = false}) {
    final String text = (compact ? _compact : _plain).format(value);
    return withCurrency ? '$text ${AppConfig.currencySymbol}' : text;
  }

  static String label(num value) => '${_compact.format(value)} ${AppConfig.currencySymbol}';

  static num round(num value) => (value * 100).round() / 100;
}

class Dates {
  const Dates._();

  static final DateFormat _time = DateFormat('h:mm a', 'ar_EG');
  static final DateFormat _day = DateFormat('EEEE d MMMM', 'ar_EG');
  static final DateFormat _dayShort = DateFormat('d MMM', 'ar_EG');
  static final DateFormat _full = DateFormat('d MMM yyyy - h:mm a', 'ar_EG');

  static String time(DateTime value) => _time.format(value.toLocal());

  static String day(DateTime value) => _day.format(value.toLocal());

  static String dayShort(DateTime value) => _dayShort.format(value.toLocal());

  static String full(DateTime value) => _full.format(value.toLocal());

  /// Short scheduled label used by the home sheet and offer cards.
  static String dayTime(DateTime value) =>
      '${_day.format(value.toLocal())} ${_time.format(value.toLocal())}';

  static String relative(DateTime value) {
    final Duration diff = DateTime.now().difference(value);
    if (diff.inSeconds < 60) return 'الآن';
    if (diff.inMinutes < 60) return 'منذ ${diff.inMinutes} دقيقة';
    if (diff.inHours < 24) return 'منذ ${diff.inHours} ساعة';
    if (diff.inDays == 1) return 'أمس';
    if (diff.inDays < 7) return 'منذ ${diff.inDays} يوم';
    return dayShort(value);
  }

  static String eta(int minutes) {
    if (minutes < 1) return 'أقل من دقيقة';
    if (minutes < 60) return '$minutes دقيقة';
    final int hours = minutes ~/ 60;
    final int rest = minutes % 60;
    return rest == 0 ? '$hours ساعة' : '$hours ساعة و$rest دقيقة';
  }
}

class GeoMath {
  const GeoMath._();

  static const double _earthRadiusKm = 6371;

  /// Great-circle distance in kilometres, rounded to two decimals.
  static double haversineKm(double lat1, double lng1, double lat2, double lng2) {
    final double dLat = _rad(lat2 - lat1);
    final double dLng = _rad(lng2 - lng1);
    final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(lat1)) * math.cos(_rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return double.parse((_earthRadiusKm * c).toStringAsFixed(2));
  }

  /// Road distance approximation (1.3x straight line) used until Directions API answers.
  static double roadKm(double lat1, double lng1, double lat2, double lng2) {
    return double.parse((haversineKm(lat1, lng1, lat2, lng2) * 1.3).toStringAsFixed(2));
  }

  /// Average Cairo traffic: ~22 km/h.
  static double estimateMinutes(double distanceKm) {
    return double.parse(((distanceKm / 22) * 60).toStringAsFixed(0));
  }

  static bool coversEgypt(double lat, double lng) =>
      lat > 22 && lat < 32 && lng > 24 && lng < 36;

  static double _rad(double deg) => deg * math.pi / 180;
}

class PhoneUtils {
  const PhoneUtils._();

  /// Returns an E.164 number without the leading "+" (e.g. 201012345678) or null.
  static String? normalise(String input) {
    final String digits = input.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('20') && digits.length == 12) return digits;
    if (digits.startsWith('0') && digits.length == 11) return '20${digits.substring(1)}';
    if (digits.length == 10) return '20$digits';
    return null;
  }

  /// Formats a local 11-digit number for display: 0101 234 5678.
  static String pretty(String local) {
    final String digits = local.replaceAll(RegExp(r'[^0-9]'), '');
    final String local11 = digits.length == 12 ? '0${digits.substring(2)}' : digits;
    if (local11.length != 11) return local11;
    return '${local11.substring(0, 4)} ${local11.substring(4, 7)} ${local11.substring(7)}';
  }
}

extension NumFormatting on num {
  String get egp => Money.format(this);
}
