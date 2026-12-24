import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/action_pill_row.dart';
import '../../../core/widgets/sign_in_required.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/entities/manual_payment.dart';
import '../domain/entities/wallet_models.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/format/numbers.dart';
import '../../kitchens/providers/kitchen_providers.dart' show KitchenFigures, kitchenFiguresProvider;
import '../data/wallet_repository.dart';
import '../../../core/theme/app_text_styles.dart';

/// Wallet, manual deposits/withdrawals and daily/monthly reports.
class WalletScreen extends ConsumerStatefulWidget {
  const WalletScreen({super.key, this.captainView = false});

  final bool captainView;

  @override
  ConsumerState<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends ConsumerState<WalletScreen> {
  int _filter = 0; // 0 all, 1 deposits, 2 withdrawals, 3 earnings

  bool get _captain => widget.captainView;

  void _refresh() {
    ref.invalidate(walletSummaryForProvider(_captain));
    ref.invalidate(walletTransactionsForProvider(_captain));
    ref.invalidate(walletMonthReportForProvider(_captain));
    ref.invalidate(topUpsForProvider(_captain));
    ref.invalidate(withdrawalsForProvider(_captain));
    ref.invalidate(walletSummaryProvider);
    ref.invalidate(walletTransactionsProvider);
  }

  bool _matches(WalletTransaction tx) => switch (_filter) {
        1 => tx.type == WalletTransactionType.topup || tx.type == WalletTransactionType.refund,
        2 => tx.type == WalletTransactionType.withdraw,
        3 => tx.type == WalletTransactionType.tripEarning ||
            tx.type == WalletTransactionType.commission,
        _ => true,
      };

  Future<void> _open(String route) async {
    await context.push('$route?captain=${_captain ? 1 : 0}');
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // Signed out there is no wallet to read: the screen used to ask anyway and
    // show two server-error blocks with two retry buttons that could never
    // succeed.
    if (ref.watch(signedOutProvider)) {
      return ServiceScaffold(
        serviceId: _captain ? 'captain-wallet' : 'wallet',
        title: context.l10n.t('drawer_wallet'),
        body: SignInRequired(title: context.l10n.t('signInRequiredTitle')),
      );
    }
    // A cook does not ride and does not drive kilometres, so the trip metrics
    // are not her figures: «رحلات 0» and a price per kilometre are numbers from
    // a world she is not in. Her block carries what she earns and what the
    // platform takes, and nothing about distance.
    final bool isCook =
        ref.watch(currentUserProvider)?.role == UserRole.cook;
    // Her own figures, when the database has them. Null means "no answer" — demo
    // mode, no session, or `my_kitchen_figures` not applied yet — and a cook
    // reading «0 طلب» on a night she cooked twelve would believe it.
    final KitchenFigures? figures =
        isCook ? ref.watch(kitchenFiguresProvider).valueOrNull : null;
    final AsyncValue<WalletSummary> summary = ref.watch(walletSummaryForProvider(_captain));
    final AsyncValue<WalletReport> month = ref.watch(walletMonthReportForProvider(_captain));
    final AsyncValue<List<WalletTransaction>> transactions =
        ref.watch(walletTransactionsForProvider(_captain));
    final List<TopUpRequest> topUps =
        ref.watch(topUpsForProvider(_captain)).valueOrNull ?? const <TopUpRequest>[];
    final List<WithdrawalRequest> withdrawals =
        ref.watch(withdrawalsForProvider(_captain)).valueOrNull ?? const <WithdrawalRequest>[];
    final int pendingTopUps =
        topUps.where((TopUpRequest r) => r.status == PaymentRequestStatus.pending).length;
    final int pendingWithdrawals =
        withdrawals.where((WithdrawalRequest r) => r.status == PaymentRequestStatus.pending).length;
    final PayoutDetails? payout = ref.watch(payoutDetailsForProvider(_captain)).valueOrNull;

    return ServiceScaffold(
      serviceId: _captain ? 'captain-wallet' : 'wallet',
      title: context.l10n.t('drawer_wallet'),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('wallet-refresh'),
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
          tooltip: context.l10n.t('retry'),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () async {
          _refresh();
          await ref.read(walletSummaryForProvider(_captain).future);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 32),
          children: <Widget>[
            summary.when(
              loading: () => const SkeletonList(itemCount: 1, height: 170),
              error: (Object error, StackTrace stack) => StateViews.error(
                error: error,
                onRetry: () => ref.invalidate(walletSummaryForProvider(_captain)),
              ),
              data: (WalletSummary data) => Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  // A light card on the cream page: the balance carries the
                  // contrast, and brown stays an accent (the mark, the pill and
                  // the primary action below) instead of a full-bleed surface
                  // behind the numbers.
                  color: AppColors.surface,
                  borderRadius: AppRadius.lgAll,
                  border: Border.all(color: AppColors.border),
                  boxShadow: AppShadow.card,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.10),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.account_balance_wallet_rounded,
                            color: AppColors.primary,
                            size: 20,
                          ),
                        ),
                        AppSpacing.w8,
                        Expanded(
                          child: Text(
                            'الرصيد المتاح',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.10),
                            borderRadius: AppRadius.pillAll,
                          ),
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.3,
                            child: Text(
                              'ج.م',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.h12,
                    // The largest number on the screen, and the darkest ink on
                    // it: at the biggest system font size it scales down rather
                    // than wrapping or clipping.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        Money.format(data.balance),
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontFamily: AppTextStyles.fontFamily,
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (data.pendingWithdrawals > 0) ...<Widget>[
                      AppSpacing.h8,
                      // The money is not gone, it is committed: the balance
                      // stays whole and the pending amount gets its own line,
                      // so nothing disappears from his view without an
                      // explanation.
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              context.l10n.t('walletWithdrawPending'),
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                          ),
                          Text(
                            Money.format(data.pendingWithdrawals),
                            style: AppTextStyles.caption11(AppColors.textSecondary),
                          ),
                        ],
                      ),
                      AppSpacing.h4,
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              context.l10n.t('walletAvailable'),
                              style: AppTextStyles.body13(),
                            ),
                          ),
                          Text(
                            Money.format(data.available),
                            style: AppTextStyles.body13(),
                          ),
                        ],
                      ),
                    ],
                    // A zero balance is the first thing a new cook sees, and
                    // the most common. «0.00» over a disabled button says
                    // nothing about whether the app works, so the card says what
                    // will land and when it lands. No promise of instant money:
                    // every withdrawal is reviewed by a person.
                    if (data.balance <= 0 && data.pendingWithdrawals <= 0) ...<Widget>[
                      AppSpacing.h12,
                      Container(
                        key: const ValueKey<String>('wallet-empty-state'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.s12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: AppRadius.mdAll,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              context.l10n.t('walletEmptyTitle'),
                              style: AppTextStyles.body13Strong(AppColors.textPrimary),
                            ),
                            AppSpacing.h4,
                            Text(
                              context.l10n.t('walletEmptyWhatLands'),
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                            AppSpacing.h4,
                            Text(
                              context.l10n.t('walletEmptyWithdraw'),
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                    AppSpacing.h16,
                    Divider(height: 1, color: AppColors.border),
                    AppSpacing.h12,
                    Row(
                      children: <Widget>[
                        _Metric(
                          label: 'أرباح الشهر',
                          value: Money.format(data.monthEarnings, compact: true),
                        ),
                        // No commission line for a cook. The figure comes from
                        // `trips.commission_amount` — the captain's cut on a
                        // ride — and the model says the platform takes nothing
                        // from the kitchen: the customer pays the service fee and
                        // she is credited the food in full. A line implying we
                        // charge her when we do not is worse than a blank.
                        if (!isCook)
                          _Metric(
                            label: 'عمولة الشهر',
                            value: Money.format(data.monthCommission, compact: true),
                          ),
                        // No count for her: `monthTrips` counts trips, and a
                        // cook takes none. Relabelling a zero as «طلبات الشهر»
                        // would be a figure that is always wrong; the wallet has
                        // no order count to give her yet, and says nothing
                        // rather than inventing one.
                        if (!isCook)
                          _Metric(
                            label: 'رحلات',
                            value: Numbers.number(data.monthTrips),
                          )
                        else if (figures != null)
                          _Metric(
                            label: context.l10n.t('walletCookMonthOrders'),
                            value: Numbers.number(figures.monthOrders),
                          ),
                      ],
                    ),
                    if (!isCook) ...<Widget>[
                      AppSpacing.h12,
                      Row(
                        children: <Widget>[
                          _Metric(
                            label: 'كيلومترات الشهر',
                            value: '${(month.valueOrNull?.distanceKm ?? 0).fmt(1)} كم',
                          ),
                          _Metric(
                            label: 'متوسط سعر الكيلومتر',
                            value: Money.format(month.valueOrNull?.avgPerKm ?? 0),
                          ),
                        ],
                      ),
                    ] else if (figures != null) ...<Widget>[
                      AppSpacing.h12,
                      Row(
                        children: <Widget>[
                          // Money that is hers but has not landed: it is earned
                          // when a captain takes the food, and she should be able
                          // to see it coming rather than wonder where it is.
                          _Metric(
                            label: context.l10n.t('walletCookPending'),
                            value: Money.format(figures.pendingAmount, compact: true),
                          ),
                          _Metric(
                            label: context.l10n.t('walletCookPendingOrders'),
                            value: Numbers.number(figures.pendingOrders),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            AppSpacing.h12,
            ActionPillRow(
              actions: <PillAction>[
                PillAction(
                  label: 'إيداع',
                  icon: Icons.add_card_rounded,
                  primary: true,
                  onPressed: () => _open(AppRoutes.walletTopUp),
                ),
                PillAction(
                  label: 'سحب',
                  icon: Icons.account_balance_rounded,
                  onPressed: () => _open(
                    _captain && FeatureFlags.captainWithdrawEnabled
                        ? AppRoutes.captainWithdraw
                        : AppRoutes.walletWithdraw,
                  ),
                ),
                PillAction(
                  label: 'التقارير',
                  icon: Icons.bar_chart_rounded,
                  onPressed: () => _open(AppRoutes.walletReport),
                ),
              ],
            ),
            if (pendingTopUps + pendingWithdrawals > 0) ...<Widget>[
              AppSpacing.h12,
              AppCard(
                color: AppColors.warning.withValues(alpha: 0.08),
                borderColor: AppColors.warning.withValues(alpha: 0.35),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.hourglass_top_rounded, color: AppColors.warning),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(
                        'لديك ${pendingTopUps + pendingWithdrawals} طلب قيد المراجعة. يتم تحديث الرصيد بعد اعتماد الإدارة.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            AppSpacing.h16,
            SectionHeader(
              title: 'الحركات المالية',
              subtitle:
                  'آخر ${Numbers.number(WalletRepository.transactionLimit)} حركة — إيداع، سحب، أرباح وعمولات',
            ),
            // Wrapped, not scrolled: at the largest system font size a
            // horizontal strip hides the last chip off-screen, which reads as a
            // broken row rather than a scrollable one.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                _FilterChip(label: 'الكل', selected: _filter == 0, onTap: () => setState(() => _filter = 0)),
                _FilterChip(label: 'إيداع', selected: _filter == 1, onTap: () => setState(() => _filter = 1)),
                _FilterChip(label: 'سحب', selected: _filter == 2, onTap: () => setState(() => _filter = 2)),
                _FilterChip(label: 'أرباح', selected: _filter == 3, onTap: () => setState(() => _filter = 3)),
              ],
            ),
            AppSpacing.h12,
            transactions.when(
              loading: () => const SkeletonList(itemCount: 4, height: 64),
              error: (Object error, StackTrace stack) => ErrorView(
                message: AppErrors.message(error),
                onRetry: () => ref.invalidate(walletTransactionsForProvider(_captain)),
              ),
              data: (List<WalletTransaction> list) {
                final List<WalletTransaction> filtered = list.where(_matches).toList();
                if (filtered.isEmpty) {
                  return const EmptyView(
                    title: 'لا توجد حركات مالية',
                    message: 'أرباحك وطلبات الإيداع والسحب ستظهر هنا.',
                    icon: Icons.receipt_long_outlined,
                  );
                }
                return AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < filtered.length; i++) ...<Widget>[
                        _TransactionTile(tx: filtered[i]),
                        if (i != filtered.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
                );
              },
            ),
            AppSpacing.h16,
            const SectionHeader(title: 'طلبات الإيداع والسحب'),
            _RequestsCard(topUps: topUps, withdrawals: withdrawals),
            AppSpacing.h16,
            AppCard(
              onTap: () => context.push(
                '${AppRoutes.paymentMethods}?captain=${_captain ? 1 : 0}',
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.phone_android_rounded, color: AppColors.primaryDark),
                  AppSpacing.w12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('محفظة استلام المكافآت', style: theme.textTheme.titleSmall),
                        Text(
                          payout == null
                              ? 'أضف رقم فودافون كاش أو اتصالات كاش أو حساب إنستا باي لاستلام المكافآت والاسترداد.'
                              : '${payout.provider.label} • ${payout.number}',
                          style: theme.textTheme.labelSmall,
                          textDirection: payout == null ? null : TextDirection.rtl,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_left_rounded),
                ],
              ),
            ),
            AppSpacing.h16,
            Text(
              'الإيداع يتم بتحويل يدوي إلى رقم المنصة، وإرفاق صورة التحويل. لا يُضاف الرصيد إلا بعد اعتماد الإدارة. لا تُحصّل أي مبالغ نقدية من الراكب غير سعر الرحلة.',
              style: theme.textTheme.labelSmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Expanded(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.titleSmall?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 2,
              style: text.labelSmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

IconData _txIcon(WalletTransactionType type) => switch (type) {
      WalletTransactionType.topup => Icons.add_circle_outline_rounded,
      WalletTransactionType.withdraw => Icons.account_balance_rounded,
      WalletTransactionType.tripEarning => Icons.local_taxi_rounded,
      WalletTransactionType.commission => Icons.percent_rounded,
      WalletTransactionType.refund => Icons.replay_rounded,
      WalletTransactionType.adjustment => Icons.tune_rounded,
    };

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({required this.tx});

  final WalletTransaction tx;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = tx.isCredit ? AppColors.accent : AppColors.danger;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Icon(_txIcon(tx.type), color: color, size: 18),
      ),
      title: Text(tx.type.label, style: theme.textTheme.bodyMedium),
      subtitle: Text(
        <String?>[tx.note, Dates.full(tx.createdAt)].whereType<String>().join(' • '),
        style: theme.textTheme.labelSmall,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(
        '${tx.isCredit ? '+' : ''}${Money.format(tx.amount)}',
        style: theme.textTheme.titleSmall?.copyWith(color: color),
      ),
    );
  }
}

class _RequestsCard extends StatelessWidget {
  const _RequestsCard({required this.topUps, required this.withdrawals});

  final List<TopUpRequest> topUps;
  final List<WithdrawalRequest> withdrawals;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Widget> tiles = <Widget>[
      for (final TopUpRequest request in topUps.take(5))
        ListTile(
          leading: CircleAvatar(
            backgroundColor: AppColors.primarySoft,
            child: Icon(Icons.south_west_rounded, size: 18, color: AppColors.primaryDark),
          ),
          title: Text('إيداع ${request.provider.label}', style: theme.textTheme.bodyMedium),
          subtitle: Text(
            '${Dates.full(request.createdAt)}${request.reviewNote == null ? '' : ' • ${request.reviewNote}'}',
            style: theme.textTheme.labelSmall,
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(Money.format(request.amount), style: theme.textTheme.titleSmall),
              StatusPill(status: request.status),
            ],
          ),
        ),
      for (final WithdrawalRequest request in withdrawals.take(5))
        ListTile(
          leading: CircleAvatar(
            backgroundColor: AppColors.warning.withValues(alpha: 0.15),
            child: Icon(Icons.north_east_rounded, size: 18, color: AppColors.warning),
          ),
          title: Text('سحب إلى ${request.provider.label}', style: theme.textTheme.bodyMedium),
          subtitle: Text(
            '${Dates.full(request.createdAt)}${request.reviewNote == null ? '' : ' • ${request.reviewNote}'}',
            style: theme.textTheme.labelSmall,
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(Money.format(request.amount), style: theme.textTheme.titleSmall),
              StatusPill(status: request.status),
            ],
          ),
        ),
    ];
    if (tiles.isEmpty) {
      return AppCard(
        child: Row(
          children: <Widget>[
            Icon(Icons.info_outline_rounded, color: theme.colorScheme.outline),
            AppSpacing.w8,
            Expanded(
              child: Text('لا توجد طلبات بعد. اضغط إيداع لشحن المحفظة.', style: theme.textTheme.bodySmall),
            ),
          ],
        ),
      );
    }
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          for (int i = 0; i < tiles.length; i++) ...<Widget>[
            tiles[i],
            if (i != tiles.length - 1) const Divider(height: 1),
          ],
        ],
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.status});

  final PaymentRequestStatus status;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (status) {
      PaymentRequestStatus.pending => AppColors.warning,
      PaymentRequestStatus.approved => AppColors.accent,
      PaymentRequestStatus.rejected => AppColors.danger,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.pillAll,
      ),
      child: Text(
        status.label,
        style: TextStyle(fontFamily: AppTextStyles.fontFamily, fontSize: 12, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
