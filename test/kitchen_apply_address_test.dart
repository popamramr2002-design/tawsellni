import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/services/location_service.dart';
import 'package:tawsellni/core/widgets/buttons.dart';
import 'package:tawsellni/core/widgets/map_canvas.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_apply_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The 12:32 defect: a pin at 31.20841, 30.07147 (Kit Kat, Alexandria) sitting
/// next to an address field that read «شرم الشيخ …». Moving the pin wrote
/// nothing, so the form carried two different places at once.
class _FakeGeocoder extends LocationService {
  _FakeGeocoder({this.address, this.neverAnswers = false});

  final String? address;
  final bool neverAnswers;
  final Completer<String?> _gate = Completer<String?>();
  int calls = 0;
  double? lastLat;
  double? lastLng;

  @override
  Future<String?> reverseGeocodeOrNull(double lat, double lng) {
    calls++;
    lastLat = lat;
    lastLng = lng;
    if (neverAnswers) return _gate.future;
    return Future<String?>.value(address);
  }

  void answer(String? value) => _gate.complete(value);
}

Future<void> pumpForm(WidgetTester tester, LocationService geocoder) async {
  tester.view.physicalSize = const Size(1200, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        kitchenLocationServiceProvider.overrideWithValue(geocoder),
      ],
      child: const MaterialApp(
        locale: Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: CookApplyScreen(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void tapMap(WidgetTester tester, double lat, double lng) {
  final MapCanvas map = tester.widget<MapCanvas>(
    find.byKey(const ValueKey<String>('cook-pin-map')),
  );
  map.onTap!(GeoPoint(lat: lat, lng: lng));
}

String streetText(WidgetTester tester) => tester
    .widget<EditableText>(find.descendant(
      of: find.byKey(const ValueKey<String>('cook-street')),
      matching: find.byType(EditableText),
    ))
    .controller
    .text;

void main() {
  testWidgets('a moved pin clears the old address, says it is looking, then writes the new one',
      (WidgetTester tester) async {
    final _FakeGeocoder geocoder = _FakeGeocoder(
      address: 'شارع الجيش، كيت كات، الإسكندرية',
      neverAnswers: true,
    );
    await pumpForm(tester, geocoder);

    // What he saw: an address that has nothing to do with the pin.
    await tester.enterText(
      find.byKey(const ValueKey<String>('cook-street')),
      'شرم الشيخ، رأس أم سد، جنوب سيناء',
    );
    await tester.pump();

    tapMap(tester, 31.20841, 30.07147);
    await tester.pump();

    // The stale address is gone before the geocoder answers.
    expect(streetText(tester), isEmpty);
    expect(find.byKey(const ValueKey<String>('cook-address-fetching')), findsOneWidget);

    geocoder.answer('شارع الجيش، كيت كات، الإسكندرية');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(geocoder.calls, 1);
    expect(geocoder.lastLat, 31.20841);
    expect(geocoder.lastLng, 30.07147);
    expect(streetText(tester), 'شارع الجيش، كيت كات، الإسكندرية');
    expect(find.byKey(const ValueKey<String>('cook-address-fetching')), findsNothing);
    expect(find.byKey(const ValueKey<String>('cook-address-lookup-failed')), findsNothing);
  });

  testWidgets('a geocoder with nothing leaves an empty field and says why',
      (WidgetTester tester) async {
    await pumpForm(tester, _FakeGeocoder(address: null));
    await tester.enterText(
      find.byKey(const ValueKey<String>('cook-street')),
      'عنوان قديم مالوش لازمة',
    );
    await tester.pump();

    tapMap(tester, 31.20841, 30.07147);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(streetText(tester), isEmpty);
    expect(find.byKey(const ValueKey<String>('cook-address-lookup-failed')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-address-fetching')), findsNothing);
  });

  testWidgets('no coordinates in front of a cook', (WidgetTester tester) async {
    await pumpForm(tester, _FakeGeocoder(address: 'شارع الجيش، الإسكندرية'));
    tapMap(tester, 31.20841, 30.07147);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey<String>('cook-pin-chosen')), findsOneWidget);
    expect(find.textContaining('31.20841'), findsNothing);
    expect(find.textContaining('30.07147'), findsNothing);
  });

  testWidgets('the line names what is missing, and shrinks as she fills it',
      (WidgetTester tester) async {
    await pumpForm(tester, _FakeGeocoder(address: 'شارع الجيش، الإسكندرية'));

    String incomplete() => tester
        .widget<Text>(find.byKey(const ValueKey<String>('cook-form-incomplete')))
        .data!;

    // Nothing filled: all six, in the order the form asks for them.
    expect(incomplete(), contains('اسمك'));
    expect(incomplete(), contains('رقم الواتساب'));
    expect(incomplete(), contains('المنطقة'));
    expect(incomplete(), contains('عنوان البيت'));
    expect(incomplete(), contains('مكان المطبخ على الخريطة'));
    expect(incomplete(), contains('الأكلات'));

    await tester.enterText(find.byKey(const ValueKey<String>('cook-name')), 'أم سلمى');
    await tester.enterText(find.byKey(const ValueKey<String>('cook-phone')), '01148414661');
    await tester.enterText(find.byKey(const ValueKey<String>('cook-area')), 'فيصل');
    await tester.pump();

    // The three she just filled are gone from the sentence, the rest stay.
    expect(incomplete(), isNot(contains('اسمك')));
    expect(incomplete(), isNot(contains('رقم الواتساب')));
    expect(incomplete(), isNot(contains('المنطقة')));
    expect(incomplete(), contains('عنوان البيت'));
    expect(incomplete(), contains('مكان المطبخ على الخريطة'));

    // The pin writes the address, so only the pin's own line and the dishes
    // are left — never the address it just filled.
    tapMap(tester, 31.20841, 30.07147);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(incomplete(), isNot(contains('عنوان البيت')));

    await tester.enterText(find.byKey(const ValueKey<String>('cook-cooks')), 'محشي وكشري');
    await tester.pump();
    // Everything is filled: the line is gone. The button is still held back by
    // the food-safety declaration (20270205) - an application whose words she
    // never agreed to is not a complete application - and accepting it releases
    // the button.
    expect(find.byKey(const ValueKey<String>('cook-form-incomplete')), findsNothing);
    expect(
      tester.widget<PrimaryButton>(find.byKey(const ValueKey<String>('cook-submit'))).onPressed,
      isNull,
      reason: 'the declaration is required, not decorative',
    );

    await tester.tap(find.byKey(const ValueKey<String>('cook-declaration')));
    await tester.pump();

    final PrimaryButton button =
        tester.widget<PrimaryButton>(find.byKey(const ValueKey<String>('cook-submit')));
    expect(button.onPressed, isNotNull);
  });
}
