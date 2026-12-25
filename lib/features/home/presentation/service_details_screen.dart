import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/buttons.dart';
import '../../rides/domain/pricing_rules.dart';
import '../../rides/providers/ride_providers.dart' show pricingRulesProvider;
import '../../rider_orders/data/platform_services.dart';
import 'widgets/home_service_rail.dart' show ServiceGlyph;

/// What a service is, before a customer is dropped into its flow.
///
/// He asked for this by name: «عايز عند الضغط على اى خدمة تفتح تفاصيلها
/// بالكامل». A tile that jumps straight into a booking form asks the customer to
/// fill in a price they were never shown. This page answers the three questions
/// a customer has before they start — what it is, what it costs and how that
/// number is arrived at, and what they need to have ready — and only then
/// offers the button that starts it.
///
/// Everything the panel owns comes from the panel: the name, the description and
/// the picture are the `services` row's. The prices are the same [PricingRules]
/// the booking screen charges with, so the page cannot promise a number the form
/// does not use. A service with no price model yet says how it is priced in
/// words rather than showing a figure nobody set.
class ServiceDetailsScreen extends ConsumerWidget {
  const ServiceDetailsScreen({super.key, required this.code});

  static const String screenKey = 'service-details-screen';

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    PlatformService? service;
    for (final PlatformService item in PlatformServicesCatalog.active) {
      if (item.code == code) {
        service = item;
        break;
      }
    }
    final String title = service?.name ?? l10n.t('platformServiceFallbackTitle');
    final PricingRules rules =
        ref.watch(pricingRulesProvider).valueOrNull ?? PricingRules.defaults;

    return Scaffold(
      key: const ValueKey<String>(ServiceDetailsScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s16,
          AppSpacing.s16,
          AppSpacing.s16,
          AppSpacing.s32,
        ),
        children: <Widget>[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    ServiceGlyph(
                      icon: service?.iconData ?? Icons.extension_rounded,
                      emoji: service?.emoji,
                      colorTheme: service?.colorTheme ?? '',
                      imageUrl: service?.imageUrl,
                      size: 56,
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                if ((service?.description ?? '').trim().isNotEmpty) ...<Widget>[
                  AppSpacing.h12,
                  Text(
                    service!.description.trim(),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                      height: 1.6,
                    ),
                  ),
                ],
              ],
            ),
          ),
          AppSpacing.h20,
          _Section(
            title: l10n.t('serviceDetailsPrice'),
            lines: _priceLines(l10n, rules),
          ),
          AppSpacing.h16,
          _Section(
            title: l10n.t('serviceDetailsNeeds'),
            lines: _needLines(l10n),
          ),
          AppSpacing.h24,
          PrimaryButton(
            key: const ValueKey<String>('service-details-start'),
            label: l10n.t('serviceDetailsStart'),
            onPressed: () => _start(context),
          ),
        ],
      ),
    );
  }

  /// How this service's price is arrived at. Numbers come from [rules], which is
  /// the panel's `pricing_rules` row — the same object the quote is computed
  /// from. A code with no model says so in words instead of showing a figure.
  List<String> _priceLines(AppLocalizations l10n, PricingRules rules) {
    switch (code) {
      case 'ride':
        return <String>[
          l10n.t('servicePriceRideBase', <String, Object?>{
            'multiplier':
                rules.tierMultipliers[RideTier.intra]?.toStringAsFixed(1) ?? '1',
          }),
          if (rules.surgeEnabled)
            l10n.t('servicePriceSurge', <String, Object?>{
              'multiplier': rules.surgeMultiplier.toStringAsFixed(2),
              'windows': rules.surgeWindows
                  .map((PricingSurgeWindow w) => '${w.start}–${w.end}')
                  .join('، '),
            })
          else
            l10n.t('servicePriceNoSurge'),
          if (rules.taxPct > 0)
            l10n.t('servicePriceTax', <String, Object?>{
              'pct': rules.taxPct.toStringAsFixed(0),
            }),
          if (rules.cancellationFee > 0)
            l10n.t('servicePriceCancelFee', <String, Object?>{
              'amount': rules.cancellationFee.toStringAsFixed(0),
            }),
          if (rules.waitingFee > 0)
            l10n.t('servicePriceWaitFee', <String, Object?>{
              'amount': rules.waitingFee.toStringAsFixed(0),
            }),
          l10n.t('servicePriceRideNote'),
        ];
      case 'ship':
        return <String>[l10n.t('servicePriceShip')];
      case 'kitchens':
        return <String>[l10n.t('servicePriceKitchens')];
      case 'grocery':
        return <String>[l10n.t('servicePriceGrocery')];
      case 'handyman':
        return <String>[l10n.t('servicePriceHandyman')];
      case 'school':
        return <String>[l10n.t('servicePriceSchool')];
      default:
        return <String>[l10n.t('servicePriceGeneric')];
    }
  }

  List<String> _needLines(AppLocalizations l10n) {
    switch (code) {
      case 'ride':
        return <String>[l10n.t('serviceNeedsRide')];
      case 'ship':
        return <String>[l10n.t('serviceNeedsShip')];
      case 'kitchens':
        return <String>[l10n.t('serviceNeedsKitchens')];
      case 'grocery':
        return <String>[l10n.t('serviceNeedsGrocery')];
      case 'handyman':
        return <String>[l10n.t('serviceNeedsHandyman')];
      case 'school':
        return <String>[l10n.t('serviceNeedsSchool')];
      default:
        return <String>[l10n.t('serviceNeedsGeneric')];
    }
  }

  /// The button that starts the service. One mapping, the same one the home
  /// tiles used before they came here, so a route is never chosen twice.
  void _start(BuildContext context) {
    switch (code) {
      case 'ride':
        context.push(AppRoutes.rideIntra);
      case 'ship':
        context.push(AppRoutes.ship);
      case 'delivery_agent':
        context.push(AppRoutes.deliveryAgent);
      case 'grocery':
        context.push(AppRoutes.grocery);
      case 'kitchens':
        context.push(AppRoutes.kitchens);
      case 'school':
        context.push(AppRoutes.school);
      default:
        context.push(AppRoutes.platformService(code));
    }
  }
}

/// One titled block of plain lines: a card, not a paragraph of prose, so the
/// page reads in a glance rather than in a scroll.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(right: AppSpacing.s4, bottom: AppSpacing.s8),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (int i = 0; i < lines.length; i++) ...<Widget>[
                if (i > 0) AppSpacing.h8,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(
                        lines[i],
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
