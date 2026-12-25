import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/market/data/market_zones.dart';
import 'package:tawsellni/features/market/domain/entities/market_models.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';

/// طازة is offered per region: the tab appears only when the pickup point is
/// inside an enabled admin region, and an order can only be delivered inside
/// that same region.
void main() {
  const GeoPoint faysal = GeoPoint(lat: 30.0067, lng: 31.1746, address: 'فيصل، الجيزة');
  const GeoPoint downtown = GeoPoint(lat: 30.0444, lng: 31.2357, address: 'وسط البلد، القاهرة');
  const GeoPoint nasrCity = GeoPoint(lat: 30.1092, lng: 31.3138, address: 'مدينة نصر، القاهرة');
  const GeoPoint haram = GeoPoint(lat: 29.9792, lng: 31.1342, address: 'الهرم، الجيزة');

  test('فيصل is served because the admin enabled it', () {
    final MarketZone? zone = MarketZones.zoneFor(faysal);
    expect(zone, isNotNull);
    expect(zone!.name, 'فيصل');
    expect(zone.deliveryFee, 20);
    expect(zone.minOrder, 60);
  });

  test('every built-in region resolves to itself', () {
    expect(MarketZones.zoneFor(downtown)?.name, 'وسط البلد');
    expect(MarketZones.zoneFor(nasrCity)?.name, 'مدينة نصر');
  });

  test('the delivery fee is the fee of the region the order is delivered into',
      () {
    MarketZones.debugSetZones(MarketZones.defaults);
    addTearDown(() => MarketZones.debugSetZones(MarketZones.defaults));
    // المعادي and فيصل are priced 20; وسط البلد and مدينة نصر 15. Charging the
    // first region in the list charged every order in the country 15.
    expect(
      MarketZones.deliveryFeeFor(const GeoPoint(lat: 29.9625, lng: 31.2500)),
      20,
    );
    expect(MarketZones.deliveryFeeFor(faysal), 20);
    expect(MarketZones.deliveryFeeFor(downtown), 15);
    expect(MarketZones.deliveryFeeFor(nasrCity), 15);
    // No pin on the address: the first active region, which is what checkout
    // quoted before this and what the server falls back to as well.
    expect(MarketZones.deliveryFeeFor(null), 15);
    // Outside every region: same fallback, so an order the app already
    // accepted is never repriced to nothing.
    expect(MarketZones.deliveryFeeFor(haram), 15);
  });

  test('a point outside every enabled region gets no طازة', () {
    expect(MarketZones.zoneFor(haram), isNull);
    expect(MarketZones.isAvailableAt(haram), isFalse);
  });

  test('delivery must stay inside the same region', () {
    final MarketZone faysalZone = MarketZones.zoneFor(faysal)!;
    expect(faysalZone.covers(faysal), isTrue);
    // وسط البلد is a served region, but not the one the market was opened from,
    // so it cannot receive this order.
    expect(faysalZone.covers(downtown), isFalse);
    expect(MarketZones.zoneFor(downtown)?.name, isNot(faysalZone.name));
  });

  test('radius is the real boundary, not the centre only', () {
    const GeoPoint justOutside = GeoPoint(lat: 30.0067, lng: 31.2340, address: 'بعيد');
    final MarketZone faysalZone = MarketZones.zoneFor(faysal)!;
    expect(faysalZone.covers(justOutside), isFalse);
  });

  test('invalid or missing points are never served', () {
    expect(MarketZones.zoneFor(null), isNull);
    expect(MarketZones.zoneFor(const GeoPoint(lat: 0, lng: 0)), isNull);
  });

  test('admin maps round-trip with fee, minimum and radius', () {
    final MarketZone zone = MarketZone.fromMap(<String, dynamic>{
      'name': 'الشيخ زايد',
      'lat': '30.0123',
      'lng': 30.9876,
      'radius_km': '6',
      'delivery_fee': '25',
      'min_order': '80',
      'active': true,
    });
    expect(zone.name, 'الشيخ زايد');
    expect(zone.radiusKm, 6);
    expect(zone.deliveryFee, 25);
    expect(zone.minOrder, 80);
    expect(zone.toMap()['radius_km'], 6);
    expect(zone.covers(const GeoPoint(lat: 30.02, lng: 30.99, address: 'قريب')), isTrue);
  });

  test('a zone row with no delivery_fee charges the default, never zero', () {
    final MarketZone bare = MarketZone.fromMap(<String, dynamic>{
      'name': 'حدائق أكتوبر',
      'lat': 29.9290,
      'lng': 30.9130,
      'radius_km': '5',
    });
    expect(bare.deliveryFee, MarketZone.defaultDeliveryFee);
    expect(bare.minOrder, MarketZone.defaultMinOrder);

    final MarketZone junk = MarketZone.fromMap(<String, dynamic>{
      'name': 'حدائق أكتوبر',
      'lat': 29.9290,
      'lng': 30.9130,
      'radius_km': '5',
      'delivery_fee': 'غير محدد',
    });
    expect(junk.deliveryFee, MarketZone.defaultDeliveryFee);
  });

  test('outside every region the nearest one still supplies the minimum', () {
    // Far outside المعادي's radius, on the road south of it.
    const GeoPoint far = GeoPoint(lat: 29.8500, lng: 31.3300, address: 'خارج النطاق');
    expect(MarketZones.zoneFor(far), isNull);
    final MarketZone? nearest = MarketZones.nearest(far);
    expect(nearest, isNotNull);
    expect(nearest!.name, 'المعادي');
    // The fee is the server's; the minimum is the nearest region's.
    expect(nearest.minOrder, greaterThan(0));
  });

  test('the market order charges the region delivery fee', () {
    const MarketProduct tomato = MarketProduct(
      id: 'zone-tomato',
      categoryId: 'veg',
      name: 'طماطم',
      price: 25,
      unit: 'كيلو',
      stock: 20,
    );
    final MarketCart cart = const MarketCart().add(tomato, qty: 2);
    final MarketZone zone = MarketZones.zoneFor(faysal)!;

    final MarketOrder order = DemoStore.instance.placeMarketOrder(
      cart: cart,
      address: faysal.address,
      point: faysal,
      deliveryFee: zone.deliveryFee,
    );

    expect(order.deliveryFee, zone.deliveryFee);
    expect(order.total, cart.subtotal + zone.deliveryFee);
    final RideRequest request = DemoStore.instance.requests
        .firstWhere((RideRequest r) => r.id == order.requestId);
    expect(request.offeredPrice, zone.deliveryFee);
  });

  test('a disabled region is kept but never offered', () {
    MarketZones.debugSetZones(<MarketZone>[
      const MarketZone(name: 'فيصل', lat: 30.0067, lng: 31.1746, active: false),
      const MarketZone(name: 'الدقي', lat: 30.0380, lng: 31.2100, radiusKm: 3),
    ]);
    addTearDown(() => MarketZones.debugSetZones(MarketZones.defaults));

    expect(MarketZones.zoneFor(faysal), isNull);
    expect(MarketZones.all.length, 2);
    expect(MarketZones.activeNames, 'الدقي');
  });
}
