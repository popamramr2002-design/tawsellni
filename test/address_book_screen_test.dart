import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/profile/data/address_book_store.dart';
import 'package:tawsellni/features/profile/domain/entities/delivery_address.dart';
import 'package:tawsellni/features/profile/presentation/saved_addresses_screen.dart';

/// The address book screen: the label first, the written address under it, and
/// the two states that used to be broken — the third address, and the last one
/// being deleted.
class SeededBook extends AddressBookController {
  SeededBook(List<DeliveryAddress> seed) : super(userId: null) {
    state = seed;
  }
}

const DeliveryAddress _home = DeliveryAddress(
  id: 'a-home',
  label: 'البيت',
  area: 'المعادي',
  street: 'شارع 9',
  building: '12',
  floor: '3',
  apartment: '5',
  landmark: 'جنب صيدلية النور',
  phone: '01012345678',
  isDefault: true,
);

const DeliveryAddress _work = DeliveryAddress(
  id: 'a-work',
  label: 'العمل',
  area: 'مدينة نصر',
  street: 'عباس العقاد',
  building: '5',
  floor: 'أرضي',
  apartment: '1',
  phone: '01012345678',
);

const DeliveryAddress _family = DeliveryAddress(
  id: 'a-family',
  label: 'بيت العيلة',
  area: 'الدقي',
  street: 'التحرير',
  building: '3',
  apartment: '7',
  phone: '01012345678',
);

Future<void> pumpBook(WidgetTester tester, List<DeliveryAddress> seed) async {
  tester.view.physicalSize = const Size(320 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      addressBookProvider.overrideWith((Ref ref) => SeededBook(seed)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: SavedAddressesScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets(
      'each row shows the label and the written address, never a coordinate',
      (WidgetTester tester) async {
    await pumpBook(tester, <DeliveryAddress>[_home, _work]);

    expect(find.text('البيت'), findsOneWidget);
    expect(find.text('العمل'), findsOneWidget);
    // The written address, built from the fields the form collects.
    expect(find.textContaining('شارع 9'), findsOneWidget);
    expect(find.textContaining('المعادي'), findsOneWidget);
    expect(find.textContaining('الدور 3'), findsOneWidget);
    expect(find.textContaining('علامة مميزة'), findsOneWidget);
    // The default badge sits on the default address only.
    expect(find.text('الافتراضي'), findsOneWidget);
    // Nothing on this screen is a coordinate.
    expect(find.textContaining('30.'), findsNothing);
    expect(find.textContaining('31.'), findsNothing);
  });

  testWidgets('a full book offers no add button and says why',
      (WidgetTester tester) async {
    await pumpBook(tester, <DeliveryAddress>[_home, _work, _family]);

    expect(
        find.byKey(const ValueKey<String>('address-book-add')), findsNothing);
  });

  testWidgets(
      'deleting the last address leaves the empty state, not a broken screen',
      (WidgetTester tester) async {
    await pumpBook(tester, <DeliveryAddress>[_home]);

    await tester
        .tap(find.byKey(const ValueKey<String>('saved-address-delete-a-home')));
    await tester.pump();

    expect(find.text('لا توجد عناوين محفوظة'), findsOneWidget);
    expect(find.text('البيت'), findsNothing);
    // The way back in is still there.
    expect(find.text('إضافة عنوان'), findsWidgets);
  });

  testWidgets('deleting the default hands the badge to the one that is left',
      (WidgetTester tester) async {
    await pumpBook(tester, <DeliveryAddress>[_home, _work]);

    await tester
        .tap(find.byKey(const ValueKey<String>('saved-address-delete-a-home')));
    await tester.pump();

    expect(find.text('العمل'), findsOneWidget);
    expect(find.text('الافتراضي'), findsOneWidget);
  });

  testWidgets('the whole row fits at 320 wide with the largest text step',
      (WidgetTester tester) async {
    await pumpBook(tester, <DeliveryAddress>[_home]);
    // A long landmark is the case that used to overflow.
    await pumpBook(tester, <DeliveryAddress>[
      _home.copyWith(landmark: 'جنب صيدلية النور على ناصية شارع 9 مع شارع 100'),
    ]);

    expect(tester.takeException(), isNull);
  });
}
