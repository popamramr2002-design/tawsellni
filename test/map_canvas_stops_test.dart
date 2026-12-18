import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/widgets/map_canvas.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';

const GeoPoint _pickup = GeoPoint(lat: 29.9603, lng: 31.2569, address: 'المعادي');
const GeoPoint _stop1 = GeoPoint(lat: 29.8414, lng: 31.3342, address: 'حلوان');
const GeoPoint _stop2 = GeoPoint(lat: 30.0511, lng: 31.3437, address: 'مدينة نصر');
const GeoPoint _dropoff = GeoPoint(lat: 30.0382, lng: 31.2118, address: 'الدقي');

Future<void> _pumpMap(
  WidgetTester tester, {
  List<GeoPoint> stops = const <GeoPoint>[],
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MapCanvas(
          pickup: _pickup,
          dropoff: _dropoff,
          stops: stops,
          height: 300,
          interactive: false,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('renders a numbered marker for each stop in route order',
      (WidgetTester tester) async {
    await _pumpMap(tester, stops: <GeoPoint>[_stop1, _stop2]);

    expect(find.byType(FlutterMap), findsOneWidget);
    final MarkerLayer layer =
        tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(layer.markers.length, 4);

    expect(layer.markers[0].point.latitude, _pickup.lat);
    expect(layer.markers[0].point.longitude, _pickup.lng);
    expect(layer.markers[1].point.latitude, _stop1.lat);
    expect(layer.markers[1].point.longitude, _stop1.lng);
    expect(layer.markers[2].point.latitude, _stop2.lat);
    expect(layer.markers[2].point.longitude, _stop2.lng);
    expect(layer.markers[3].point.latitude, _dropoff.lat);
    expect(layer.markers[3].point.longitude, _dropoff.lng);

    // Each stop dot draws its number twice: inside the circle and in the pill.
    expect(find.text('1'), findsNWidgets(2));
    expect(find.text('2'), findsNWidgets(2));
    expect(find.text('الالتقاء'), findsOneWidget);
  });

  testWidgets('the route line chains pickup, stops, then dropoff',
      (WidgetTester tester) async {
    await _pumpMap(tester, stops: <GeoPoint>[_stop1, _stop2]);

    final PolylineLayer layer =
        tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    final Polyline line = layer.polylines.single;
    final List<GeoPoint> expected = <GeoPoint>[
      _pickup,
      _stop1,
      _stop2,
      _dropoff,
    ];

    expect(line.points.length, expected.length);
    for (int i = 0; i < expected.length; i++) {
      expect(line.points[i].latitude, expected[i].lat);
      expect(line.points[i].longitude, expected[i].lng);
    }
  });

  testWidgets('without stops the map draws only pickup and dropoff',
      (WidgetTester tester) async {
    await _pumpMap(tester, stops: const <GeoPoint>[]);

    final MarkerLayer layer =
        tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(layer.markers.length, 2);
    final PolylineLayer lineLayer =
        tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(lineLayer.polylines.single.points.length, 2);
    expect(find.text('1'), findsNothing);
  });
}
