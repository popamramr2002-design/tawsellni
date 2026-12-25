// Suite tag must sit above the imports, or the test runner ignores it.
@Tags(['golden'])
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_spacing.dart';
import 'package:tawsellni/core/theme/app_text_styles.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/theme/theme_tokens.dart';
import 'package:tawsellni/core/widgets/app_widgets.dart';
import 'package:tawsellni/core/widgets/buttons.dart';

import 'golden_harness.dart';

/// The calls to action, in every theme and both brightnesses.
///
/// The palette reached the page, the cards and the type but not the buttons:
/// `PrimaryButton` painted a hard-coded orange gradient, so a mocha app shipped
/// with orange CTAs. These eight baselines exist so that cannot happen again
/// without a pixel diff — the button colour has to change with the theme.
void main() {
  setUpAll(loadGoldenFonts);

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  for (final ThemeSpec spec in ThemeRegistry.all) {
    for (final ThemeTokens tokens in <ThemeTokens>[spec.light, spec.dark]) {
      final String mode =
          tokens.brightness == Brightness.dark ? 'dark' : 'light';
      testWidgets('calls to action — ${spec.id} $mode',
          (WidgetTester tester) async {
        useGoldenScreen(tester);
        ThemeRegistry.select(spec.id);
        addTearDown(() {
          ThemeRegistry.select(ThemeRegistry.defaultId);
          AppColors.setDark(false);
        });

        await tester.pumpWidget(
          ProviderScope(
            child: goldenApp(
              const _CheckoutScreen(),
              theme: tokens.brightness == Brightness.dark
                  ? AppTheme.dark(tokens: tokens)
                  : AppTheme.light(tokens: tokens),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await expectLater(
          find.byType(_CheckoutScreen),
          matchesGoldenFile('theme_baselines/cta_${spec.id}_$mode.png'),
        );
      });
    }
  }
}

/// One screen holding every control that used to paint itself: the brand CTA,
/// the outlined secondary, the tonal button, the status pills and the badge.
/// Real widgets, not stand-ins, on a fixed 360 x 800 surface.
class _CheckoutScreen extends StatelessWidget {
  const _CheckoutScreen();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 360,
      height: 800,
      color: AppColors.background,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text('إتمام الطلب',
                    style: AppTextStyles.h2(AppColors.textPrimary)),
                const Spacer(),
                Badge(
                  label: const Text('2'),
                  backgroundColor: AppColors.primary,
                  textColor: AppColors.onPrimary,
                  child: Icon(Icons.shopping_bag_outlined,
                      color: AppColors.textPrimary),
                ),
              ],
            ),
            AppSpacing.h16,
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('طلبك', style: AppTextStyles.h4(AppColors.textPrimary)),
                  AppSpacing.h4,
                  Text('٢ كيلو طماطم · ١ كيلو موز',
                      style: AppTextStyles.body13(AppColors.textPrimary)),
                  AppSpacing.h4,
                  Text('الدقي — مدينة نصر',
                      style: AppTextStyles.caption11(AppColors.textSecondary)),
                ],
              ),
            ),
            AppSpacing.h16,
            Row(
              children: <Widget>[
                _Pill('كاش', AppColors.tint, AppColors.primary),
                AppSpacing.w8,
                _Pill('تم الدفع', AppColors.successBg, AppColors.success),
                AppSpacing.w8,
                _Pill('ملغي', AppColors.dangerBg, AppColors.danger),
              ],
            ),
            AppSpacing.h20,
            PrimaryButton(label: 'كمل الطلب', onPressed: () {}),
            AppSpacing.h12,
            SecondaryButton(label: 'تعديل العنوان', onPressed: () {}),
            AppSpacing.h12,
            AppButton(
                label: 'تأكيد الدفع',
                tone: AppButtonTone.primary,
                onPressed: () {}),
            AppSpacing.h8,
            GhostButton(label: 'لاحقًا', onPressed: () {}),
          ],
        ),
      ),
    );
  }
}

/// The status pill the app uses: the token's chip fill with the token's own
/// foreground, so a dark theme cannot inherit a light-mode wash.
class _Pill extends StatelessWidget {
  const _Pill(this.label, this.background, this.foreground);

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
          color: background, borderRadius: BorderRadius.circular(999)),
      child: Text(
        label,
        style: AppTextStyles.h4(foreground),
      ),
    );
  }
}
