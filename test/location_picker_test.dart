import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' show LocationPermission;
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/services/location_service.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rides/data/address_search_service.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/presentation/widgets/location_picker_sheet.dart';

import 'support/ride_harness.dart';

/// Page that opens the picker and shows whatever it returned, so a test can
/// assert both the sheet and its result.
class _Launcher extends StatefulWidget {
  const _Launcher({this.searchService});

  final AddressSearchService? searchService;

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
                  searchService: widget.searchService,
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

/// Geolocation double: reports a denied permission but a usable GPS switch.
class _DeniedLocation extends LocationService {
  const _DeniedLocation();

  @override
  Future<bool> hasPermission() async => false;

  @override
  Future<bool> isServiceEnabled() async => true;

  @override
  Future<LocationPermission> permission() async => LocationPermission.denied;

  @override
  Future<GeoPoint> currentPosition() async => throw StateError('no device');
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

class _BrokenLocation extends LocationService {
  const _BrokenLocation();

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<bool> isServiceEnabled() async => true;

  @override
  Future<LocationPermission> permission() async => LocationPermission.whileInUse;

  @override
  Future<GeoPoint> currentPosition() async => throw StateError('plugin missing');
}

/// A geocode double that answers the way the real service does when the
/// lookup fails: [reverseGeocodeOrNull] says null, and [reverseGeocode] turns
/// that null into «موقع على الخريطة».
class _PlaceholderLocation extends LocationService {
  const _PlaceholderLocation();

  @override
  Future<List<GeoPoint>> searchAddress(String query) async => const <GeoPoint>[];

  @override
  Future<String?> reverseGeocodeOrNull(double lat, double lng) async => null;
}

/// A search-service double: no Nominatim on the test host.
class _FakeSearchService extends AddressSearchService {
  _FakeSearchService(this.results);

  final List<SearchResult> results;

  @override
  Future<List<SearchResult>> searchOnce(String query) async => results;
}

Future<void> _open(
  WidgetTester tester, {
  LocationService? locationService,
  AddressSearchService? searchService,
}) async {
  await tester.pumpWidget(
    rideApp(_Launcher(searchService: searchService), rideContainer(locationService: locationService)),
  );
  await tester.tap(find.byKey(const ValueKey<String>('open-picker')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('using the current location reports a device without permission',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(tester, locationService: const _DeniedLocation());

    await tester.tap(find.text('استخدام موقعي الحالي'));
    await tester.pumpAndSettle();

    // A refusal now opens the dialog that explains the permission and holds
    // the settings shortcut (19cb799), not a bare inline error.
    expect(
      find.byKey(const ValueKey<String>('picker-location-permission-dialog')),
      findsOneWidget,
    );
    expect(find.textContaining('الموقع'), findsWidgets);

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('picker-location-permission-dialog')), findsNothing);
    expect(find.byKey(const ValueKey<String>('location-picker-sheet')), findsOneWidget);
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

  testWidgets('the map searches, pins the result and confirms it',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(
      tester,
      locationService: const _SearchLocation(
        found: <GeoPoint>[GeoPoint(lat: 30.0444, lng: 31.2357, address: 'شارع التحرير')],
      ),
      searchService: _FakeSearchService(<SearchResult>[
        SearchResult(displayName: 'شارع التحرير', lat: 30.0444, lng: 31.2357),
      ]),
    );

    expect(find.byKey(const ValueKey<String>('picker-map')), findsOneWidget);
    expect(find.textContaining('لم يتم وضع الدبوس بعد'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('picker-map-search')),
      'التحرير',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('picker-map-result-nominatim-0')));
    await tester.pumpAndSettle();

    expect(find.textContaining('لم يتم وضع الدبوس بعد'), findsNothing);

    await tester.tap(find.text('تأكيد الموقع'));
    await tester.pumpAndSettle();

    final Text result = tester.widget<Text>(find.byKey(const ValueKey<String>('picker-result')));
    expect(result.data, contains('شارع التحرير'));
  });

  testWidgets('a failed reverse geocode keeps the address the rider picked',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(
      tester,
      locationService: const _PlaceholderLocation(),
      searchService: _FakeSearchService(<SearchResult>[
        SearchResult(
          displayName: 'ناصر الثورة فيصل, الجيزة, 12549, مصر',
          lat: 30.0175,
          lng: 31.2011,
        ),
      ]),
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('picker-map-search')),
      'فيصل الجيزة',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('picker-map-result-nominatim-0')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('تأكيد الموقع'));
    await tester.pumpAndSettle();

    final Text result = tester.widget<Text>(find.byKey(const ValueKey<String>('picker-result')));
    expect(result.data, contains('ناصر الثورة فيصل'));
    expect(result.data, isNot(contains('موقع على الخريطة')));
  });

  testWidgets('an empty map search explains itself and keeps the map usable',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await _open(
      tester,
      searchService: _FakeSearchService(const <SearchResult>[]),
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('picker-map-search')),
      'xyzxyz',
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
