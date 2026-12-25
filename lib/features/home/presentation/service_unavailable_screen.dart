import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';

/// A service the admin switched off, reached by a link rather than a tile.
///
/// The home rail already hides a hidden service. This screen is the door behind
/// the tile: without it a deep link — a bookmark, a WhatsApp forward, an old
/// notification — opens the real form, and the form creates a real order for a
/// service nobody is offering. A person who lands here is told the truth in one
/// sentence and sent home, rather than shown a screen that looks like it works.
class ServiceUnavailableScreen extends StatelessWidget {
  const ServiceUnavailableScreen({super.key});

  static const String screenKey = 'service-unavailable-screen';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey<String>(ServiceUnavailableScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: Center(
        child: Padding(
          padding: AppSpacing.page,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.lock_clock_rounded, size: 44, color: AppColors.textSecondary),
              AppSpacing.h16,
              Text(
                context.l10n.t('serviceUnavailableTitle'),
                textAlign: TextAlign.center,
                style: AppTextStyles.h3(AppColors.textPrimary),
              ),
              AppSpacing.h8,
              Text(
                context.l10n.t('serviceUnavailableBody'),
                textAlign: TextAlign.center,
                style: AppTextStyles.body13(AppColors.textSecondary),
              ),
              AppSpacing.h24,
              PrimaryButton(
                label: context.l10n.t('serviceUnavailableBack'),
                onPressed: () => context.go(AppRoutes.home),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
