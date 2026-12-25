import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/theme/theme_providers.dart';
import 'package:tawsellni/core/widgets/appearance_controls.dart';

/// The appearance controls are one widget each, and they save.
///
/// The bug this guards: four screens offered dark mode and only the settings
/// screen wrote it down, so a choice made anywhere else was gone after a
/// restart. The same was true of the text size, which was never saved at all.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('the dark switch saves the mode it paints',
      (WidgetTester tester) async {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: const Scaffold(body: DarkModeSwitch()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('appearance-dark-mode')));
    await tester.pumpAndSettle();

    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(AppearancePreference.mode, ThemeMode.dark);
  });

  testWidgets('the text slider shows the saved size, not 100% every launch',
      (WidgetTester tester) async {
    await TextScalePreference.save(1.2);
    addTearDown(() => TextScalePreference.save(1));

    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: TextScaleSlider()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The provider starts from the stored value, and the row says so.
    expect(container.read(textScaleProvider), 1.2);
    expect(find.text('120%'), findsOneWidget);
  });

  test('the text size is clamped to the slider and survives a reload', () async {
    await TextScalePreference.save(9);
    expect(TextScalePreference.scale, TextScalePreference.max);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('app_text_scale'), TextScalePreference.max);

    // A fresh boot reads it back rather than starting at 100%.
    await TextScalePreference.load();
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(textScaleProvider), TextScalePreference.max);
  });
}
