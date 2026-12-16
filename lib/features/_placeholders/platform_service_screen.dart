import 'package:material_ui/material_ui.dart';

import '../../core/l10n/locale_controller.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../rider_orders/data/platform_services.dart';

/// Screen for a service the admin added in the `services` table but that has
/// no dedicated rider flow yet. Unknown or deep-linked codes still open it.
class PlatformServiceScreen extends StatelessWidget {
  const PlatformServiceScreen({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    PlatformService? service;
    for (final PlatformService item in PlatformServicesCatalog.active) {
      if (item.code == code) {
        service = item;
        break;
      }
    }
    final String title = service?.name ?? context.l10n.t('platformServiceFallbackTitle');
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(AppSpacing.s20),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  service?.iconData ?? Icons.extension_rounded,
                  size: 44,
                  color: AppColors.primaryDark,
                ),
              ),
              AppSpacing.h20,
              Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
              AppSpacing.h8,
              Text(
                service?.description.isNotEmpty == true
                    ? service!.description
                    : context.l10n.t('platformServicePreparingDesc'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
