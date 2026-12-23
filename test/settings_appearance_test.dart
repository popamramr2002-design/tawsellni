import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/theme/theme_providers.dart';
import 'package:tawsellni/core/theme/theme_tokens.dart';
import 'package:tawsellni/features/profile/presentation/settings_screen.dart';

/// The appearance section: mode + the two colour choices, both persisted.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('the mode and the colours are chosen on /settings',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(SettingsScreen.screenKey)), findsOneWidget);

    // Four themes, and a light / dark / system control under them.
    for (final ThemeSpec spec in ThemeRegistry.all) {
      expect(find.byKey(ValueKey<String>('settings-theme-${spec.id}')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey<String>('settings-theme-mode-system')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('settings-theme-mode-dark')));
    await tester.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(AppearancePreference.mode, ThemeMode.dark);

    await tester.tap(find.byKey(const ValueKey<String>('settings-theme-olive')));
    await tester.pumpAndSettle();
    expect(container.read(themeIdProvider), 'olive');
    expect(AppearancePreference.themeId, 'olive');
    expect(ThemeRegistry.activeId, 'olive');

    // Back to the owner's default — whatever the default is, not the id it
    // used to be. Tapping a hard-coded id made this test assert the old brief.
    await tester.tap(
      find.byKey(ValueKey<String>('settings-theme-${ThemeRegistry.defaultId}')),
    );
    await tester.pumpAndSettle();
    expect(container.read(themeIdProvider), ThemeRegistry.defaultId);
    expect(ThemeRegistry.activeId, ThemeRegistry.defaultId);
  });

  testWidgets('a dark theme keeps every settings row readable',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await AppearancePreference.saveMode(ThemeMode.dark);
    AppColors.setDark(true);
    addTearDown(() {
      AppearancePreference.reset();
      AppColors.setDark(false);
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.dark,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The reported bug: text swallowed by its own background in dark mode.
    // Every explicit text colour must differ from the painted surfaces.
    final Iterable<Text> texts = tester.widgetList<Text>(find.byType(Text));
    for (final Text text in texts) {
      final Color? color = text.style?.color;
      if (color == null) continue;
      expect(color, isNot(AppColors.background));
      expect(color, isNot(AppColors.surface));
    }
    for (final String label in <String>['إعدادات الأمان', 'جهات الطوارئ', 'الشكل']) {
      expect(find.text(label), findsWidgets);
    }
    expect(tester.takeException(), isNull);
  });
}
