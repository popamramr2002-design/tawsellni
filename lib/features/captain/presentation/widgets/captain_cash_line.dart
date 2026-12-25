import 'package:material_ui/material_ui.dart';

import '../../../../core/format/numbers.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../data/captain_repository.dart';

/// The cash this request puts in his hand, said before he accepts it.
///
/// Silent on every request that carries no kitchen cash, which is most of them:
/// a ride is not a cash order and a line of zeros on every ride would train him
/// to ignore the one that matters. When the gate would refuse, it says why in his
/// own words and the number he is already holding, because «مش مسموح» without a
/// reason is a sentence he cannot act on.
class CaptainCashLine extends StatelessWidget {
  const CaptainCashLine({super.key, required this.cash});

  /// Null when the request carries no kitchen cash, which is most requests.
  final CaptainCashPreview? cash;

  @override
  Widget build(BuildContext context) {
    final CaptainCashPreview? cash = this.cash;
    if (cash == null || cash.dueAmount <= 0) return const SizedBox.shrink();

    final bool blocked = !cash.ok;
    final String held = cash.cashInHand.fmt(0);
    final String due = cash.dueAmount.fmt(0);
    final String total = (cash.cashInHand + cash.dueAmount).fmt(0);
    final String cap = (cash.cap ?? 0).fmt(0);

    // Three numbers on one line: what he holds, what this order adds, and where
    // that leaves him against the cap. A captain should see the accumulation
    // before he presses — a refusal he reads afterwards is a wall, a running
    // total is a rule he can work with. The cap and the settle line are the
    // panel's numbers, never literals here.
    final String running = context.l10n.t('captainCashRunning', <String, Object?>{
      'held': held,
      'due': due,
      'total': total,
      'cap': cap,
    });

    final double settleAt = cash.settleNowAt ?? 0;
    final String settle = settleAt.fmt(0);

    // What he needs to hear on top of the numbers: the reason he cannot take it,
    // or the line he is about to cross.
    final String? note = blocked
        ? switch (cash.reason) {
            'settle_first' =>
              context.l10n.t('captainCashSettleFirst', <String, Object?>{'settle': settle}),
            'past_daily_deadline' => context.l10n.t('captainCashPastDeadline'),
            'over_cap' => context.l10n.t('captainCashOverCap'),
            _ => context.l10n.t('captainCashUnknown'),
          }
        : (settleAt > 0 && cash.cashInHand + cash.dueAmount >= settleAt
            ? context.l10n.t('captainCashSettleAt', <String, Object?>{'settle': settle})
            : null);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            blocked ? Icons.info_outline_rounded : Icons.payments_rounded,
            size: 18,
            color: blocked ? AppColors.danger : AppColors.primaryDark,
          ),
          AppSpacing.w8,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // A captain who is refused reads the first four words and nothing
                // else, so on a refusal the reason leads and the arithmetic
                // follows it. When he may take it the numbers lead, because the
                // numbers are the news.
                if (blocked && note != null) ...<Widget>[
                  Text(
                    note,
                    key: const ValueKey<String>('captain-cash-note'),
                    style: AppTextStyles.caption11Strong(AppColors.danger),
                  ),
                  const SizedBox(height: AppSpacing.s2),
                ],
                Text(
                  running,
                  key: const ValueKey<String>('captain-cash-line'),
                  style: AppTextStyles.caption11Strong(
                    blocked ? AppColors.danger : AppColors.textPrimary,
                  ),
                ),
                if (!blocked && note != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.s2),
                  Text(
                    note,
                    key: const ValueKey<String>('captain-cash-note'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
