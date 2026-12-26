import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/buttons.dart';
import '../../../../core/widgets/card_motion.dart';
import '../../../rider_orders/data/platform_services.dart';
import 'home_service_rail.dart' show HomeServiceTile;

/// The on-demand services as a grid, every one of them on screen at 390.
///
/// This replaces the horizontal rail for the home screen. The rail showed three
/// and a half of six tiles and hid the rest behind a swipe, so a service the
/// admin had switched on was invisible to anyone who did not think to scroll
/// sideways: «أكل» sat off the right edge of the phone.
///
/// A grid cannot do that. Three columns, as many rows as the catalogue needs,
/// and no horizontal scrolling anywhere, so adding a seventh service in the
/// panel adds a row instead of hiding a tile.
///
/// The tile itself is [HomeServiceTile] — the same widget the rail used, so the
/// press motion and the `home-card-<code>` keys live in one place and both
/// layouts keep them.
class HomeServiceGrid extends StatelessWidget {
  const HomeServiceGrid({
    super.key,
    required this.services,
    required this.onOpen,
    required this.emptyMessage,
    this.catalogFailed = false,
    this.onRetry,
  });

  /// The on-demand slice of `PlatformServicesCatalog.active`, in the admin's
  /// `sort_order`.
  final List<PlatformService> services;

  /// One tap = one route. The screen owns the mapping.
  final ValueChanged<PlatformService> onOpen;

  /// Shown when the admin has every on-demand service switched off.
  final String emptyMessage;

  /// True when the catalogue has never been read and the last read failed.
  ///
  /// Without this the screen shows whatever `defaults` holds — two services —
  /// and looks like a normal app that only sells two things.
  final bool catalogFailed;

  /// Re-reads the catalogue. Null hides the retry affordance.
  final Future<void> Function()? onRetry;

  /// 3 columns at 390 leaves ~111dp per tile; 0.74 is the height that fits a
  /// 56dp glyph and a two-line label without clipping at the largest text
  /// scale the app supports.
  static const double _aspect = 0.74;

  @override
  Widget build(BuildContext context) {
    if (services.isEmpty) {
      return _EmptyServices(message: emptyMessage);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (catalogFailed) ...<Widget>[
          _CatalogError(onRetry: onRetry),
          AppSpacing.h12,
        ],
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppSpacing.s12,
          crossAxisSpacing: AppSpacing.s12,
          childAspectRatio: _aspect,
          children: <Widget>[
            for (int i = 0; i < services.length; i++)
              CardMotion(
                index: i,
                child: HomeServiceTile(
                  // The ride service keeps its historical `home-card-delivery`
                  // key: the widget tests and the preview tooling use it.
                  id: services[i].code == 'ride' ? 'delivery' : services[i].code,
                  artKey: services[i].code,
                  icon: services[i].iconData,
                  emoji: services[i].emoji,
                  title: services[i].name,
                  colorTheme: services[i].colorTheme,
                  imageUrl: services[i].imageUrl,
                  width: null,
                  glyphSize: 64,
                  onTap: () => onOpen(services[i]),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// The catalogue could not be read and has never been read.
///
/// The list on screen is the two-service launch default, which is not what the
/// admin configured. Saying so is the difference between an app that is having
/// a bad minute and an app that appears to have dropped four services.
class _CatalogError extends StatelessWidget {
  const _CatalogError({this.onRetry});

  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: const ValueKey<String>('home-catalog-error'),
      color: AppColors.primarySoft,
      borderColor: AppColors.primarySoft,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s10,
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.primaryDark),
          AppSpacing.w8,
          Expanded(
            child: Text(
              context.l10n.t('homeCatalogError'),
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textPrimary),
            ),
          ),
          if (onRetry != null)
            GhostButton(
              key: const ValueKey<String>('home-catalog-retry'),
              label: context.l10n.t('retry'),
              onPressed: onRetry,
            ),
        ],
      ),
    );
  }
}

class _EmptyServices extends StatelessWidget {
  const _EmptyServices({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: const ValueKey<String>('home-no-services'),
      color: AppColors.primarySoft,
      borderColor: AppColors.primarySoft,
      child: Text(message, style: theme.textTheme.bodySmall),
    );
  }
}
