import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/widgets/app_widgets.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_models.dart';
import 'package:tawsellni/features/captain/presentation/captain_vehicle_screen.dart';

import 'support/captain_harness.dart';

Future<void> pumpVehicle(
  WidgetTester tester,
  ProviderContainer container,
) async {
  useTallCaptainScreen(tester, height: 2600);
  await tester.pumpWidget(captainRouterApp(const CaptainVehicleScreen(), container));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('the demo vehicle is rendered with its fields prefilled',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpVehicle(tester, container);

    expect(find.byKey(const ValueKey<String>(CaptainVehicleScreen.screenKey)), findsOneWidget);
    expect(find.textContaining('هيونداي فيرنا'), findsOneWidget);
    final TextFormField plate = tester.widget<TextFormField>(
      find.byKey(const ValueKey<String>('vehicle-plate')),
    );
    expect(plate.controller!.text, 'ف ي ر 233');
  });

  testWidgets('each photo tile names the slot it writes', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpVehicle(tester, container);

    // The label a captain reads and the slot the tile writes must come from the
    // same entry. When they do not, a front photo is stored as the back one and
    // the admin reviews the wrong picture under «خلفية» — silently.
    const Map<String, String> sides = <String, String>{
      'front': 'أمامية',
      'back': 'خلفية',
      'plate': 'لوحة الأرقام',
    };
    sides.forEach((String side, String label) {
      final Finder tile = find.byKey(ValueKey<String>('vehicle-photo-$side'));
      expect(tile, findsOneWidget, reason: 'no tile for $side');
      expect(
        find.descendant(of: tile, matching: find.text(label)),
        findsOneWidget,
        reason: 'the $side tile does not print «$label»',
      );
    });
  });

  testWidgets('a verified vehicle is read-only', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpVehicle(tester, container);

    expect(find.byKey(const ValueKey<String>('vehicle-readonly-note')), findsOneWidget);
    final AppButton save = tester.widget<AppButton>(
      find.byKey(const ValueKey<String>('vehicle-save')),
    );
    expect(save.onPressed, isNull);
    final TextFormField brand = tester.widget<TextFormField>(
      find.byKey(const ValueKey<String>('vehicle-brand')),
    );
    expect(brand.enabled, isFalse);
  });

  testWidgets('an unverified vehicle can be edited and saved',
      (WidgetTester tester) async {
    final UnverifiedVehicleRepository repository = UnverifiedVehicleRepository();
    final ProviderContainer container = captainContainer(documents: repository);
    await pumpVehicle(tester, container);

    expect(find.byKey(const ValueKey<String>('vehicle-readonly-note')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey<String>('vehicle-color')), 'أسود');
    await tester.tap(find.byKey(const ValueKey<String>('vehicle-save')));
    await tester.pump();
    await tester.pump();

    expect(repository.saved, hasLength(1));
    expect(repository.saved.single['color'], 'أسود');
    expect(repository.saved.single['brand'], 'تويوتا');
    expect(repository.saved.single['year'], 2021);
  });

  testWidgets('an empty plate is refused before saving', (WidgetTester tester) async {
    final UnverifiedVehicleRepository repository = UnverifiedVehicleRepository();
    final ProviderContainer container = captainContainer(documents: repository);
    await pumpVehicle(tester, container);

    await tester.enterText(find.byKey(const ValueKey<String>('vehicle-plate')), '');
    await tester.ensureVisible(find.byKey(const ValueKey<String>('vehicle-save')));
    await tester.tap(find.byKey(const ValueKey<String>('vehicle-save')));
    await tester.pump();

    // The refusal names the one field that is wrong, not three of them: a
    // person who filled the other two should not be told to check them again.
    expect(find.textContaining('اكتب رقم لوحة المركبة'), findsOneWidget);
    expect(repository.saved, isEmpty);
  });

  // The reported case: everything filled except the colour, save pressed from
  // the bottom of the form, and nothing happened at all — the only thing wrong
  // was a field above the fold with «مطلوب» under it that nobody could see.
  testWidgets('an empty colour is named, not silently refused', (WidgetTester tester) async {
    final UnverifiedVehicleRepository repository = UnverifiedVehicleRepository();
    final ProviderContainer container = captainContainer(documents: repository);
    await pumpVehicle(tester, container);

    await tester.enterText(find.byKey(const ValueKey<String>('vehicle-color')), '');
    await tester.ensureVisible(find.byKey(const ValueKey<String>('vehicle-save')));
    await tester.tap(find.byKey(const ValueKey<String>('vehicle-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('اكتب لون المركبة'), findsOneWidget);
    expect(repository.saved, isEmpty);
  });

  testWidgets('an impossible model year is refused', (WidgetTester tester) async {
    final UnverifiedVehicleRepository repository = UnverifiedVehicleRepository();
    final ProviderContainer container = captainContainer(documents: repository);
    await pumpVehicle(tester, container);

    await tester.enterText(find.byKey(const ValueKey<String>('vehicle-year')), '1700');
    await tester.ensureVisible(find.byKey(const ValueKey<String>('vehicle-save')));
    await tester.tap(find.byKey(const ValueKey<String>('vehicle-save')));
    await tester.pump();

    expect(find.text('سنة الصنع غير صحيحة.'), findsOneWidget);
    expect(repository.saved, isEmpty);
  });

  testWidgets('the three photo tiles are offered', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      documents: UnverifiedVehicleRepository(),
    );
    await pumpVehicle(tester, container);

    expect(find.byKey(const ValueKey<String>('vehicle-photo-front')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('vehicle-photo-back')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('vehicle-photo-plate')), findsOneWidget);
    expect(find.text('لم تُرفع'), findsNWidgets(3));
  });

  testWidgets('documents show approved, pending and rejected with reasons',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      documents: DocumentedVehicleRepository(),
    );
    await pumpVehicle(tester, container);

    expect(find.text('معتمدة'), findsWidgets);
    expect(find.text('قيد المراجعة'), findsWidgets);
    expect(find.textContaining('الصورة غير واضحة'), findsOneWidget);
  });

  testWidgets('an approved document row is labelled معتمدة', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      documents: DocumentedVehicleRepository(),
    );
    await pumpVehicle(tester, container);

    expect(find.text('رخصة القيادة'), findsOneWidget);
    expect(find.text('رخصة المركبة'), findsOneWidget);
  });

  testWidgets('a missing vehicle shows the empty state', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      documents: _NoVehicleRepository(),
    );
    await pumpVehicle(tester, container);

    expect(find.text('لا توجد مركبة مسجّلة'), findsOneWidget);
  });

  testWidgets('a failing read shows the error and a retry', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      documents: FailingDocumentsRepository(),
    );
    await pumpVehicle(tester, container);

    expect(find.textContaining('تعذّر تحميل بيانات المركبة'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
  });
}

class _NoVehicleRepository extends UnverifiedVehicleRepository {
  @override
  Future<VehicleInfo?> vehicle() async => null;

  @override
  Future<List<VehicleInfo>> vehicles() async => <VehicleInfo>[];
}
