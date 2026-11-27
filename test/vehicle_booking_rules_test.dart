import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/rider_orders/data/booking_rules.dart';
import 'package:tawsellni/features/rider_orders/data/vehicle_details.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/service_type.dart';
import 'package:tawsellni/features/rider_orders/presentation/providers/order_providers.dart';

/// The rider sees one vehicle card's description, load range and seats, and the
/// freight/parcel flow cannot continue without a shipment description.
void main() {
  ServiceType service(String code) =>
      ServiceType.fallback.firstWhere((ServiceType s) => s.code == code);

  group('vehicle details', () {
    test('تروسيكل shows its capacity, seats and a description by default', () {
      final VehicleDetail detail = VehicleDetailsSettings.resolve(
        key: 'freight:تروسيكل',
        label: 'تروسيكل',
      );
      expect(detail.hasWeight, isTrue);
      expect(detail.minWeightKg, 20);
      expect(detail.maxWeightKg, 400);
      expect(detail.seats, 1);
      expect(detail.description, isNotEmpty);
      expect(detail.weightLabel, contains('400'));
      expect(detail.note, isNotEmpty);
    });

    test('every freight vehicle explains its own load range', () {
      for (final String label in <String>['تروسيكل', 'ربع نقل', 'نص نقل', 'نقل', 'فان']) {
        final VehicleDetail detail =
            VehicleDetailsSettings.resolve(key: 'freight:$label', label: label);
        expect(detail.hasWeight, isTrue, reason: label);
        expect(detail.maxWeightKg, greaterThan(detail.minWeightKg), reason: label);
        expect(detail.description, isNotEmpty, reason: label);
      }
    });

    test('an unknown vehicle falls back to an empty detail instead of crashing', () {
      final VehicleDetail detail =
          VehicleDetailsSettings.resolve(key: 'unknown', label: 'مركبة جديدة');
      expect(detail.hasWeight, isFalse);
      expect(detail.weightLabel, isEmpty);
    });

    test('admin maps are parsed with numbers and text', () {
      final VehicleDetail detail = VehicleDetail.fromMap(<String, dynamic>{
        'description': 'نقل ثقيل',
        'min_weight_kg': '150',
        'max_weight_kg': 2500,
        'seats': '3',
        'note': 'تحميل بعمال',
      });
      expect(detail.minWeightKg, 150);
      expect(detail.maxWeightKg, 2500);
      expect(detail.seats, 3);
      expect(detail.note, 'تحميل بعمال');
      expect(detail.toMap()['max_weight_kg'], 2500);
    });
  });

  group('booking rules', () {
    test('defaults are safe before the admin row loads', () {
      expect(BookingRules.shipmentNotesMinChars, greaterThan(0));
      expect(BookingRules.maxExtraStops, greaterThanOrEqualTo(0));
      expect(<String>['cash', 'wallet'], contains(BookingRules.defaultPaymentMethod));
    });

    test('a fresh draft starts on the admin default payment method', () {
      final OrderDraftController controller = OrderDraftController();
      expect(controller.state.paymentMethod, BookingRules.defaultPaymentMethod);
    });

    test('selecting a base service clears a stale vehicle variant', () {
      final OrderDraftController controller = OrderDraftController();
      final ServiceType freight = service('freight');
      controller.selectService(freight, variant: 'فان');
      expect(controller.state.variant, 'فان');
      expect(controller.state.vehicleKey, 'freight:فان');

      controller.selectService(freight);
      expect(controller.state.variant, isNull);
      expect(controller.state.vehicleKey, 'freight');
    });
  });

  group('shipment description is mandatory', () {
    OrderDraft draft({
      required ServiceType type,
      String? variant,
      String notes = '',
    }) =>
        OrderDraft(service: type, variant: variant, notes: notes);

    test('freight and parcels require a description', () {
      expect(draft(type: service('freight')).requiresShipmentDetails, isTrue);
      expect(draft(type: service('parcel')).requiresShipmentDetails, isTrue);
      expect(
        draft(type: service('inside_city'), variant: 'طرود').requiresShipmentDetails,
        isTrue,
      );
      expect(
        draft(type: service('inside_city'), variant: 'ملاكي').requiresShipmentDetails,
        isFalse,
      );
    });

    test('a short or empty description is refused with an Arabic reason', () {
      final OrderDraft short = draft(type: service('freight'), notes: 'أثاث');
      expect(short.shipmentDetailsError, isNotNull);
      expect(short.shipmentDetailsError, contains('تفاصيل الشحنة'));

      final OrderDraft ok = draft(
        type: service('freight'),
        notes: 'غسالة أوتوماتيك 70 كجم تحتاج فردين للتحميل',
      );
      expect(ok.shipmentDetailsError, isNull);
    });

    test('a normal ride keeps the notes optional', () {
      expect(draft(type: service('inside_city'), variant: 'ملاكي').shipmentDetailsError, isNull);
    });
  });

  test('extra stops stop at the admin limit', () {
    final OrderDraft filled = OrderDraft(
      service: service('inside_city'),
      stops: List<GeoPoint>.generate(
        BookingRules.maxExtraStops,
        (int i) => GeoPoint(lat: 30.0 + i, lng: 31.0 + i, address: 'محطة $i'),
      ),
    );
    expect(filled.canAddStop, isFalse);

    final OrderDraft oneLess = OrderDraft(
      service: service('inside_city'),
      stops: List<GeoPoint>.generate(
        (BookingRules.maxExtraStops - 1).clamp(0, 10),
        (int i) => GeoPoint(lat: 30.0 + i, lng: 31.0 + i, address: 'محطة $i'),
      ),
    );
    expect(oneLess.canAddStop, isTrue);
  });
}
