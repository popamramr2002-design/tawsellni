@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_owner_entry.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden_harness.dart';

/// The door to the cook's side, in each of its states.
///
/// She is the one who gives up and never comes back, so this block has to say
/// the true thing: no kitchen, waiting, open, or refused with the reason. The
/// baselines are here to make sure a state cannot quietly disappear.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    // `_Pending` prints the day she applied through `Dates`, whose Arabic words
    // come from intl's date symbols: without them the widget throws instead of
    // rendering a date.
    await initializeDateFormatting('ar', null);
  });

  Future<void> pump(
    WidgetTester tester,
    KitchenOwnerStatus status, {
    bool compact = false,
  }) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenOwnerStatusProvider.overrideWith((Ref ref) async => status),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(goldenApp(
      Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: KitchenOwnerEntry(compact: compact),
          ),
        ),
      ),
      container: container,
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('no kitchen: the way in', (WidgetTester tester) async {
    await pump(tester, const KitchenOwnerStatus(state: KitchenOwnerState.none));
    await expectLater(
      find.byType(KitchenOwnerEntry),
      matchesGoldenFile('baselines/owner_entry_none.png'),
    );
  });

  testWidgets('pending: what she sent and when', (WidgetTester tester) async {
    await pump(
      tester,
      KitchenOwnerStatus(
        state: KitchenOwnerState.pending,
        submittedAt: DateTime(2026, 12, 20),
      ),
    );
    await expectLater(
      find.byType(KitchenOwnerEntry),
      matchesGoldenFile('baselines/owner_entry_pending.png'),
    );
  });

  testWidgets('approved: her kitchen, with a way in',
      (WidgetTester tester) async {
    await pump(
      tester,
      const KitchenOwnerStatus(
        state: KitchenOwnerState.approved,
        kitchenId: 'k-1',
        kitchenName: 'مطبخ أم ياسين',
      ),
    );
    await expectLater(
      find.byType(KitchenOwnerEntry),
      matchesGoldenFile('baselines/owner_entry_approved.png'),
    );
  });

  testWidgets('rejected: the reason and a way to fix it',
      (WidgetTester tester) async {
    await pump(
      tester,
      const KitchenOwnerStatus(
        state: KitchenOwnerState.rejected,
        note: 'صورة البطاقة مش واضحة، ارفعيها تاني.',
      ),
    );
    await expectLater(
      find.byType(KitchenOwnerEntry),
      matchesGoldenFile('baselines/owner_entry_rejected.png'),
    );
  });
}
