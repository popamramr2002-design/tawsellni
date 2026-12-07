import 'package:flutter_test/flutter_test.dart';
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

/// A search double: no geocoder on the test host.
class _SearchLocation extends LocationService {
  const _SearchLocation({this.found = const <GeoPoint>[]});

  final List<GeoPoint> found;

  @override
  Future<List<GeoPoint>> searchAddress(String query) async => found;

  @override
  Future<String> reverseGeocode(double lat, double lng) async => '';
}

Future<void> _open(WidgetTester tester, {LocationService? locationService}) async {
  await tester.pumpWidget(
    rideApp(const _Launcher(), rideContainer(locationService: locationService)),
  );
  await tester.tap(find.byKey(const ValueKey<String>('open-picker')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the map tab searches, pins the result and confirms it',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(
      tester,
      locationService: const _SearchLocation(
        found: <GeoPoint>[GeoPoint(lat: 30.0444, lng: 31.2357, address: 'شارع التحرير')],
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

    await tester.tap(find.byKey(const ValueKey<String>('picker-map-result-nominatim-0')));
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
