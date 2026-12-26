import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/captain/domain/commission.dart';
import 'package:tawsellni/features/rider_orders/data/orders_repository.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/service_type.dart';
import 'package:tawsellni/features/rider_orders/domain/pricing_engine.dart';
import 'package:tawsellni/features/wallet/domain/entities/wallet_models.dart';
import 'package:tawsellni/features/wallet/domain/payment_gateway.dart';

/// Real order operations against the demo backend (same shape as the Supabase
/// schema): rides inside the city, rides between cities and parcels, in every
/// trip mode, charged through every available payment method.
///
/// Each case books a request, receives a captain offer, accepts it, closes the
/// trip and checks that pricing and the commission wallet entry match.
void main() {
  late OrdersRepository repository;

  setUp(() {
    repository = OrdersRepository(client: null, demo: true, userId: DemoStore.riderId);
  });

  ServiceType service(String code) =>
      ServiceType.fallback.firstWhere((ServiceType s) => s.code == code);

  const Map<TripMode, ({double distanceKm, double durationMin, List<GeoPoint> stops})> shapes =
      <TripMode, ({double distanceKm, double durationMin, List<GeoPoint> stops})>{
    TripMode.oneWay: (
      distanceKm: 6.4,
      durationMin: 18,
      stops: <GeoPoint>[],
    ),
    TripMode.roundTrip: (
      distanceKm: 6.4,
      durationMin: 36,
      stops: <GeoPoint>[],
    ),
    TripMode.multiStop: (
      distanceKm: 11.8,
      durationMin: 29,
      stops: <GeoPoint>[
        GeoPoint(lat: 30.0626, lng: 31.2497, address: 'العتبة، القاهرة'),
        GeoPoint(lat: 30.0815, lng: 31.2876, address: 'مصر الجديدة، القاهرة'),
      ],
    ),
  };

  const Map<String, String> paymentLabels = <String, String>{
    'cash': 'كاش',
    'wallet': 'المحفظة',
    'card': 'بطاقة بنكية',
  };

  Future<FareEstimate> fareFor(
    ServiceType type,
    TripMode mode,
  ) {
    final ({double distanceKm, double durationMin, List<GeoPoint> stops}) shape = shapes[mode]!;
    return Future<FareEstimate>.value(
      const PricingEngine().estimate(
        service: type,
        distanceKm: shape.distanceKm,
        durationMin: shape.durationMin,
        roundTrip: mode == TripMode.roundTrip,
        extraStops: shape.stops.length,
      ),
    );
  }

  /// Runs request → offer → accept → deliver → rate for one combination and
  /// returns the closed trip.
  Future<Trip> runJourney({
    required ServiceType type,
    required TripMode mode,
    required double price,
    required String paymentMethod,
  }) async {
    final ({double distanceKm, double durationMin, List<GeoPoint> stops}) shape = shapes[mode]!;
    final RideRequest request = await repository.createRequest(
      service: type,
      pickup: const GeoPoint(lat: 30.0501, lng: 31.2412, address: 'العتبة، القاهرة'),
      dropoff: const GeoPoint(lat: 30.1092, lng: 31.3138, address: 'مدينة نصر، القاهرة'),
      stops: shape.stops,
      mode: mode,
      distanceKm: shape.distanceKm,
      durationMin: shape.durationMin,
      suggestedPrice: price,
      riderPrice: price,
      variant: type.variants.isEmpty ? null : type.variants.first,
      notes: 'اختبار ${type.name}',
      paymentMethod: paymentMethod,
    );

    expect(request.serviceTypeId, type.id);
    expect(request.paymentMethod, paymentMethod);
    expect(request.toInsert()['payment_method'], paymentMethod);
    expect(request.tripMode, mode);
    expect(request.stops.length, shape.stops.length);
    expect(request.status, RequestStatus.searching);
    expect(request.riderPrice, price);

    DemoStore.instance.addDemoOffer(request.id, 1);
    final DriverOffer offer = DemoStore.instance.offers
        .firstWhere((DriverOffer o) => o.requestId == request.id);
    expect(offer.status, OfferStatus.pending);

    final Trip trip = await repository.acceptOffer(offer.id);
    expect(trip.status, TripStatus.arriving);
    expect(trip.finalPrice, offer.price);

    await repository.confirmReceipt(trip.id);
    final Trip delivered =
        DemoStore.instance.trips.firstWhere((Trip t) => t.id == trip.id);
    expect(delivered.isFinished, isTrue);

    await repository.rateTrip(tripId: trip.id, stars: 5, comment: 'رحلة سلسة');
    final Trip rated = DemoStore.instance.trips.firstWhere((Trip t) => t.id == trip.id);
    expect(rated.riderRated, isTrue);
    expect(rated.finalPrice, delivered.finalPrice);

    // The platform commission is booked on the captain wallet for every method.
    final CommissionBreakdown breakdown = const CommissionCalculator()
        .breakdown(price: rated.finalPrice, level: DemoStore.instance.captain.level);
    expect(breakdown.commission, greaterThan(0));
    expect(
      DemoStore.instance.transactions.any(
        (WalletTransaction tx) => tx.type == WalletTransactionType.commission,
      ),
      isTrue,
    );
    return rated;
  }

  // The rider wallet is separate from the captain wallet the demo store tracks
  // (`DemoStore.walletBalance`, debited by commission after every trip), so the
  // charge is given a rider balance of its own.
  const double riderWalletBalance = 5000;

  for (final String code in <String>['inside_city', 'intercity', 'parcel']) {
    for (final TripMode mode in TripMode.values) {
      for (final PaymentMethod method in PaymentMethod.values) {
        test('$code • ${mode.label} • ${paymentLabels[method.name]} completes', () async {
          final ServiceType type = service(code);
          final FareEstimate fare = await fareFor(type, mode);
          expect(fare.suggested, greaterThanOrEqualTo(type.minFare));

          final double captainBalanceBefore = DemoStore.instance.walletBalance;
          final double rate = const CommissionCalculator()
              .rateFor(DemoStore.instance.captain.level);
          final PaymentResult charge = await const CashWalletGateway().charge(
            amount: fare.suggested,
            reference: 'order-$code-${mode.name}',
            method: method,
            walletBalance: riderWalletBalance,
          );

          if (method == PaymentMethod.card) {
            // Card is intentionally not wired to a provider yet: the gateway
            // must refuse instead of silently booking an unpaid order.
            expect(charge.success, isFalse);
            expect(charge.message, 'الدفع بالبطاقة غير مفعّل');
          } else {
            expect(charge.success, isTrue, reason: charge.message ?? '');
            expect(charge.reference, startsWith('${method.name}-'));
          }

          final Trip trip = await runJourney(
            type: type,
            mode: mode,
            price: fare.suggested,
            paymentMethod: method.name,
          );

          // Delivery settles the platform commission on the captain wallet, no
          // matter how the rider paid, at the captain's discounted rate.
          expect(DemoStore.instance.walletBalance, lessThan(captainBalanceBefore));
          expect(trip.commissionRate, closeTo(rate, 0.001));
          final CommissionBreakdown breakdown = const CommissionCalculator()
              .breakdown(price: trip.finalPrice, level: DemoStore.instance.captain.level);
          expect(
            DemoStore.instance.walletBalance,
            closeTo(captainBalanceBefore - breakdown.commission, 0.02),
          );
        });
      }
    }
  }

  test('the saved payment method round-trips through the request row', () {
    final RideRequest request = RideRequest(
      id: 'r-1',
      riderId: DemoStore.riderId,
      serviceTypeId: 'inside_city',
      pickup: const GeoPoint(lat: 30.05, lng: 31.24, address: 'أ'),
      createdAt: DateTime(2026, 11, 18),
      paymentMethod: 'wallet',
    );
    expect(request.toInsert()['payment_method'], 'wallet');
    expect(request.copyWith(status: RequestStatus.accepted).paymentMethod, 'wallet');
    expect(PaymentMethodX.fromName('wallet'), PaymentMethod.wallet);
    expect(PaymentMethodX.fromName('card'), PaymentMethod.card);
    expect(PaymentMethodX.fromName(null), PaymentMethod.cash);
  });

  test('wallet refuses a fare larger than the balance', () async {
    final PaymentResult charge = await const CashWalletGateway().charge(
      amount: 500,
      reference: 'order-overdraft',
      method: PaymentMethod.wallet,
      walletBalance: 120,
    );
    expect(charge.success, isFalse);
    expect(charge.message, 'رصيد المحفظة غير كافٍ');
  });

  test('a cash order above the minimum is refused when the amount is zero', () async {
    final PaymentResult charge = await const CashWalletGateway().charge(
      amount: 0,
      reference: 'order-zero',
      method: PaymentMethod.cash,
    );
    expect(charge.success, isFalse);
    expect(charge.message, 'المبلغ غير صحيح');
  });

  test('cancelling a parcel request rejects its pending offers', () async {
    final ServiceType parcel = service('parcel');
    final FareEstimate fare = await fareFor(parcel, TripMode.oneWay);
    final RideRequest request = await repository.createRequest(
      service: parcel,
      pickup: const GeoPoint(lat: 30.05, lng: 31.24, address: 'أ'),
      dropoff: const GeoPoint(lat: 30.06, lng: 31.25, address: 'ب'),
      distanceKm: 2,
      durationMin: 8,
      suggestedPrice: fare.suggested,
      riderPrice: fare.suggested,
    );
    DemoStore.instance.addDemoOffer(request.id, 1);

    await repository.cancelRequest(request.id, 'غيّرت رأيي');

    final RideRequest cancelled =
        DemoStore.instance.requests.firstWhere((RideRequest r) => r.id == request.id);
    expect(cancelled.status, RequestStatus.cancelled);
    expect(
      DemoStore.instance.offers
          .where((DriverOffer o) => o.requestId == request.id)
          .every((DriverOffer o) => o.status != OfferStatus.pending),
      isTrue,
    );
  });

  test('intercity fares never fall below the intercity minimum', () async {
    final ServiceType intercity = service('intercity');
    final FareEstimate shortHop = const PricingEngine().estimate(
      service: intercity,
      distanceKm: 3,
      durationMin: 10,
    );
    expect(shortHop.suggested, intercity.minFare);
    expect(shortHop.wasClampedToMinimum, isTrue);
  });
}
