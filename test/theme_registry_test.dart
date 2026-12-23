import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/theme_tokens.dart';

/// The theme registry is the contract between the picker, the app and the admin
/// row. These tests keep it honest: the ids never change, an unknown id falls
/// back instead of throwing, and **every** palette ships legible type.
///
/// The thresholds are the ones the brief set: body text 7:1 on its surface,
/// nothing below 4.5:1 for secondary text, the brand colour or a status colour.
void main() {
  group('registry', () {
    test('ships the five themes, with the clear green as the default', () {
      expect(ThemeRegistry.all, hasLength(5));
      expect(
        ThemeRegistry.all.map((ThemeSpec spec) => spec.id),
        <String>['green', 'mocha', 'olive', 'aubergine', 'stone'],
      );
      expect(ThemeRegistry.defaultId, 'green');
      expect(ThemeRegistry.byId(null).id, 'green');
      expect(ThemeRegistry.byId('mocha').nameAr, 'موكا دافئة');
    });

    test('an unknown id falls back to the default instead of throwing', () {
      expect(ThemeRegistry.byId('neon').id, ThemeRegistry.defaultId);
      expect(ThemeRegistry.select('neon'), isFalse);
      expect(ThemeRegistry.activeId, ThemeRegistry.defaultId);
      expect(ThemeRegistry.select('olive'), isTrue);
      expect(ThemeRegistry.activeId, 'olive');
      ThemeRegistry.select(ThemeRegistry.defaultId);
    });

    test('every theme carries a full light and dark set', () {
      for (final ThemeSpec spec in ThemeRegistry.all) {
        expect(spec.light.brightness, Brightness.light, reason: spec.id);
        expect(spec.dark.brightness, Brightness.dark, reason: spec.id);
        expect(spec.forBrightness(Brightness.dark), same(spec.dark));
        expect(spec.forBrightness(Brightness.light), same(spec.light));
      }
    });

    test('a dark palette is a dark palette, not an inverted one', () {
      for (final ThemeSpec spec in ThemeRegistry.all) {
        // The brand colour lightens on dark, and the page stays darker than the
        // cards — an inversion would break both.
        expect(
          spec.dark.primary.computeLuminance(),
          greaterThan(spec.light.primary.computeLuminance()),
          reason: '${spec.id}: primary should lighten in dark mode',
        );
        expect(
          spec.dark.background.computeLuminance(),
          lessThan(spec.dark.surface.computeLuminance()),
          reason: '${spec.id}: cards must sit above the page in dark mode',
        );
        expect(
          spec.dark.text.computeLuminance(),
          greaterThan(0.5),
          reason: '${spec.id}: dark-mode text should be light',
        );
      }
    });
  });

  group('contrast', () {
    for (final ThemeSpec spec in ThemeRegistry.all) {
      for (final ThemeTokens t in <ThemeTokens>[spec.light, spec.dark]) {
        final String where = '${spec.id}/${t.brightness.name}';

        test('$where: body text clears 7:1', () {
          expect(contrastRatio(t.text, t.surface), greaterThanOrEqualTo(7.0),
              reason: '$where text on surface');
          expect(contrastRatio(t.text, t.background), greaterThanOrEqualTo(7.0),
              reason: '$where text on background');
        });

        test('$where: muted text clears 4.5:1', () {
          expect(contrastRatio(t.muted, t.surface), greaterThanOrEqualTo(4.5),
              reason: '$where muted on surface');
          expect(contrastRatio(t.muted, t.background), greaterThanOrEqualTo(4.5),
              reason: '$where muted on background');
        });

        test('$where: the brand colour reads on its surface and on its tint', () {
          expect(contrastRatio(t.primary, t.surface), greaterThanOrEqualTo(4.5),
              reason: '$where primary on surface');
          expect(contrastRatio(t.primary, t.tint), greaterThanOrEqualTo(4.5),
              reason: '$where primary on tint');
          expect(contrastRatio(t.onPrimary, t.primary), greaterThanOrEqualTo(4.5),
              reason: '$where on-primary on primary');
        });

        test('$where: every status colour reads on the surface and its chip', () {
          for (final (String name, Color fg, Color bg) in <(String, Color, Color)>[
            ('success', t.success, t.successBg),
            ('warning', t.warning, t.warningBg),
            ('danger', t.danger, t.dangerBg),
            ('info', t.info, t.infoBg),
          ]) {
            expect(contrastRatio(fg, t.surface), greaterThanOrEqualTo(4.5),
                reason: '$where $name on surface');
            expect(contrastRatio(fg, bg), greaterThanOrEqualTo(4.5),
                reason: '$where $name on its chip');
          }
          expect(contrastRatio(t.onDanger, t.danger), greaterThanOrEqualTo(4.5),
              reason: '$where on-danger on danger');
        });

        test('$where: the surface step and the border are visible', () {
          expect(contrastRatio(t.surface, t.background), greaterThanOrEqualTo(1.10),
              reason: '$where surface vs background');
          expect(contrastRatio(t.border, t.surface), greaterThanOrEqualTo(1.15),
              reason: '$where border vs surface');
        });
      }
    }
  });

  group('switching', () {
    tearDown(() {
      ThemeRegistry.select(ThemeRegistry.defaultId);
      AppColors.setDark(false);
    });

    test('setDark swaps in the same theme\'s dark tokens', () {
      ThemeRegistry.select('olive');
      AppColors.setDark(false);
      expect(AppColors.primary, ThemeRegistry.olive.light.primary);

      AppColors.setDark(true);
      expect(AppColors.primary, ThemeRegistry.olive.dark.primary);
      expect(AppColors.background, ThemeRegistry.olive.dark.background);
      expect(AppColors.isDark, isTrue);
    });

    test('the tier colours follow the brightness', () {
      ThemeRegistry.select('mocha');
      AppColors.setDark(false);
      final Color lightChip = AppColors.intraBg;
      AppColors.setDark(true);
      expect(AppColors.intraBg, isNot(lightChip));
      // The chip is the theme's own green wash, not the old fixed light value.
      expect(AppColors.intraBg, ThemeRegistry.mocha.dark.successBg);
    });
  });
}
