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
import '../../auth/presentation/providers/auth_controller.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/format/numbers.dart';
import '../data/wallet_repository.dart';
import '../../../core/theme/app_text_styles.dart';

/// The one display size for money on this screen.
///
/// The balance and the cash in hand are the two numbers a person reads from
/// across the room; they share a style instead of each carrying its own, so the
/// type scale stays in one place.
const TextStyle _moneyDisplay = TextStyle(
  fontFamily: AppTextStyles.fontFamily,
  fontSize: 34,
  fontWeight: FontWeight.w800,
);

/// Wallet, manual deposits/withdrawals and daily/monthly reports.
/// Everything the wallet shows, with no app bar and no drawer, so the captain
/// dashboard can render it inside a tab. [WalletScreen] wraps it for the route.
class WalletBody extends ConsumerStatefulWidget {
  const WalletBody({super.key, this.captainView = false});

  final bool captainView;

  @override
  ConsumerState<WalletBody> createState() => _WalletBodyState();
}

class _WalletBodyState extends ConsumerState<WalletBody> {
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
    ref.invalidate(captainCashPositionProvider);
    ref.invalidate(customerWalletTotalsProvider);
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
      return SignInRequired(title: context.l10n.t('signInRequiredTitle'));
    }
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

    return RefreshIndicator(
        onRefresh: () async {
          _refresh();
          await ref.read(walletSummaryForProvider(_captain).future);
        },
        child: ListView(
          // Bottom padding clears the captain dashboard's tab bar: the wallet
          // is also rendered as a tab now, and its last row must be able to
          // scroll above the bar instead of stopping at it.
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 96),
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
                          padding: const EdgeInsets.all(AppSpacing.s8),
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
                            // The same number is two different things: a
                            // captain's earnings and a customer's top-up
                            // balance. Calling both «الرصيد المتاح» is how they
                            // came to read as one figure.
                            context.l10n.t(_captain
                                ? 'walletAvailableCaptain'
                                : 'walletAvailableCustomer'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s4),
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
                        // The number he acts on is the biggest one: what he can
                        // withdraw now, not what the total happens to be.
                        Money.format(data.available),
                        maxLines: 1,
                        softWrap: false,
                        style: _moneyDisplay.copyWith(color: AppColors.textPrimary),
                      ),
                    ),
                    // The arithmetic, on screen: a balance with a request under
                    // review explains itself only if the numbers behind it are
                    // visible. The stored balance stays whole; the pending
                    // amount is money committed, not money gone.
                    //
                    // «المتاح» is deliberately not one of them: it was the same
                    // number as the figure above it, printed a second time in
                    // smaller type. The lead figure says what the rider may
                    // spend; this row says what of it is already committed.
                    AppSpacing.h12,
                    Row(
                      key: const ValueKey<String>('wallet-arithmetic'),
                      children: <Widget>[
                        Expanded(
                          child: _Metric(
                            label: context.l10n.t('walletPending'),
                            value: Money.format(data.pendingWithdrawals),
                          ),
                        ),
                        Expanded(
                          child: _Metric(
                            label: context.l10n.t('walletTotal'),
                            value: Money.format(data.balance),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            // The role decides the layout, not only the queries. The flag used
            // to pick data sources while every row rendered for everyone, which
            // is how a customer ended up reading a captain's commission.
            if (_captain) ...<Widget>[
              AppSpacing.h12,
              const _CashInHandCard(),
              AppSpacing.h12,
              _MonthCard(report: month.valueOrNull),
            ] else ...<Widget>[
              AppSpacing.h12,
              const _CustomerTotalsCard(),
            ],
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
              subtitle: context.l10n.t(
                _captain ? 'walletMovementsCaptain' : 'walletMovementsCustomer',
                // `count` is formatted by the resolver, so it takes the number
                // and not a pre-formatted string.
                <String, Object?>{
                  'count': WalletRepository.transactionLimit,
                },
              ),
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
                // «أرباح» filters to earnings and commission. A customer has
                // neither, so the chip is a filter that can only empty the list.
                if (_captain)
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
                  return EmptyView(
                    title: 'لا توجد حركات مالية',
                    message: context.l10n.t(_captain
                        ? 'walletEmptyCaptain'
                        : 'walletEmptyCustomer'),
                    icon: Icons.receipt_long_outlined,
                  );
                }
                return AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < filtered.length; i++) ...<Widget>[
                        _TransactionTile(tx: filtered[i], captain: _captain),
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
    );
  }
}

/// The route: the same body inside the wallet chrome.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key, this.captainView = false});

  final bool captainView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ServiceScaffold(
      serviceId: captainView ? 'captain-wallet' : 'wallet',
      title: context.l10n.t('drawer_wallet'),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('wallet-refresh'),
          onPressed: () => refreshWallet(ref, captainView),
          icon: const Icon(Icons.refresh_rounded),
          tooltip: context.l10n.t('retry'),
        ),
      ],
      body: WalletBody(captainView: captainView),
    );
  }
}

/// One place for the seven invalidations, so the tab and the route refresh the
/// same things.
void refreshWallet(WidgetRef ref, bool captain) {
  ref.invalidate(walletSummaryForProvider(captain));
  ref.invalidate(walletTransactionsForProvider(captain));
  ref.invalidate(walletMonthReportForProvider(captain));
  ref.invalidate(topUpsForProvider(captain));
  ref.invalidate(withdrawalsForProvider(captain));
  ref.invalidate(walletSummaryProvider);
  ref.invalidate(walletTransactionsProvider);
}

/// What the captain is carrying in cash: its own card, its own number, and
/// never summed into the balance above it.
///
/// Cash in his hand is not money he owns — it is a debt to the platform, and the
/// one number on this screen that has to be impossible to read as savings. The
/// figures come from `captain_can_take_cash_order`, the same function that
/// refuses an accept, so the wallet and the accept screen cannot disagree.
class _CashInHandCard extends ConsumerWidget {
  const _CashInHandCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<CashPosition> cash = ref.watch(captainCashPositionProvider);
    return AppCard(
      key: const ValueKey<String>('wallet-cash-in-hand'),
      color: AppColors.warning.withValues(alpha: 0.06),
      borderColor: AppColors.warning.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.payments_rounded, color: AppColors.warning, size: 20),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  context.l10n.t('walletCashInHand'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          cash.when(
            loading: () => const SizedBox(
              height: 64,
              child: Center(child: CircularProgressIndicator()),
            ),
            // The column, the function or both can be absent — the cash work
            // lives on a branch that is not on main. Saying so is the honest
            // answer; a zero would tell a captain he owes nothing.
            error: (Object error, StackTrace stack) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  context.l10n.t('walletCashUnreadable'),
                  key: const ValueKey<String>('wallet-cash-unreadable'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                AppSpacing.h4,
                TextButton(
                  onPressed: () => ref.invalidate(captainCashPositionProvider),
                  child: Text(context.l10n.t('retry')),
                ),
              ],
            ),
            data: (CashPosition data) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    Money.format(data.inHand),
                    key: const ValueKey<String>('wallet-cash-amount'),
                    maxLines: 1,
                    softWrap: false,
                    style: _moneyDisplay.copyWith(color: AppColors.textPrimary),
                  ),
                ),
                if (data.committed > 0) ...<Widget>[
                  AppSpacing.h2,
                  Text(
                    context.l10n.t('walletCashCommitted', <String, Object?>{
                      'amount': Money.format(data.committed),
                    }),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                if (data.cap != null && data.settleNowAt != null) ...<Widget>[
                  AppSpacing.h8,
                  Text(
                    context.l10n.t('walletCashLimits', <String, Object?>{
                      'cap': Money.format(data.cap!),
                      'settle': Money.format(data.settleNowAt!),
                    }),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                if (data.blocked) ...<Widget>[
                  AppSpacing.h8,
                  Row(
                    children: <Widget>[
                      Icon(Icons.block_rounded, size: 16, color: AppColors.warning),
                      AppSpacing.w8,
                      Expanded(
                        child: Text(
                          context.l10n.t('walletCashBlocked'),
                          style: theme.textTheme.labelSmall
                              ?.copyWith(color: AppColors.warning),
                        ),
                      ),
                    ],
                  ),
                ],
                AppSpacing.h8,
                Text(
                  context.l10n.t('walletCashNotDebt'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.textSecondary,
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

/// The captain's month: earnings, commission, trips and the price of a km.
/// Captain rows, on the captain's screen only.
class _MonthCard extends StatelessWidget {
  const _MonthCard({required this.report});

  final WalletReport? report;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: const ValueKey<String>('wallet-month'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.insights_rounded, color: AppColors.primary, size: 20),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  context.l10n.t('walletMonthTitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Expanded(
                child: _Metric(
                  label: 'أرباح الشهر',
                  value: Money.format(report?.gross ?? 0, compact: true),
                ),
              ),
              Expanded(
                child: _Metric(
                  label: 'عمولة الشهر',
                  value: Money.format(report?.commission ?? 0, compact: true),
                ),
              ),
              Expanded(
                child: _Metric(
                  label: context.l10n.t((report?.trips ?? 0) == 1
                      ? 'walletTripsOne'
                      : 'walletTripsMany'),
                  value: Numbers.number(report?.trips ?? 0),
                ),
              ),
            ],
          ),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Expanded(
                child: _Metric(
                  label: 'كيلومترات الشهر',
                  value: '${(report?.distanceKm ?? 0).fmt(1)} كم',
                ),
              ),
              Expanded(
                child: _Metric(
                  label: 'متوسط سعر الكيلومتر',
                  value: Money.format(report?.avgPerKm ?? 0),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A customer's money in and money out, summed on the server.
///
/// Deliberately two different things side by side: «الشحن» is money he put in,
/// «اللى دفعه» is money that left. Neither is an earning, and neither is a
/// balance.
class _CustomerTotalsCard extends ConsumerWidget {
  const _CustomerTotalsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<CustomerTotals> totals = ref.watch(customerWalletTotalsProvider);
    return AppCard(
      key: const ValueKey<String>('wallet-customer-totals'),
      child: totals.when(
        loading: () => const SizedBox(
          height: 56,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (Object error, StackTrace stack) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              context.l10n.t('walletTotalsUnreadable'),
              key: const ValueKey<String>('wallet-totals-unreadable'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            AppSpacing.h4,
            TextButton(
              onPressed: () => ref.invalidate(customerWalletTotalsProvider),
              child: Text(context.l10n.t('retry')),
            ),
          ],
        ),
        data: (CustomerTotals data) => Row(
          children: <Widget>[
            Expanded(
              child: _Metric(
                label: context.l10n.t('walletToppedUp'),
                value: Money.format(data.toppedUp),
              ),
            ),
            Expanded(
              child: _Metric(
                label: context.l10n.t('walletSpent'),
                value: Money.format(data.spent),
              ),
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
    // Not an Expanded: the arithmetic row already wraps this in one, and an
    // Expanded inside an Expanded throws at build time. The caller owns the
    // flex, this owns the look.
    return Padding(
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
          AppSpacing.h2,
          Text(
            label,
            maxLines: 2,
            style: text.labelSmall?.copyWith(color: AppColors.textSecondary),
          ),
        ],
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
  const _TransactionTile({required this.tx, required this.captain});

  final WalletTransaction tx;

  /// A debit on a customer's wallet is a ride, a grocery order or a kitchen
  /// order. It is stored as `adjustment`, whose label is «تسوية» — a word that
  /// means nothing to the person who paid, so a customer reads «مدفوعات».
  final bool captain;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = tx.isCredit ? AppColors.accent : AppColors.danger;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Icon(_txIcon(tx.type), color: color, size: 18),
      ),
      title: Text(
        !captain && tx.type == WalletTransactionType.adjustment
            ? context.l10n.t('walletTxSpend')
            : tx.type.label,
        style: theme.textTheme.bodyMedium,
      ),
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
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s2),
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
