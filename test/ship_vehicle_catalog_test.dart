import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';

void main() {
  group('ShipVehicleCatalog.fromVariantName', () {
    test('maps Arabic labels to catalog vehicles', () {
      expect(ShipVehicleCatalog.fromVariantName('موتوسيكل')?.key, 'motorcycle');
      expect(ShipVehicleCatalog.fromVariantName('سيارة')?.key, 'car');
      expect(ShipVehicleCatalog.fromVariantName('ربع نقل')?.key, 'quarter_ton');
      expect(ShipVehicleCatalog.fromVariantName('نص نقل')?.key, 'half_ton');
      expect(ShipVehicleCatalog.fromVariantName('نصف نقل')?.key, 'half_ton');
      expect(ShipVehicleCatalog.fromVariantName('نقل')?.key, 'truck');
      expect(ShipVehicleCatalog.fromVariantName('فان')?.key, 'car');
      expect(ShipVehicleCatalog.fromVariantName('شاحنة')?.key, 'truck');
    });

    test('maps English keys and labels', () {
      expect(ShipVehicleCatalog.fromVariantName('car')?.key, 'car');
      expect(ShipVehicleCatalog.fromVariantName('truck')?.key, 'truck');
      expect(ShipVehicleCatalog.fromVariantName('motorcycle')?.key, 'motorcycle');
      expect(ShipVehicleCatalog.fromVariantName('quarter_ton')?.key, 'quarter_ton');
      expect(ShipVehicleCatalog.fromVariantName('bike')?.key, 'bike');
      expect(ShipVehicleCatalog.fromVariantName('van')?.key, 'car');
    });

    test('returns null for unknown labels', () {
      expect(ShipVehicleCatalog.fromVariantName('teleport'), isNull);
      expect(ShipVehicleCatalog.fromVariantName('xyz123'), isNull);
    });

    test('returns null for empty or whitespace', () {
      expect(ShipVehicleCatalog.fromVariantName(''), isNull);
      expect(ShipVehicleCatalog.fromVariantName('   '), isNull);
    });

    test('exact key takes precedence over fuzzy match', () {
      expect(ShipVehicleCatalog.fromVariantName('car')?.key, 'car');
    });
  });

  group('mapAdminVariants', () {
    test('returns null for null or empty input', () {
      expect(mapAdminVariants(null), isNull);
      expect(mapAdminVariants(const <String>[]), isNull);
    });

    test('deduplicates resolved vehicles', () {
      final List<ShipVehicle>? result =
          mapAdminVariants(const <String>['سيارة', 'car', 'فان']);
      expect(result?.map((ShipVehicle v) => v.key), <String>['car']);
    });

    test('returns null when nothing resolves', () {
      expect(mapAdminVariants(const <String>['teleport', 'nope']), isNull);
    });

    test('preserves order of first occurrence', () {
      final List<ShipVehicle>? result =
          mapAdminVariants(const <String>['ربع نقل', 'سيارة', 'نقل']);
      expect(result?.map((ShipVehicle v) => v.key), <String>[
        'quarter_ton',
        'car',
        'truck',
      ]);
    });
  });

  group('admin vehicle providers (demo mode fallback)', () {
    test('shipAdminShippingVehiclesProvider is null without backend', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(shipAdminShippingVehiclesProvider), isNull);
    });

    test('shipAdminDeliveryVehiclesProvider is null without backend', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(shipAdminDeliveryVehiclesProvider), isNull);
    });

    test('shipVehiclesProvider falls back to catalog for delivery tab', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      // Force delivery mode via the provider.
      container.read(shipServiceModeProvider.notifier).state = 'delivery';
      final List<ShipVehicle> vehicles = container.read(shipVehiclesProvider);
      expect(vehicles.map((ShipVehicle v) => v.key), <String>['motorcycle', 'car']);
    });
  });
}
