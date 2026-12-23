import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/numbers.dart';
import '../../../../core/di/app_providers.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import '../../../wallet/domain/entities/wallet_models.dart';
import '../providers/captain_providers.dart';
import '../../domain/entities/captain_stats.dart';

/// `/captain/earnings` — balance, one window of totals, the transactions behind
/// them and the withdrawal door.
///
/// The numbers come from the same providers the wallet screen uses
/// (`walletSummaryForProvider(true)`, `captainStatsProvider`), so this screen can
/// never disagree with the wallet by a piastre.
class CaptainEarningsScreen extends ConsumerStatefulWidget {
  const CaptainEarningsScreen({super.key});

  static const String screenKey = 'captain-earnings-screen';

  @override
  ConsumerState<CaptainEarningsScreen> createState() => _CaptainEarningsScreenState();
}

class _CaptainEarningsScreenState extends ConsumerState<CaptainEarningsScreen> {
  CaptainPeriod _period = CaptainPeriod.today;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    final AsyncValue<WalletSummary> summary = ref.watch(walletSummaryForProvider(true));
    final AsyncValue<CaptainStats> stats = ref.watch(captainStatsProvider(_period));
    final AsyncValue<List<WalletTransaction>> rows =
        ref.watch(walletTransactionsForProvider(true));

    return ServiceScaffold(
      serviceId: 'earnings',
      isCaptain: true,
      title: l10n.t('captain_earnings_title'),
      screenKey: const ValueKey<String>(CaptainEarningsScreen.screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('captain-earnings-refresh'),
          tooltip: l10n.t('retry'),
          onPressed: () {
            ref.invalidate(walletSummaryForProvider(true));
            ref.invalidate(walletTransactionsForProvider(true));
            ref.invalidate(captainStatsProvider);
          },
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: ListView(
        padding: AppSpacing.page,
        children: <Widget>[
          AppCard(
            key: const ValueKey<String>('captain-earnings-balance'),
            color: AppColors.primarySoft,
            borderColor: AppColors.primary.withValues(alpha: 0.2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(l10n.t('captain_earnings_balance'), style: theme.textTheme.labelSmall),
                AppSpacing.h4,
                Text(
                  summary.valueOrNull == null
                      ? '—'
                      : l10n.money(summary.valueOrNull!.balance),
                  style: theme.textTheme.headlineSmall?.copyWith(color: AppColors.primaryDark),
                ),
              ],
            ),
          ),
          AppSpacing.h12,
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final CaptainPeriod period in CaptainPeriod.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
                    child: ChoiceChip(
                      key: ValueKey<String>('captain-earnings-tab-${period.name}'),
                      label: Text(_periodLabel(l10n, period)),
                      selected: _period == period,
                      onSelected: (_) => setState(() => _period = period),
                    ),
                  ),
              ],
            ),
          ),
          AppSpacing.h12,
          AppCard(
            key: const ValueKey<String>('captain-earnings-stats'),
            child: stats.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.s16),
                child: LinearProgressIndicator(minHeight: 3),
              ),
              error: (Object error, StackTrace stack) => StateViews.error(
                error: error,
                onRetry: () => ref.invalidate(captainStatsProvider),
              ),
              data: (CaptainStats data) => Row(
                children: <Widget>[
                  Expanded(
                    child: _Metric(
                      label: l10n.t('captain_earnings_gross'),
                      value: l10n.money(data.gross),
                    ),
                  ),
                  Expanded(
                    child: _Metric(
                      label: l10n.t('captain_earnings_commission'),
                      value: l10n.money(data.commission),
                    ),
                  ),
                  Expanded(
                    child: _Metric(
                      label: l10n.t('captain_drawer_trips'),
                      // `count` is formatted by `_resolve`, so it must stay a
                      // number: handing it a pre-formatted String makes
                      // NumberFormat call `isNegative` on a String.
                      // A plural, not a count glued to a noun: «١ رحلة» is fine,
                      // «٢ رحلة» is not Arabic, and this number is 1 as often as
                      // it is 7.
                      value: l10n.plural('captain_earnings_trips', data.trips),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AppSpacing.h12,
          FilledButton.icon(
            key: const ValueKey<String>('captain-earnings-withdraw'),
            onPressed: () => context.push(AppRoutes.captainWithdraw),
            icon: const Icon(Icons.account_balance_rounded, size: 18),
            label: Text(l10n.t('captain_earnings_withdraw')),
          ),
          AppSpacing.h20,
          SectionHeader(title: l10n.t('captain_earnings_transactions')),
          rows.when(
            loading: () => const SkeletonList(itemCount: 3, height: 64),
            error: (Object error, StackTrace stack) => StateViews.error(
              error: error,
              onRetry: () => ref.invalidate(walletTransactionsForProvider(true)),
            ),
            data: (List<WalletTransaction> data) {
              if (data.isEmpty) {
                return StateViews.empty(
                  title: l10n.t('captain_earnings_empty'),
                  icon: Icons.receipt_long_outlined,
                );
              }
              return Column(
                children: <Widget>[
                  for (final WalletTransaction row in data.take(20))
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                      child: AppCard(
                        key: ValueKey<String>('captain-earnings-tx-${row.id}'),
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              row.isCredit
                                  ? Icons.south_west_rounded
                                  : Icons.north_east_rounded,
                              size: 18,
                              color: row.isCredit ? AppColors.accent : AppColors.danger,
                            ),
                            AppSpacing.w8,
                            Expanded(
                              child: Text(
                                row.note ?? row.type.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                            Text(
                              l10n.money(row.amount),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: row.isCredit ? AppColors.accent : AppColors.danger,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          AppSpacing.h24,
        ],
      ),
    );
  }

  String _periodLabel(AppLocalizations l10n, CaptainPeriod period) {
    // The count is formatted, not typed into the sentence: a digit in the ARB
    // never follows the reader's numeral setting.
    final String count = Numbers.number(period.days);
    return switch (period) {
      CaptainPeriod.today => l10n.t('captain_earnings_today'),
      CaptainPeriod.week =>
        l10n.t('captain_earnings_week', <String, Object?>{'n': count}),
      CaptainPeriod.month =>
        l10n.t('captain_earnings_month', <String, Object?>{'n': count}),
    };
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: theme.textTheme.labelSmall),
        AppSpacing.h4,
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
        ),
      ],
    );
  }
}
