import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/theme/fonts.dart';
import 'package:tawsellni/core/theme/theme_controller.dart';
import 'package:tawsellni/core/theme/theme_settings.dart';
import 'package:tawsellni/core/theme/tier_palette.dart';
import 'package:tawsellni/core/widgets/tier_badge.dart';

/// Phase A — Step 5: font family / scale binding and the tier palette.
void main() {
  setUp(() {
    ThemeSettings.fontFamily = null;
    ThemeSettings.fontScale = null;
    TierColorSettings.reset();
  });

  tearDown(() {
    ThemeSettings.fontFamily = null;
    ThemeSettings.fontScale = null;
    TierColorSettings.reset();
  });

  group('ThemeController', () {
    test('starts on Tajawal at 100%', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final ThemePreferences prefs = container.read(themePreferencesProvider);
      expect(prefs.fontFamily, 'Tajawal');
      expect(prefs.fontScale, 1);
      expect(prefs.isDefault, isTrue);
    });

    test('reads the remote row when it exists', () {
      // A row saved while Cairo still shipped: the family is no longer bundled,
      // so the row is honoured but renders in the brand face.
      ThemeSettings.fontFamily = 'Cairo';
      ThemeSettings.fontScale = 1.15;
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final ThemePreferences prefs = container.read(themePreferencesProvider);
      expect(prefs.fontFamily, 'Tajawal');
      expect(prefs.fontScale, 1.15);
      expect(prefs.isDefault, isFalse);
    });

    test('setFontFamily applies a bundled family', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(themePreferencesProvider.notifier).setFontFamily('Tajawal');
      expect(container.read(themePreferencesProvider).fontFamily, 'Tajawal');
    });

    test('a family this build does not ship falls back to Tajawal', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(themePreferencesProvider.notifier).setFontFamily('Almarai');
      expect(AppFonts.isBundled('Almarai'), isFalse);
      expect(container.read(themePreferencesProvider).fontFamily, 'Tajawal');
    });

    test('setFontScale clamps to 85% … 135%', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final ThemeController controller = container.read(themePreferencesProvider.notifier);

      controller.setFontScale(1.2);
      expect(container.read(themePreferencesProvider).fontScale, 1.2);

      controller.setFontScale(9);
      expect(container.read(themePreferencesProvider).safeScale, ThemeSettings.maxFontScale);

      controller.setFontScale(0.1);
      expect(container.read(themePreferencesProvider).safeScale, ThemeSettings.minFontScale);
    });

    test('reset returns to the brand defaults', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final ThemeController controller = container.read(themePreferencesProvider.notifier);

      controller.setFontFamily('Cairo');
      controller.setFontScale(1.3);
      controller.reset();

      expect(container.read(themePreferencesProvider).isDefault, isTrue);
    });

    test('the offered list is Tajawal / Cairo / Almarai', () {
      expect(AppFonts.families, <String>['Tajawal', 'Cairo', 'Almarai']);
      expect(AppFonts.defaultFamily, 'Tajawal');
      expect(AppFonts.resolve(null), 'Tajawal');
      expect(AppFonts.resolve('Cairo'), 'Tajawal');
    });
  });

  group('AppTheme binding', () {
    test('font_scale changes the produced TextTheme sizes', () {
      final double base = AppTheme.light().textTheme.bodyMedium!.fontSize!;
      final double scaled = AppTheme.light(fontScale: 1.2).textTheme.bodyMedium!.fontSize!;

      expect(scaled, greaterThan(base));
      expect(scaled, closeTo(base * 1.2, 0.01));
    });

    test('font_family reaches both the ThemeData and the TextTheme', () {
      // Any family string: this is about the plumbing, not about a shipped face.
      final theme = AppTheme.light(fontFamily: 'Almarai');
      expect(theme.textTheme.bodyMedium!.fontFamily, 'Almarai');
      expect(theme.textTheme.titleLarge!.fontFamily, 'Almarai');
    });

    test('dark and adminDark accept the same typography', () {
      expect(AppTheme.dark(fontFamily: 'Almarai').textTheme.bodyMedium!.fontFamily, 'Almarai');
      expect(AppTheme.adminDark(fontScale: 1.1).textTheme.bodyMedium!.fontSize, greaterThan(0));
    });

    test('the default still uses Tajawal', () {
      expect(AppTheme.light().textTheme.bodyMedium!.fontFamily, 'Tajawal');
    });
  });

  group('tier palette', () {
    test('defaults are the fixed brand semantics', () {
      expect(TierColors.defaults.intraBg, AppColors.intraBg);
      expect(TierColors.defaults.interFg, AppColors.interFg);
      expect(TierColors.defaults.travelBg, AppColors.travelBg);
      expect(TierColorSettings.current, TierColors.defaults);
    });

    test('apply changes what the badge reads, reset restores it', () {
      const Color custom = Color(0xFF123456);
      TierColorSettings.apply(TierColors.defaults.copyWith(intraBg: custom));

      expect(TierColorSettings.current.backgroundFor(RideTier.intra), custom);
      expect(TierColorSettings.current.backgroundFor(RideTier.travel), AppColors.travelBg);

      TierColorSettings.reset();
      expect(TierColorSettings.current, TierColors.defaults);
    });

    test('TierBadge.tier follows the palette', () {
      const Color custom = Color(0xFF654321);
      TierColorSettings.apply(TierColors.defaults.copyWith(travelBg: custom));

      final TierBadge badge = TierBadge.tier(RideTier.travel, animate: false);
      expect(badge.background, custom);
      expect(badge.label, 'بين المحافظات');
    });

    test('the named constructors follow the active theme', () {
      // They used to be `const` and pinned to the old light-mode chip colours,
      // which is exactly what made a tier badge a bright patch in dark mode.
      expect(TierBadge.intra().background, AppColors.intraBg);
      expect(TierBadge.inter().background, AppColors.interBg);
      expect(TierBadge.travel().background, AppColors.travelBg);

      final Color lightIntra = AppColors.intraBg;
      AppColors.setDark(true);
      expect(TierBadge.intra().background, AppColors.intraBg);
      expect(TierBadge.intra().background, isNot(lightIntra));
      AppColors.setDark(false);
      expect(TierBadge.intra().background, lightIntra);
    });
  });
}
