/// A promo code as the client is allowed to see it.
///
/// Step 8 validates locally (DEBT-017): [localPromoCodes] is the single list the
/// demo and the Supabase repository both answer from, so checkout behaves
/// identically in both modes and no network round-trip can fail a purchase.
class Coupon {
  const Coupon({
    required this.code,
    this.percentOff = 0,
    this.amountOff = 0,
    this.minSubtotal = 0,
    this.active = true,
  });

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
      return 'الكود يعمل للطلبات من ${minSubtotal.toStringAsFixed(0)} ج.م';
    }
    return null;
  }
}

/// The promo catalogue both repositories answer from (DEBT-017). Kept in the
/// domain layer so the real repository never has to import the demo one.
const List<Coupon> localPromoCodes = <Coupon>[
  Coupon(code: 'TAWSEL10', percentOff: 10, minSubtotal: 100),
  Coupon(code: 'SAVE25', amountOff: 25, minSubtotal: 150),
  Coupon(code: 'WELCOME15', amountOff: 15, minSubtotal: 50),
];
