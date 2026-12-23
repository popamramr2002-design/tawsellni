import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_owner_entry.dart';

/// The defect this widget answers: a woman with a kitchen, or with an
/// application under review, was shown «افتحي مطبخك» anyway. Each state below
/// is the proof that the start button appears for exactly one of them.
void main() {
  // The app loads these in main(); a widget test has to ask for them, or the
  // pending card's date has no month name to print.
  setUpAll(() async {
    await initializeDateFormatting('ar', null);
    await initializeDateFormatting('en_US', null);
  });

  Future<void> pumpEntry(WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: KitchenOwnerEntry()),
        ),
      ),
    );
    // First frame: the neutral spinner. Then the answer from the repository.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('no kitchen, no application: the start entry', (WidgetTester tester) async {
    DemoKitchenRepository.ownerStatus =
        const KitchenOwnerStatus(state: KitchenOwnerState.none);
    await pumpEntry(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.startKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.pendingKey)), findsNothing);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.approvedKey)), findsNothing);
  });

  testWidgets('under review: the date, and no start button', (WidgetTester tester) async {
    DemoKitchenRepository.ownerStatus = KitchenOwnerStatus(
      state: KitchenOwnerState.pending,
      submittedAt: DateTime(2026, 12, 21, 18, 30),
    );
    await pumpEntry(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.pendingKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.startKey)), findsNothing);
    expect(find.textContaining('21'), findsWidgets);
  });

  testWidgets('approved: her kitchen, and no start button', (WidgetTester tester) async {
    DemoKitchenRepository.ownerStatus = const KitchenOwnerStatus(
      state: KitchenOwnerState.approved,
      kitchenId: 'k1',
      kitchenName: 'مطبخ أم سلمى',
    );
    await pumpEntry(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.approvedKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.startKey)), findsNothing);
    expect(find.text('مطبخ أم سلمى'), findsOneWidget);
  });

  testWidgets('approved but not linked: says so instead of a dead button',
      (WidgetTester tester) async {
    DemoKitchenRepository.ownerStatus =
        const KitchenOwnerStatus(state: KitchenOwnerState.approved);
    await pumpEntry(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>(KitchenOwnerEntry.approvedUnlinkedKey)),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.approvedKey)), findsNothing);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.startKey)), findsNothing);
  });

  testWidgets('rejected: the note and the way back in', (WidgetTester tester) async {
    DemoKitchenRepository.ownerStatus = const KitchenOwnerStatus(
      state: KitchenOwnerState.rejected,
      note: 'الصور مش واضحة',
    );
    await pumpEntry(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.rejectedKey)), findsOneWidget);
    expect(find.textContaining('الصور مش واضحة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.startKey)), findsNothing);
  });

  Future<void> pumpCompact(WidgetTester tester) async {
    await tester.pumpWidget(
      // Not const on purpose: a fresh ProviderScope per pump, so the second
      // test does not read the first one's cached status.
      ProviderScope(
        child: const MaterialApp(
          locale: Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: KitchenOwnerEntry(compact: true)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the invite card keeps its words for a new visitor', (WidgetTester tester) async {
    DemoKitchenRepository.ownerStatus =
        const KitchenOwnerStatus(state: KitchenOwnerState.none);
    await pumpCompact(tester);
    expect(tester.takeException(), isNull);
    // The invitation, then the door.
    expect(find.text('مطبخك على أكل بيتي'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.startKey)), findsOneWidget);
  });

  testWidgets('and drops them for a woman under review', (WidgetTester tester) async {
    DemoKitchenRepository.ownerStatus = KitchenOwnerStatus(
      state: KitchenOwnerState.pending,
      submittedAt: DateTime(2026, 12, 21),
    );
    await pumpCompact(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.pendingKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(KitchenOwnerEntry.startKey)), findsNothing);
    expect(find.text('مطبخك على أكل بيتي'), findsNothing);
  });
}
