import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_menu_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden/golden_harness.dart';

/// Does a cook actually create a dish, and does what she created carry a unit
/// and a section?
///
/// The 25 Dec finding was that «احفظ» closed the sheet and sent nothing: the
/// unit was never set and never asked for. This drives the real screen, fills
/// the real sheet, and reads the draft that reached the repository — the only
/// evidence that answers the question.
class _Recorder extends DemoKitchenRepository {
  _Recorder({this.sections = const <String>[]});

  final List<String> sections;
  final List<KitchenDishDraft> saved = <KitchenDishDraft>[];

  @override
  Future<List<String>> dishSections() async => sections;

  @override
  Future<KitchenDish> saveDish(KitchenDishDraft draft) async {
    saved.add(draft);
    return super.saveDish(draft);
  }
}

Future<KitchenDishDraft> _addDish(WidgetTester tester, _Recorder repo) async {
  useGoldenScreen(tester, width: 390, height: 1200);
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(goldenApp(const CookMenuScreen(), container: container));
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));

  await tester.tap(find.byKey(const ValueKey<String>('cook-add-dish')));
  await tester.pumpAndSettle();

  expect(find.byKey(const ValueKey<String>('cook-dish-name')), findsOneWidget,
      reason: 'the add-dish sheet did not open');

  await tester.enterText(find.byKey(const ValueKey<String>('cook-dish-name')), 'كشري');
  await tester.enterText(find.byKey(const ValueKey<String>('cook-dish-price')), '60');
  await tester.enterText(find.byKey(const ValueKey<String>('cook-dish-prep')), '25');
  await tester.pumpAndSettle();

  final Finder unit = find.byKey(const ValueKey<String>('cook-dish-unit'));
  expect(unit, findsOneWidget, reason: 'there is no unit picker');
  await tester.tap(unit);
  await tester.pumpAndSettle();
  await tester.tap(find.text('كيلو').last);
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const ValueKey<String>('cook-dish-save')));
  await tester.pumpAndSettle();

  expect(repo.saved, hasLength(1),
      reason: '«احفظ» did not send a dish to the repository');
  return repo.saved.single;
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    await initializeDateFormatting('ar', null);
  });

  testWidgets('with the sections list loaded, the dish carries both',
      (WidgetTester tester) async {
    final KitchenDishDraft draft = await _addDish(
        tester, _Recorder(sections: const <String>['أكل بيتي', 'حلو']));

    expect(draft.unit.trim(), 'كيلو');
    expect(draft.section.trim(), 'أكل بيتي',
        reason: 'the first section on the admin list is what a new dish gets');
    expect(draft.prepMinutes, 25);
  });

  testWidgets('with no sections list, the dish is saved with an empty section',
      (WidgetTester tester) async {
    final KitchenDishDraft draft = await _addDish(tester, _Recorder());

    expect(draft.unit.trim(), 'كيلو', reason: 'the unit is picked by hand and holds');
    expect(draft.section.trim(), isEmpty,
        reason: 'nothing picks a section when the list is empty, and nothing '
            'refuses the save either — `kitchen_dishes.section` is a foreign '
            'key to `dish_sections(name)`, so this insert is what production '
            'refuses');
  });
}
