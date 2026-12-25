@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_hours_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden_harness.dart';

/// Her week, on its own screen. The read is overridden with a resolved value:
/// a golden is for the pixels, and the read has its own tests.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    await initializeDateFormatting('ar', null);
  });

  for (final double width in <double>[360, 390]) {
    testWidgets('cook hours at $width', (WidgetTester tester) async {
      useGoldenScreen(tester, width: width, height: 844);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          myKitchensProvider.overrideWith((Ref ref) async => <CookKitchen>[
                const CookKitchen(
                  id: 'k-1',
                  name: 'مطبخ أم سلمى',
                  area: 'فيصل',
                  isOpen: true,
                  memberRole: 'owner',
                ),
              ]),
          myKitchenHoursProvider('k-1')
              .overrideWith((Ref ref) async => <KitchenHours>[
                    for (int day = 0; day < 6; day++)
                      if (day != 5)
                        KitchenHours(
                            weekday: day,
                            opensMinutes: 10 * 60,
                            closesMinutes: 23 * 60),
                    const KitchenHours(
                        weekday: 5,
                        opensMinutes: 14 * 60,
                        closesMinutes: 2 * 60),
                  ]),
        ],
      );
      addTearDown(container.dispose);
      await tester
          .pumpWidget(goldenApp(const CookHoursScreen(), container: container));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await expectLater(
        find.byType(CookHoursScreen),
        matchesGoldenFile('baselines/cook_hours_${width.toInt()}.png'),
      );
    });
  }
}
