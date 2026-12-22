import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../wallet/domain/entities/wallet_models.dart';
import '../../wallet/domain/payment_gateway.dart';
import '../domain/entities/ride_request.dart';
import '../domain/entities/service_type.dart';
import '../presentation/providers/order_providers.dart';
import 'negotiation_settings.dart';

/// The single place an order is turned into a paid request.
///
/// The home summary and the full confirmation screen both go through here, so
/// cash and wallet always charge first, the shipment description is always
/// checked and the saved request always carries the same fields.
class OrderSubmission {
  const OrderSubmission();

  Future<RideRequest> submit(
    WidgetRef ref,
    OrderDraft draft, {
    double? distanceKm,
    double? durationMin,
  }) async {
    final ServiceType? service = draft.service;
    final GeoPoint? dropoff = draft.dropoff;
    if (service == null || dropoff == null || !dropoff.isValid) {
      throw const AppException('اختر الخدمة والوجهة أولًا.');
    }

    final String? shipmentError = draft.shipmentDetailsError;
    if (shipmentError != null) throw AppException(shipmentError);

    final double km = distanceKm ?? draft.distanceKm;
    final double minutes = durationMin ?? draft.durationMin;
    final double catalogue = await ref.read(ordersRepositoryProvider).quoteFare(
          service: service,
          distanceKm: km,
          durationMin: minutes,
          mode: draft.mode,
          extraStops: draft.stops.length,
          variant: draft.variant,
          hourlyRate: draft.hourlyRate,
        );

    // The rider may move the fare, but only inside the window the admin set
    // (migration 0072). The database clamps the same way; doing it here too
    // keeps the amount charged equal to the amount stored.
    final double price = NegotiationSettings.clamp(
      draft.riderPrice ?? catalogue,
      catalogue,
    );

    final PaymentMethod method = PaymentMethodX.fromName(draft.paymentMethod);

    // Cash and wallet share this single pre-flight: the gateway is asked before
    // the request exists, so an order is never opened for a payment the rider
    // cannot settle (the wallet must cover the fare).
    final WalletSummary wallet = await ref.read(walletSummaryProvider.future);
    // Card is the only method that leaves the app, and only when the build
    // allows it. With `card_payments_enabled` off, a card method never reaches
    // the gateway from a normal flow: the picker does not offer it and
    // `PaymentPreference.resolve` has already fallen back to cash.
    final PaymentGateway gateway =
        method == PaymentMethod.card && FeatureFlags.cardPaymentsEnabled
            ? const PaymobGateway()
            : ref.read(paymentGatewayProvider);
    final PaymentResult payment = await gateway.charge(
          amount: price,
          reference: 'request-${DateTime.now().millisecondsSinceEpoch}',
          method: method,
          walletBalance: wallet.balance,
        );
    if (!payment.success) {
      throw AppException(payment.message ?? 'تعذّر اعتماد طريقة الدفع.');
    }

    final RideRequest request = await ref.read(ordersRepositoryProvider).createRequest(
          service: service,
          pickup: draft.pickup,
          dropoff: dropoff,
          stops: draft.stops,
          mode: draft.mode,
          notes: draft.notes.trim().isEmpty ? null : draft.notes.trim(),
          distanceKm: km,
          durationMin: minutes,
          // The catalogue fare is informational; the database recomputes it and
          // stores the clamped rider price (see RideRequest.toInsert).
          suggestedPrice: catalogue,
          riderPrice: price,
          variant: draft.variant,
          scheduledAt: draft.scheduledAt,
          paymentMethod: method.name,
        );
    ref.invalidate(myRequestsProvider);
    ref.read(orderDraftProvider.notifier).reset();
    return request;
  }
}
