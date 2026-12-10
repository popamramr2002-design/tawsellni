import 'dart:async';

import '../../../core/services/payment_preference.dart';
import 'ride_providers.dart';

/// The booking controller the app starts with: **cash** is already chosen, and
/// every change the rider makes is remembered for the next booking.
///
/// It is installed once in `main.dart` through a `ProviderScope` override, so the
/// rest of the app (captain feed, tests, shipping) keeps the plain controller and
/// no screen needs its own payment bootstrap.
class RidePaymentBookingController extends RideBookingController {
  @override
  RideBookingState build() =>
      RideBookingState(paymentMethod: PaymentPreference.resolve(PaymentPreference.cached));

  @override
  void setPaymentMethod(String? code) {
    super.setPaymentMethod(code);
    final String? next = code?.trim();
    if (next == null || next.isEmpty) return;
    unawaited(PaymentPreference.save(next));
  }
}
