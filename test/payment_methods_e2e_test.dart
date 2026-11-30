import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/grocery_order_model.dart';
import 'package:tawsellni/features/rides/data/demo_ride_repository.dart';
import 'package:tawsellni/features/rides/data/ride_repository.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/domain/ride_pricing.dart';
import 'package:tawsellni/features/school/domain/entities/school_models.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';
import 'package:tawsellni/features/wallet/data/payment_settings_repository.dart';
import 'package:tawsellni/features/wallet/presentation/widgets/payment_method_selector.dart';

/// The last mile of the payment unification (migrations 0055 + 0056).
///
/// `test/payment_matrix_test.dart` proves the *reading* side: the dashboard can
/// enable fifteen methods and the app offers exactly those. This file proves the
/// *writing* side, method by method, for the four services that carry a method on
/// the row:
///
///   1. the booking path keeps the chosen code (no silent fallback to `cash`);
///   2. the `CHECK` that guards that service's table accepts it;
///   3. the catalogue has a label for it.
///
/// The constraint definitions are parsed from the migration files themselves, so
/// a subset that survives in SQL — the bug this pass exists to kill — fails here
/// instead of only on the live database. 15 methods × 4 services = 60 cases.
void main() {
  const List<String> catalogue = <String>[
    'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
    'visa', 'mastercard', 'meeza', 'apple', 'google',
    'cash', 'wallet', 'valu', 'points',
  ];

  const String requestsCheck = 'requests_payment_method_check';
  const String schoolSubscriptionsCheck = 'school_subscriptions_payment_method_check';
  const String groceryCheck = 'grocery_orders_payment_method_check';
  const String shipmentsCheck = 'shipments_payment_method_check';
  const String schoolInvoicesCheck = 'school_invoices_payment_method_check';

  final String migrationSql = <String>[
    // 0054 carries the settlement-channel enum this pass must leave untouched.
    File('supabase/migrations/0054_shipment_auction.sql').readAsStringSync(),
    File('supabase/migrations/0055_alpha_audit_fixes.sql').readAsStringSync(),
    File('supabase/migrations/0056_payment_methods_unify.sql').readAsStringSync(),
  ].join('\n');

  /// The `check (...)` body of one constraint, or `null` when it was never
  /// declared. The body of ours has no nested parentheses, so a lazy match up to
  /// `) [not valid];` is exact.
  String? constraintBody(String name) {
    final RegExp pattern = RegExp(
      'add\\s+constraint\\s+${RegExp.escape(name)}\\s+check\\s*\\(([\\s\\S]*?)\\)\\s*(?:not\\s+valid\\s*)?;',
      caseSensitive: false,
    );
    return pattern.firstMatch(migrationSql)?.group(1);
  }

  /// Every quoted lowercase token inside a constraint — i.e. the codes it accepts.
  List<String> acceptedBy(String name) {
    final String? body = constraintBody(name);
    if (body == null) return const <String>[];
    return RegExp(r"'([a-z][a-z0-9_]*)'")
        .allMatches(body)
        .map((RegExpMatch match) => match.group(1)!)
        .toList();
  }

  RideBookingDraft rideDraft(String method) => RideBookingDraft(
        from: const RidePlace(
          label: 'المعادي، القاهرة',
          lat: 29.9603,
          lng: 31.2569,
          governorateId: 'g-cairo',
          neighborhoodId: 'n-maadi',
        ),
        to: const RidePlace(
          label: 'مدينة نصر، القاهرة',
          lat: 30.0511,
          lng: 31.3437,
          governorateId: 'g-cairo',
          neighborhoodId: 'n-asr',
        ),
        vehicleKey: 'sedan',
        vehicleLabel: 'ملاكي',
        paymentMethod: method,
        quote: const RideQuote(
          base: 20,
          surgeAmount: 0,
          tierMultiplier: 1,
          serviceFee: 5,
          total: 45,
          distanceKm: 8,
        ),
      );

  ShipmentBookingDraft shipmentDraft(String method) => ShipmentBookingDraft(
        from: const RidePlace(
          label: 'المعادي، القاهرة',
          lat: 29.9603,
          lng: 31.2569,
          governorateId: 'g-cairo',
          neighborhoodId: 'n-maadi',
        ),
        to: const RidePlace(
          label: 'مدينة نصر، القاهرة',
          lat: 30.0511,
          lng: 31.3437,
          governorateId: 'g-cairo',
          neighborhoodId: 'n-asr',
        ),
        tier: RideTier.inter,
        size: ShipmentSize.medium,
        vehicleKey: 'dyna',
        vehicleLabel: 'دينا',
        paymentMethod: method,
        quote: const ShipQuote(
          sizeFee: 30,
          distanceFee: 50,
          addOnsFee: 0,
          codFee: 0,
          tierMultiplier: 1.4,
          serviceFee: 5,
          total: 85,
          distanceKm: 12,
        ),
      );

  GroceryOrderDraft groceryDraft(String method) => GroceryOrderDraft(
        items: const <GroceryOrderItem>[
          GroceryOrderItem(productId: 'gp-demo-1', name: 'لبن', qty: 1, unitPrice: 10),
        ],
        subtotal: 10,
        deliveryFee: 15,
        serviceFee: 3,
        discount: 0,
        total: 28,
        address: const GroceryAddress(id: 'addr-1', label: 'البيت', details: 'شارع 9'),
        paymentMethod: method,
      );

  Map<String, dynamic> schoolRow(String method) => <String, dynamic>{
        'id': 'sub-1',
        'guardian_id': 'guardian-1',
        'child_name': 'يوسف',
        'child_grade': 'الثالث الابتدائي',
        'school_id': 'school-1',
        'school_name': 'مدرسة النيل',
        'pickup_address': 'شارع 9',
        'pickup_lat': 29.96,
        'pickup_lng': 31.25,
        'distance_km': 6.5,
        'vehicle': 'van',
        'days': <int>[1, 2, 3, 4, 5],
        'morning_time': '06:45',
        'round_trip': true,
        'monthly_price': 900,
        'starts_on': '2026-12-01T00:00:00Z',
        'created_at': '2026-11-30T00:00:00Z',
        'status': 'pending',
        'payment_method': method,
      };

  group('ride — requests.payment_method', () {
    for (final String code in catalogue) {
      test('$code survives booking and is accepted by $requestsCheck', () async {
        final DemoRideRepository repository = DemoRideRepository(autoAdvance: false);
        addTearDown(repository.dispose);

        final Ride ride = await repository.requestRide(rideDraft(code));

        expect(ride.paymentMethod, code);
        expect(ride.price, 45);
        expect(acceptedBy(requestsCheck), contains(code));
        expect(PaymentMethodCatalog.forCode(code), isNotNull);
      });
    }
  });

  group('ship — shipments.payment_method', () {
    for (final String code in catalogue) {
      test('$code survives booking and is accepted by $shipmentsCheck', () async {
        final DemoShipmentRepository repository = DemoShipmentRepository();
        addTearDown(repository.dispose);

        final Shipment shipment = await repository.createShipment(shipmentDraft(code));

        expect(shipment.paymentMethod, code);
        // The method is the sender's, not the settlement channel: creating a
        // parcel never rewrites the method to the channel value.
        expect(shipment.paymentChannel, isNot(ShipmentPaymentChannel.cod));
        expect(acceptedBy(shipmentsCheck), contains(code));
        expect(PaymentMethodCatalog.forCode(code), isNotNull);
      });
    }
  });

  group('grocery (طازة ماركت) — grocery_orders.payment_method', () {
    for (final String code in catalogue) {
      test('$code reaches the stored order and is accepted by $groceryCheck', () async {
        final DemoGroceryRepository repository = DemoGroceryRepository();

        final GroceryOrder order = await repository.placeOrder(groceryDraft(code));

        expect(order.paymentMethod, code);
        expect(order.status, GroceryOrderStatus.pending);
        expect(acceptedBy(groceryCheck), contains(code));
        expect(PaymentMethodCatalog.forCode(code), isNotNull);
      });
    }
  });

  group('school — school_subscriptions.payment_method', () {
    for (final String code in catalogue) {
      test('$code round-trips through the row and is accepted by '
          '$schoolSubscriptionsCheck', () {
        final SchoolSubscription subscription =
            SchoolSubscription.fromMap(schoolRow(code));

        expect(subscription.paymentMethod, code);
        expect(subscription.toInsert()['payment_method'], code);
        expect(acceptedBy(schoolSubscriptionsCheck), contains(code));
        expect(PaymentMethodCatalog.forCode(code), isNotNull);
      });
    }
  });

  group('the SQL side of the unification', () {
    test('the four services and the school invoice table are all constrained', () {
      // `market_orders` is deliberately not in this list: it has no
      // `payment_method` column at all (0001) — a طازة order pays through the
      // `requests` row it points at. Assuming otherwise aborted 0055 with 42703.
      const List<String> constraints = <String>[
        requestsCheck,
        schoolSubscriptionsCheck,
        groceryCheck,
        shipmentsCheck,
        schoolInvoicesCheck,
      ];
      for (final String name in constraints) {
        expect(constraintBody(name), isNotNull, reason: '$name is missing');
        expect(acceptedBy(name), catalogue, reason: '$name is a subset');
      }
    });

    test('no constraint accepts a code outside the catalogue', () {
      const List<String> constraints = <String>[
        requestsCheck,
        schoolSubscriptionsCheck,
        groceryCheck,
        shipmentsCheck,
        schoolInvoicesCheck,
      ];
      for (final String name in constraints) {
        final Set<String> unknown =
            acceptedBy(name).toSet().difference(catalogue.toSet());
        expect(unknown, isEmpty, reason: '$name accepts $unknown');
      }
    });

    test('15 methods × 4 services is 60 covered combinations', () {
      final Set<String> combinations = <String>{
        for (final String service in <String>['ride', 'ship', 'grocery', 'school'])
          for (final String code in catalogue) '$service/$code',
      };
      expect(combinations, hasLength(60));
      expect(catalogue, PaymentMethodsSnapshot.codes);
    });

    test('the migration maps every legacy spelling to a catalogue code', () {
      const Map<String, String> legacy = <String, String>{
        'card': 'visa',
        'vodafone_cash': 'vodafone',
        'orange_cash': 'orange',
        'etisalat_cash': 'etisalat',
        'we_pay': 'we',
        'apple_pay': 'apple',
        'google_pay': 'google',
        'fawry_pay': 'fawry',
        'loyalty_points': 'points',
      };
      for (final MapEntry<String, String> entry in legacy.entries) {
        expect(
          migrationSql,
          contains("when '${entry.key}'"),
          reason: '${entry.key} is not normalised',
        );
        expect(catalogue, contains(entry.value));
      }
    });

    test('both writer RPCs read the catalogue and normalise their input', () {
      String functionBody(String signature) {
        final int start = migrationSql.indexOf(signature);
        expect(start, isNot(-1), reason: '$signature is missing');
        final int end = migrationSql.indexOf(r'end $$;', start);
        expect(end, isNot(-1), reason: '$signature has no body end');
        return migrationSql.substring(start, end);
      }

      final String groceryRpc =
          functionBody('create or replace function public.place_grocery_order');
      expect(groceryRpc, contains('normalize_payment_method'));
      expect(groceryRpc, contains('from public.payment_methods'));

      final String schoolRpc =
          functionBody('create or replace function public.pay_school_invoice');
      expect(schoolRpc, contains('normalize_payment_method'));
      expect(schoolRpc, contains('payment_method_enabled'));
    });

    test('the settlement channel stays a three-value enum', () {
      // Unifying the method list must not turn `payment_channel` into a fifteen
      // value column: it answers «who pays the captain», not «how the sender paid».
      expect(migrationSql, contains('shipments_payment_channel_check'));
      expect(acceptedBy(shipmentsCheck), isNot(contains('cod')));
      expect(acceptedBy(shipmentsCheck), isNot(contains('prepaid')));
    });
  });
}
