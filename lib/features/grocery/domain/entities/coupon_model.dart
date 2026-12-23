import '../../../../core/format/numbers.dart';

/// A promo code as the client is allowed to see it.
///
/// The real project decides everything about a code in `validate_promo`
/// (expiry, minimum order, `applicable_to`, `usage_limit`), so a coupon that
/// came back from the backend is a *quote*: [Coupon.quoted] carries the exact
/// amount the server allowed for one subtotal. The catalogue fields
/// ([percentOff] / [amountOff] / [minSubtotal]) are only used by the demo
/// repository, which answers from [localPromoCodes] offline.
class Coupon {
  const Coupon({
    required this.code,
    this.percentOff = 0,
    this.amountOff = 0,
    this.minSubtotal = 0,
    this.active = true,
  });

  /// A server-computed discount: a fixed amount for the subtotal that was
  /// quoted, so [discountFor] returns it (clamped) without recomputing rules
  /// the client does not know about.
  const Coupon.quoted({required this.code, required double discount})
      : percentOff = 0,
        amountOff = discount,
        minSubtotal = 0,
        active = true;

  final String code;

  /// Percentage taken off the subtotal (0–100).
  final double percentOff;

  /// Flat amount taken off after [percentOff] is applied.
  final double amountOff;

  /// Minimum subtotal required before the code unlocks.
  final double minSubtotal;

  final bool active;

  /// Discount for [subtotal], clamped so the cart can never go negative.
  double discountFor(double subtotal) {
    if (!active || subtotal < minSubtotal) return 0;
    final double percent = subtotal * (percentOff.clamp(0, 100) / 100);
    return (percent + amountOff).clamp(0, subtotal).toDouble();
  }

  /// `null` when the code can be applied, otherwise the Arabic reason.
  String? rejection(double subtotal) {
    if (!active) return 'هذا الكود غير مفعّل';
    if (subtotal < minSubtotal) {
      return 'الكود يعمل للطلبات من ${Numbers.money(minSubtotal, compact: true)}';
    }
    return null;
  }
}

/// The demo catalogue: what `DemoGroceryRepository` answers from when there is
/// no project. The real repository never reads it (DEBT-017 closed) — it calls
/// `validate_promo` so admin-created codes, expiry and usage limits all apply.
const List<Coupon> localPromoCodes = <Coupon>[
  Coupon(code: 'TAWSEL10', percentOff: 10, minSubtotal: 100),
  Coupon(code: 'SAVE25', amountOff: 25, minSubtotal: 150),
  Coupon(code: 'WELCOME15', amountOff: 15, minSubtotal: 50),
];
