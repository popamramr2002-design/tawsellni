@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_filter.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_filter_sheet.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden_harness.dart';

/// The filter sheet at 360 × 800: the chips the customer presses.
///
/// A widget test can prove the chips exist; only the image proves the Arabic
/// labels, the selected state and the two buttons read as one sheet rather than
/// a wall of words.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
  });

  testWidgets('the sheet with a category and a ceiling already chosen',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    await tester.pumpWidget(
      goldenApp(
        Scaffold(
          body: KitchenFilterSheet(
            initial: const KitchenBrowseFilter(
              categories: <String>{'محشي وورق عنب'},
              maxPrice: 100,
            ),
            kitchens: const <Kitchen>[
              Kitchen(id: 'k1', name: 'مطبخ أم سلمى', area: 'فيصل'),
              Kitchen(id: 'k2', name: 'مطبخ حنان', area: 'فيصل'),
            ],
          ),
        ),
        container: ProviderContainer(
          overrides: <Override>[
            dishSectionsProvider.overrideWith((Ref ref) async => const <String>[
                  'أكل بيتي جاهز',
                  'محشي وورق عنب',
                  'لحوم وطيور',
                  'حلويات شرقية',
                ]),
            dishUnitsProvider.overrideWith((Ref ref) async => const <String>['كيلو', 'طبق', 'صينية']),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(
      find.byType(KitchenFilterSheet),
      matchesGoldenFile('baselines/kitchen_filter_sheet.png'),
    );
  });
}
