import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/handyman_models.dart';
import '../providers/handyman_providers.dart';
import 'widgets/handyman_widgets.dart';

/// `/handyman` — الصنايعي: browse by trade, open a handyman, see his work.
///
/// Rider-only: a captain who reaches the route (an old deep link, a bookmark)
/// is sent to their dashboard instead of seeing a service they cannot use.
///
/// The page rhythm is the one `/home` and the other service screens use: a small
/// opening line, a pinned row of trades, then one pull-to-refresh list of
/// handymen. Trade chips stay pinned while the list scrolls, the way grocery
/// keeps its search field above the catalogue.
class HandymanHomeScreen extends ConsumerStatefulWidget {
  const HandymanHomeScreen({super.key});

  static const String screenKey = 'handyman-home-screen';

  @override
  ConsumerState<HandymanHomeScreen> createState() => _HandymanHomeScreenState();
}

class _HandymanHomeScreenState extends ConsumerState<HandymanHomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _leaveIfCaptain());
  }

  void _leaveIfCaptain() {
    if (!mounted) return;
    if (ref.read(currentUserProvider)?.isCaptain ?? false) {
      context.go(AppRoutes.captainDashboard);
    }
  }

  Future<void> _refresh(String? tradeId) async {
    ref.invalidate(handymanTradesProvider);
    ref.invalidate(handymenProvider(tradeId));
    await ref.read(handymenProvider(tradeId).future);
  }

  @override
  Widget build(BuildContext context) {
    // Watch too, so an account that becomes a captain while the screen is open
    // is moved on the next frame as well.
    if (ref.watch(currentUserProvider)?.isCaptain ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _leaveIfCaptain());
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final l10n = context.l10n;
    final String? tradeId = ref.watch(handymanTradeProvider);
    final AsyncValue<List<Handyman>> handymen = ref.watch(handymenProvider(tradeId));

    return ServiceScaffold(
      serviceId: 'handyman',
      title: l10n.t('drawer_handyman'),
      screenKey: const ValueKey<String>(HandymanHomeScreen.screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('handyman-provider-btn'),
          tooltip: l10n.t('handymanProviderTitle'),
          onPressed: () => context.pushHandymanProvider(),
          icon: const Icon(Icons.badge_outlined),
        ),
      ],
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s12,
                AppSpacing.s16,
                0,
              ),
              child: ServicePageNote(text: l10n.t('handymanIntro')),
            ),
            const _TradeRail(),
            Expanded(
              child: handymen.when(
                loading: () => const LoadingSkeleton(itemCount: 3, height: 132),
                error: (Object error, _) => ServicePageBody(
                  onRefresh: () => _refresh(tradeId),
                  children: <Widget>[
                    ErrorState(
                      message: l10n.t('handymanLoadFailed'),
                      onRetry: () => ref.invalidate(handymenProvider(tradeId)),
                    ),
                  ],
                ),
                data: (List<Handyman> list) => ServicePageBody(
                  onRefresh: () => _refresh(tradeId),
                  children: <Widget>[
                    if (list.isEmpty)
                      EmptyState(
                        title: l10n.t('handymanNone'),
                        message: l10n.t('handymanNoneHint'),
                        icon: Icons.handyman_outlined,
                      )
                    else
                      for (final Handyman handyman in list) ...<Widget>[
                        _HandymanCard(handyman: handyman),
                        AppSpacing.h12,
                      ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The trades, side by side, pinned above the list.
class _TradeRail extends ConsumerWidget {
  const _TradeRail();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final String? selected = ref.watch(handymanTradeProvider);
    final List<HandymanTrade> trades =
        ref.watch(handymanTradesProvider).valueOrNull ?? const <HandymanTrade>[];

    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
            child: ChoiceChip(
              key: const ValueKey<String>('handyman-trade-all'),
              label: Text(l10n.t('handymanAllTrades')),
              selected: selected == null,
              onSelected: (_) =>
                  ref.read(handymanTradeProvider.notifier).state = null,
            ),
          ),
          for (final HandymanTrade trade in trades)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
              child: ChoiceChip(
                key: ValueKey<String>('handyman-trade-${trade.id}'),
                avatar: Icon(handymanIcon(trade.icon), size: 16),
                label: Text(l10n.t(trade.nameKey)),
                selected: selected == trade.id,
                onSelected: (_) => ref.read(handymanTradeProvider.notifier).state =
                    selected == trade.id ? null : trade.id,
              ),
            ),
        ],
      ),
    );
  }
}

/// One handyman in the shortlist: who he is, what he does, what he charges.
class _HandymanCard extends StatelessWidget {
  const _HandymanCard({required this.handyman});

  final Handyman handyman;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppCard(
      key: ValueKey<String>('handyman-card-${handyman.id}'),
      onTap: () => context.pushHandymanProfile(handyman.id),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          HandymanAvatar(handyman: handyman),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        handyman.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.h4(AppColors.textPrimary),
                      ),
                    ),
                    Text(
                      handyman.available
                          ? l10n.t('handymanAvailable')
                          : l10n.t('handymanBusy'),
                      style: AppTextStyles.caption11(
                        handyman.available ? AppColors.success : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.t(handymanTradeKey(handyman.tradeId)),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                AppSpacing.h6,
                HandymanStars(rating: handyman.rating, jobsDone: handyman.jobsDone),
                AppSpacing.h6,
                Text(
                  '${handyman.areas.join(' • ')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                AppSpacing.h6,
                Text(
                  l10n.t('handymanVisitFrom', <String, Object?>{
                    'price': Money.label(handyman.minPrice),
                  }),
                  style: AppTextStyles.body13(AppColors.textPrimary),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_left_rounded, size: 20, color: AppColors.textTertiary),
        ],
      ),
    );
  }
}
