import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../wallet/domain/entities/wallet_models.dart';
import '../../wallet/domain/payment_gateway.dart';
import '../domain/entities/ride_request.dart';
import '../domain/entities/service_type.dart';
import '../domain/pricing_engine.dart';
import '../presentation/providers/order_providers.dart';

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
    final FareEstimate fare =
        draft.estimateFor(service, distanceKm: km, durationMin: minutes) ??
            const PricingEngine().estimate(
              service: service,
              distanceKm: km,
              durationMin: minutes,
            );
    final double price = draft.riderPrice ?? fare.suggested;
    final bool demo = ref.read(demoModeProvider);
    if (price < service.minFare) {
      throw AppException(
        'السعر أقل من الحد الأدنى لهذه الخدمة (${service.minFare.toStringAsFixed(0)} ج.م).',
      );
    }

    final PaymentMethod method = PaymentMethodX.fromName(draft.paymentMethod);

    // Cash and wallet share this single pre-flight: the gateway is asked before
    // the request exists, so an order is never opened for a payment the rider
    // cannot settle (the wallet must cover the fare).
    final WalletSummary wallet = await ref.read(walletSummaryProvider.future);
    final PaymentResult payment = await ref.read(paymentGatewayProvider).charge(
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
          // The server (trigger trg_requests_price) is the only writer of the
          // fare in production, so the client no longer sends one. Demo mode
          // keeps the local estimate so preview orders still show a price.
          suggestedPrice: demo ? fare.suggested : 0,
          riderPrice: demo ? price : 0,
          variant: draft.variant,
          scheduledAt: draft.scheduledAt,
          paymentMethod: method.name,
        );
    ref.invalidate(myRequestsProvider);
    ref.read(orderDraftProvider.notifier).reset();
    return request;
  }
}
