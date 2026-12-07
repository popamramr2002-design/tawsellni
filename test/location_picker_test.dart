import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/services/location_service.dart';
import 'package:tawsellni/core/widgets/buttons.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/presentation/widgets/location_picker_sheet.dart';

import 'support/ride_harness.dart';

/// Page that opens the picker and shows whatever it returned, so a test can
/// assert both the sheet and its result.
class _Launcher extends StatefulWidget {
  const _Launcher();

  @override
  State<_Launcher> createState() => _LauncherState();
}

class _LauncherState extends State<_Launcher> {
  RidePlace? _result;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            TextButton(
              key: const ValueKey<String>('open-picker'),
              onPressed: () async {
                final RidePlace? place = await showRideLocationPicker(
                  context,
                  title: 'رايح فين؟',
                );
                if (mounted) setState(() => _result = place);
              },
              child: const Text('افتح'),
            ),
            Text(
              _result == null
                  ? 'none'
                  : '${_result!.label}|${_result!.governorateId}|${_result!.neighborhoodId}',
              key: const ValueKey<String>('picker-result'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Geolocation double: never reaches a platform channel.
class _DeniedLocation extends LocationService {
  const _DeniedLocation();

  @override
  Future<bool> hasPermission() async => false;

  @override
  Future<GeoPoint> currentPosition() async => throw StateError('no device');
}

/// A search double: no geocoder on the test host.
class _SearchLocation extends LocationService {
  const _SearchLocation({this.found = const <LatLng>[]});

  final List<LatLng> found;

  @override
  Future<List<LatLng>> searchAddress(String query) async => found;

  @override
  Future<String> reverseGeocode(double lat, double lng) async => '';
}

class _BrokenLocation extends LocationService {
  const _BrokenLocation();

  @override
  Future<bool> hasPermission() async => throw StateError('plugin missing');
}

Future<void> _open(WidgetTester tester, {LocationService? locationService}) async {
  await tester.pumpWidget(
    rideApp(const _Launcher(), rideContainer(locationService: locationService)),
  );
  await tester.tap(find.byKey(const ValueKey<String>('open-picker')));
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester, String fieldKey, String label) async {
  await tester.tap(find.byKey(ValueKey<String>(fieldKey)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens the bottom sheet with the governorate level', (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester);

    expect(find.byKey(const ValueKey<String>('location-picker-sheet')), findsOneWidget);
    expect(find.text('رايح فين؟'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('picker-governorate')), findsOneWidget);
  });

  testWidgets('offers the nine governorates of the catalogue', (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('picker-governorate')));
    await tester.pumpAndSettle();

    expect(find.text('القاهرة'), findsWidgets);
    expect(find.text('أسيوط'), findsWidgets);
    expect(find.text('أسوان'), findsWidgets);
  });

  testWidgets('picking a governorate reveals the neighbourhood level',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester);

    expect(find.byKey(const ValueKey<String>('picker-neighborhood')), findsNothing);
    await _select(tester, 'picker-governorate', 'القاهرة');

    expect(find.byKey(const ValueKey<String>('picker-neighborhood')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('picker-search')), findsOneWidget);
  });

  testWidgets('the quick search narrows the neighbourhood list', (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester);
    await _select(tester, 'picker-governorate', 'القاهرة');

    await tester.enterText(find.byKey(const ValueKey<String>('picker-search')), 'المع');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('picker-neighborhood')));
    await tester.pumpAndSettle();

    expect(find.text('المعادي'), findsWidgets);
    expect(find.text('مدينة نصر'), findsNothing);
  });

  testWidgets('confirm is disabled until a neighbourhood is chosen', (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester);
    await _select(tester, 'picker-governorate', 'القاهرة');

    expect(tester.widget<PrimaryButton>(find.byType(PrimaryButton)).enabled, isFalse);
  });

  testWidgets('confirming returns the place with its area ids', (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester);
    await _select(tester, 'picker-governorate', 'القاهرة');
    await _select(tester, 'picker-neighborhood', 'المعادي');

    await tester.tap(find.text('تأكيد الموقع'));
    await tester.pumpAndSettle();

    expect(
      find.text('المعادي، القاهرة|g-cairo|n-maadi'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('location-picker-sheet')), findsNothing);
  });

  testWidgets('switching governorate clears the chosen neighbourhood',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester);
    await _select(tester, 'picker-governorate', 'القاهرة');
    await _select(tester, 'picker-neighborhood', 'المعادي');
    await _select(tester, 'picker-governorate', 'الجيزة');

    expect(find.text('المعادي'), findsNothing);
    expect(tester.widget<PrimaryButton>(find.byType(PrimaryButton)).enabled, isFalse);
  });

  testWidgets('using the current location reports a device without permission',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester, locationService: const _DeniedLocation());

    await tester.tap(find.text('استخدام موقعي الحالي'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('picker-location-error')), findsOneWidget);
    expect(find.textContaining('لم يُسمح'), findsOneWidget);
  });

  testWidgets('a failing device lookup keeps the sheet usable', (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester, locationService: const _BrokenLocation());

    await tester.tap(find.text('استخدام موقعي الحالي'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('picker-location-error')), findsOneWidget);
    expect(find.textContaining('تعذّر تحديد موقعك'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('location-picker-sheet')), findsOneWidget);
  });

  testWidgets('the map tab searches, pins the result and confirms it',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(
      tester,
      locationService: const _SearchLocation(
        found: <LatLng>[LatLng(lat: 30.0444, lng: 31.2357, address: 'شارع التحرير')],
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('picker-view-map')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('picker-map')), findsOneWidget);
    expect(find.text('لم يتم وضع الدبوس بعد'), findsOneWidget);
    expect(tester.widget<PrimaryButton>(find.byType(PrimaryButton)).enabled, isFalse);

    await tester.enterText(
      find.byKey(const ValueKey<String>('picker-map-search')),
      'التحرير',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('picker-map-result-0')));
    await tester.pumpAndSettle();

    expect(find.text('لم يتم وضع الدبوس بعد'), findsNothing);
    expect(tester.widget<PrimaryButton>(find.byType(PrimaryButton)).enabled, isTrue);

    await tester.tap(find.text('تأكيد الموقع'));
    await tester.pumpAndSettle();

    final Text result = tester.widget<Text>(find.byKey(const ValueKey<String>('picker-result')));
    expect(result.data, contains('شارع التحرير'));
  });

  testWidgets('an empty map search explains itself and keeps the map usable',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester, locationService: const _SearchLocation());

    await tester.tap(find.byKey(const ValueKey<String>('picker-view-map')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('picker-map-search')),
      'شارع التحرير',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.textContaining('لا نتائج'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('picker-map')), findsOneWidget);
  });

  testWidgets('dismissing the sheet returns nothing', (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester);

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('location-picker-sheet')), findsNothing);
    expect(find.text('none'), findsOneWidget);
  });
}
