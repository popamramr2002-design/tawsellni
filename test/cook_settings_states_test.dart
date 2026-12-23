import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_settings_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The four states of her shop settings.
///
/// Every edit goes to the operator, so the screen's job is to say which of four
/// things is happening — nothing waiting, waiting, refused, or landed — and to
/// keep showing the live values until a change is approved.
class _Requests extends DemoKitchenRepository {
  _Requests(this.requests);

  final List<KitchenChangeRequest> requests;

  @override
  Future<List<KitchenChangeRequest>> myKitchenChangeRequests() async => requests;
}

void main() {
  Future<void> pump(WidgetTester tester, List<KitchenChangeRequest> requests) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppColors.applyTheme(AppColors.tokens);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          kitchenRepositoryProvider.overrideWithValue(_Requests(requests)),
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
          home: CookSettingsScreen(),
        ),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  KitchenChangeRequest request(
    KitchenChangeStatus status, {
    String? note,
    Duration age = const Duration(hours: 3),
  }) =>
      KitchenChangeRequest(
        id: 'r1',
        kitchenId: 'kitchen-umm-salma',
        status: status,
        payload: const <String, dynamic>{'name': 'مطبخ الوعد', 'area': 'فيصل'},
        adminNote: note,
        submittedAt: DateTime.now().subtract(age),
      );

  testWidgets('nothing waiting: the form, with the live values', (WidgetTester tester) async {
    await pump(tester, const <KitchenChangeRequest>[]);
    expect(find.byKey(const ValueKey<String>('cook-settings-name')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-settings-submit')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-settings-waiting')), findsNothing);
    expect(find.byKey(const ValueKey<String>('cook-settings-rejected')), findsNothing);
  });

  testWidgets('nothing changed: the save button is dead, not a message about a cart',
      (WidgetTester tester) async {
    await pump(tester, const <KitchenChangeRequest>[]);
    FilledButton save() =>
        tester.widget<FilledButton>(find.byKey(const ValueKey<String>('cook-settings-submit')));
    expect(save().onPressed, isNull);
    final EditableText name = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('cook-settings-name')),
        matching: find.byType(EditableText),
      ),
    );
    final String live = name.controller.text;
    // Typing a real change wakes it up.
    await tester.enterText(
      find.byKey(const ValueKey<String>('cook-settings-name')),
      'مطبخ الوعد',
    );
    await tester.pump();
    expect(save().onPressed, isNotNull);
    // And putting the live value back puts it to sleep again, so a saved no-op
    // request cannot be sent at all.
    await tester.enterText(find.byKey(const ValueKey<String>('cook-settings-name')), live);
    await tester.pump();
    expect(save().onPressed, isNull);
  });

  testWidgets('waiting: what is with the operator, and a way to take it back',
      (WidgetTester tester) async {
    await pump(tester, <KitchenChangeRequest>[request(KitchenChangeStatus.pending)]);
    expect(find.byKey(const ValueKey<String>('cook-settings-waiting')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-settings-withdraw')), findsOneWidget);
    // No second request while one is waiting.
    expect(find.byKey(const ValueKey<String>('cook-settings-submit')), findsNothing);
  });

  testWidgets('waiting ten seconds: «حالًا», never a zero-minute plural',
      (WidgetTester tester) async {
    await pump(tester, <KitchenChangeRequest>[
      request(KitchenChangeStatus.pending, age: const Duration(seconds: 10)),
    ]);
    expect(
      find.byKey(const ValueKey<String>('cook-settings-waiting-age-justNow')),
      findsOneWidget,
    );
    // The defect this guards: the minutes plural has no `zero` arm, so calling
    // it here would render «ابعت من 0 دقيقة» on a request sent seconds ago.
    expect(
      find.byKey(const ValueKey<String>('cook-settings-waiting-age-minutes')),
      findsNothing,
    );
  });

  testWidgets('waiting 45 minutes: the minutes plural, counted', (WidgetTester tester) async {
    await pump(tester, <KitchenChangeRequest>[
      request(KitchenChangeStatus.pending, age: const Duration(minutes: 45)),
    ]);
    expect(
      find.byKey(const ValueKey<String>('cook-settings-waiting-age-minutes')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('cook-settings-waiting-age-justNow')),
      findsNothing,
    );
  });

  // The narrowest phone the app supports: a long operator note, a two-word
  // field name and the photo label all have to fit without a clipped row.
  for (final List<KitchenChangeRequest> requests in <List<KitchenChangeRequest>>[
    const <KitchenChangeRequest>[],
    <KitchenChangeRequest>[request(KitchenChangeStatus.pending)],
    <KitchenChangeRequest>[
      request(KitchenChangeStatus.rejected, note: 'الاسم الجديد مش واضح — اكتبيه زي ما هو مكتوب في البطاقة'),
    ],
    <KitchenChangeRequest>[request(KitchenChangeStatus.approved)],
  ]) {
    testWidgets('fits at 320 wide: ${requests.isEmpty ? 'editable' : requests.first.status.name}',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      AppColors.applyTheme(AppColors.tokens);
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            kitchenRepositoryProvider.overrideWithValue(_Requests(requests)),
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
            home: CookSettingsScreen(),
          ),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // A RenderFlex overflow throws in debug, so reaching here without an
      // exception is the assertion: nothing clipped at 320.
      expect(tester.takeException(), isNull);
    });
  }

  group('which line the banner picks', () {
    test('under a minute is «حالًا», including zero and clock skew', () {
      expect(kitchenWaitingAge(Duration.zero), KitchenWaitingAge.justNow);
      expect(kitchenWaitingAge(const Duration(seconds: 59)), KitchenWaitingAge.justNow);
      expect(kitchenWaitingAge(const Duration(seconds: -30)), KitchenWaitingAge.justNow);
    });

    test('a minute up to the hour counts minutes', () {
      expect(kitchenWaitingAge(const Duration(seconds: 60)), KitchenWaitingAge.minutes);
      expect(kitchenWaitingAge(const Duration(minutes: 45)), KitchenWaitingAge.minutes);
      expect(kitchenWaitingAge(const Duration(minutes: 59, seconds: 59)),
          KitchenWaitingAge.minutes);
    });

    test('an hour up to the day counts hours, and a day up counts days', () {
      expect(kitchenWaitingAge(const Duration(hours: 1)), KitchenWaitingAge.hours);
      expect(kitchenWaitingAge(const Duration(hours: 23, minutes: 59)),
          KitchenWaitingAge.hours);
      expect(kitchenWaitingAge(const Duration(hours: 24)), KitchenWaitingAge.days);
      expect(kitchenWaitingAge(const Duration(days: 6)), KitchenWaitingAge.days);
    });
  });

  testWidgets('refused: the operator note, and the form comes back', (WidgetTester tester) async {
    await pump(tester, <KitchenChangeRequest>[
      request(KitchenChangeStatus.rejected, note: 'الاسم الجديد مش واضح'),
    ]);
    expect(find.byKey(const ValueKey<String>('cook-settings-rejected')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-settings-reject-note')), findsOneWidget);
    expect(find.text('الاسم الجديد مش واضح'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-settings-submit')), findsOneWidget);
    // Her own words are in the fields, so the fix is a correction, not a retype.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('cook-settings-name')),
        matching: find.text('مطبخ الوعد'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('landed: a line saying so, and the form for the next change',
      (WidgetTester tester) async {
    await pump(tester, <KitchenChangeRequest>[request(KitchenChangeStatus.approved)]);
    expect(find.byKey(const ValueKey<String>('cook-settings-approved')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-settings-submit')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-settings-waiting')), findsNothing);
  });
}
