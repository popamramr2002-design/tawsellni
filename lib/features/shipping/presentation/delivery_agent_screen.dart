import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/service_accent.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/buttons.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/shipment_models.dart';
import '../../rider_orders/data/platform_services.dart';
import '../providers/shipment_providers.dart';
import 'shipping_booking_screen.dart';

/// `/delivery-agent`, `/delivery` and `/ship/delivery` — the «مندوب توصيل»
/// (within-city delivery agent) tab.
///
/// It opens with the service highlights and the package types so the tab is
/// never blank; the sticky CTA then opens [ShippingBookingScreen] on the
/// `delivery` mode so the price and vehicles stay the same as before.
class DeliveryAgentScreen extends ConsumerWidget {
  const DeliveryAgentScreen({super.key, this.referenceId = ''});

  /// Route parameter, echoed for deep-link debugging.
  final String referenceId;

  static const String screenKey = 'delivery-agent-screen';

  /// The colour the admin gave the `delivery_agent` service row, read from the
  /// catalogue the panel writes.
  ///
  /// It used to be three constants here, and the comment above them already
  /// said they were the admin's colour — which is the defect: one fact in two
  /// places, and the copy the owner cannot see is the one that painted the
  /// screen. Change مندوب توصيل's colour in the panel and this screen follows.
  static String get _panelTheme {
    for (final PlatformService service in PlatformServicesCatalog.active) {
      if (service.code == 'delivery_agent') return service.colorTheme;
    }
    return '';
  }

  static Color get _brand => serviceAccentOf(_panelTheme);
  static Color get _brandDark => shadeOf(_brand, 0.22);
  static Color get _brandLight => tintOf(_brand, 0.12);

  void _openBooking(BuildContext context) {
    final String title = context.l10n.t('deliveryAgentTitle');
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ShippingBookingScreen(
          referenceId: referenceId,
          initialServiceMode: 'delivery',
          title: title,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    // The accent above comes from the services catalogue. On a cold start the
    // catalogue has not answered yet, so ask for it the way the home screen
    // does, and rebuild when it lands: otherwise the courier's first frame is
    // the brand colour and it stays that way until something else refreshes.
    ref.watch(platformServicesVersionProvider);
    if (AppConfig.hasSupabase && PlatformServicesCatalog.isStale) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        PlatformServicesCatalog.refreshIfStale().then((_) {
          if (ref.context.mounted) {
            ref.read(platformServicesVersionProvider.notifier).state++;
          }
        });
      });
    }
    final ShipmentSize selectedSize = ref.watch(shipBookingProvider).size;
    return ServiceScaffold(
      serviceId: 'delivery-agent',
      title: l10n.t('deliveryAgentTitle'),
      screenKey: const ValueKey<String>(DeliveryAgentScreen.screenKey),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s16,
          AppSpacing.s12,
          AppSpacing.s16,
          AppSpacing.s24,
        ),
        children: <Widget>[
          const _HeroCard(),
          AppSpacing.h16,
          const _FeaturesRow(),
          AppSpacing.h24,
          _SectionHeader(
            title: l10n.t('deliveryAgentWhatTitle'),
            subtitle: l10n.t('deliveryAgentWhatSubtitle'),
          ),
          AppSpacing.h12,
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            childAspectRatio: 2.15,
            mainAxisSpacing: AppSpacing.s8,
            crossAxisSpacing: AppSpacing.s8,
            children: <Widget>[
              _TypeCard(
                key: const ValueKey<String>('delivery-agent-type-document'),
                icon: Icons.description_rounded,
                title: l10n.t('deliveryAgentTypeDocument'),
                subtitle: l10n.t('deliveryAgentTypeDocumentDesc'),
                selected: selectedSize == ShipmentSize.document,
                onTap: () => ref
                    .read(shipBookingProvider.notifier)
                    .setSize(ShipmentSize.document),
              ),
              _TypeCard(
                key: const ValueKey<String>('delivery-agent-type-small'),
                icon: Icons.inventory_2_rounded,
                title: l10n.t('deliveryAgentTypeSmall'),
                subtitle: l10n.t('deliveryAgentTypeSmallDesc'),
                selected: selectedSize == ShipmentSize.small,
                onTap: () => ref
                    .read(shipBookingProvider.notifier)
                    .setSize(ShipmentSize.small),
              ),
              _TypeCard(
                key: const ValueKey<String>('delivery-agent-type-medium'),
                icon: Icons.shopping_bag_rounded,
                title: l10n.t('deliveryAgentTypeMedium'),
                subtitle: l10n.t('deliveryAgentTypeMediumDesc'),
                selected: selectedSize == ShipmentSize.medium,
                onTap: () => ref
                    .read(shipBookingProvider.notifier)
                    .setSize(ShipmentSize.medium),
              ),
              _TypeCard(
                key: const ValueKey<String>('delivery-agent-type-large'),
                icon: Icons.warehouse_rounded,
                title: l10n.t('deliveryAgentTypeLarge'),
                subtitle: l10n.t('deliveryAgentTypeLargeDesc'),
                selected: selectedSize == ShipmentSize.large,
                onTap: () => ref
                    .read(shipBookingProvider.notifier)
                    .setSize(ShipmentSize.large),
              ),
            ],
          ),
          AppSpacing.h24,
          _SectionHeader(title: l10n.t('deliveryAgentStepsTitle')),
          AppSpacing.h12,
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.s16),
            child: Column(
              children: <Widget>[
                _StepRow(number: 1, text: l10n.t('deliveryAgentStep1')),
                AppSpacing.h12,
                _StepRow(number: 2, text: l10n.t('deliveryAgentStep2')),
                AppSpacing.h12,
                _StepRow(number: 3, text: l10n.t('deliveryAgentStep3')),
              ],
            ),
          ),
        ],
      ),
      bottomBar: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s16,
          AppSpacing.s12,
          AppSpacing.s16,
          AppSpacing.s16,
        ),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: PrimaryButton(
            key: const ValueKey<String>('delivery-agent-cta'),
            label: l10n.t('deliveryAgentCta'),
            icon: Icons.delivery_dining_rounded,
            onPressed: () => _openBooking(context),
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard();

  static Widget _bubble(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );

  static Widget _pill(IconData icon, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: AppRadius.pillAll,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 13, color: Colors.white),
            AppSpacing.w4,
            Text(label, style: AppTextStyles.caption11(Colors.white)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Container(
      key: const ValueKey<String>('delivery-agent-hero'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: AppRadius.xxlAll,
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: <Color>[DeliveryAgentScreen._brandLight, DeliveryAgentScreen._brandDark],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: DeliveryAgentScreen._brand.withValues(alpha: 0.28),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            top: -36,
            left: -26,
            child: _bubble(124, Colors.white.withValues(alpha: 0.08)),
          ),
          Positioned(
            bottom: -50,
            left: 72,
            child: _bubble(140, Colors.black.withValues(alpha: 0.07)),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.s20),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s10, vertical: AppSpacing.s4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: AppRadius.pillAll,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(Icons.location_city_rounded, size: 13, color: Colors.white),
                            AppSpacing.w4,
                            Text(
                              l10n.t('deliveryAgentHeroBadge'),
                              style: AppTextStyles.caption11(Colors.white),
                            ),
                          ],
                        ),
                      ),
                      AppSpacing.h12,
                      Text(
                        l10n.t('deliveryAgentTitle'),
                        style: AppTextStyles.h1(Colors.white),
                      ),
                      AppSpacing.h6,
                      Text(
                        l10n.t('deliveryAgentHeroSubtitle'),
                        style: AppTextStyles.body13(Colors.white.withValues(alpha: 0.88)),
                      ),
                      AppSpacing.h12,
                      Wrap(
                        spacing: AppSpacing.s6,
                        runSpacing: AppSpacing.s6,
                        children: <Widget>[
                          _pill(Icons.bolt_rounded, l10n.t('deliveryAgentPillFast')),
                          _pill(Icons.gps_fixed_rounded, l10n.t('deliveryAgentPillTrack')),
                        ],
                      ),
                    ],
                  ),
                ),
                AppSpacing.w12,
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                  ),
                  child: const Icon(
                    Icons.delivery_dining_rounded,
                    size: 52,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturesRow extends StatelessWidget {
  const _FeaturesRow();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return IntrinsicHeight(
      child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: _FeatureCard(
            icon: Icons.bolt_rounded,
            title: l10n.t('deliveryAgentFeatureFast'),
            subtitle: l10n.t('deliveryAgentFeatureFastDesc'),
          ),
        ),
        AppSpacing.w8,
        Expanded(
          child: _FeatureCard(
            icon: Icons.location_on_rounded,
            title: l10n.t('deliveryAgentFeatureTrack'),
            subtitle: l10n.t('deliveryAgentFeatureTrackDesc'),
          ),
        ),
        AppSpacing.w8,
        Expanded(
          child: _FeatureCard(
            icon: Icons.verified_user_rounded,
            title: l10n.t('deliveryAgentFeaturePay'),
            subtitle: l10n.t('deliveryAgentFeaturePayDesc'),
          ),
        ),
      ],
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: DeliveryAgentScreen._brand.withValues(alpha: 0.12),
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(icon, size: 20, color: DeliveryAgentScreen._brand),
          ),
          AppSpacing.h8,
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption11()
                .copyWith(fontWeight: FontWeight.w700),
          ),
          AppSpacing.h2,
          Text(
            subtitle,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.micro9(AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: AppTextStyles.h3(AppColors.textPrimary)),
        if (subtitle != null) ...<Widget>[
          AppSpacing.h2,
          Text(subtitle!, style: AppTextStyles.caption11(AppColors.textSecondary)),
        ],
      ],
    );
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color brand = DeliveryAgentScreen._brand;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.s10),
      color: selected ? brand.withValues(alpha: 0.08) : null,
      borderColor: selected ? brand : null,
      shadow: selected ? AppShadow.sm : const <BoxShadow>[],
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: selected ? brand : brand.withValues(alpha: 0.12),
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(
              icon,
              size: 20,
              color: selected ? Colors.white : brand,
            ),
          ),
          AppSpacing.w8,
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.h4(
                    selected ? DeliveryAgentScreen._brandDark : AppColors.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.micro9(AppColors.textSecondary),
                ),
              ],
            ),
          ),
          if (selected)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.s2),
              child: Icon(Icons.check_circle_rounded, size: 16, color: DeliveryAgentScreen._brand),
            ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: DeliveryAgentScreen._brand,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$number',
            style: AppTextStyles.caption11(Colors.white).copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        AppSpacing.w12,
        Expanded(
          child: Text(text, style: AppTextStyles.body13()),
        ),
      ],
    );
  }
}
