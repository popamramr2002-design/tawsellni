import 'package:material_ui/material_ui.dart';

import '../format/numbers.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../theme/design_rules.dart';
import 'app_card.dart';

/// One line of a [MoneyBreakdown].
@immutable
class MoneyLine {
  const MoneyLine(this.label, this.amount, {this.note});

  final String label;
  final num amount;

  /// A qualifier under the label - «مجانًا», «خصم أول طلب».
  final String? note;
}

/// An itemised total: food, delivery, service fee, then the total.
///
/// It exists because the block it replaces read as a paragraph. Every row was
/// the same weight, the same colour and the same distance from its neighbour,
/// and the total was only slightly bolder than the rows above it - so a reader
/// scanning for "what do I pay" had to read all four lines.
///
/// What makes it a table instead:
/// - a hairline between rows, so the eye finds the row boundaries without
///   reading them;
/// - amounts in a column that holds its width, right-aligned, with tabular
///   figures, so the decimal points line up down the column;
/// - a total row that is a different surface step with a heavier rule above it
///   and the largest weight in the block.
///
/// Right-to-left first: the label takes the start, the amount the end, and a
/// longer number widens the column instead of pushing the label out.
class MoneyBreakdown extends StatelessWidget {
  const MoneyBreakdown({
    super.key,
    required this.lines,
    required this.total,
    this.totalLabel,
    this.footnote,
    this.compact = false,
  });

  final List<MoneyLine> lines;

  /// The amount the reader is actually looking for.
  final num total;

  /// Defaults to the localised «الإجمالي» supplied by the caller's ARB.
  final String? totalLabel;

  /// Anything that belongs under the total: a refund note, a payment method.
  final String? footnote;

  /// Drops the padding for use inside a sheet or a dense list.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle labelStyle = compact
        ? AppTextStyles.caption11(AppColors.textSecondary)
        : AppTextStyles.body13(AppColors.textSecondary);
    final TextStyle amountStyle = (compact
            ? AppTextStyles.caption11(AppColors.textPrimary)
            : AppTextStyles.body13(AppColors.textPrimary))
        .copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]);

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int i = 0; i < lines.length; i++) ...<Widget>[
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? AppSpacing.s12 : AppSpacing.s16,
                vertical: compact ? AppSpacing.s8 : AppSpacing.s12,
              ),
              child: _Row(
                label: lines[i].label,
                note: lines[i].note,
                amount: Numbers.money(lines[i].amount),
                labelStyle: labelStyle,
                amountStyle: amountStyle,
              ),
            ),
            if (i != lines.length - 1)
              const Divider(height: 1, thickness: 1, color: AppColors.border),
          ],
          // The total is not another row: it sits on its own surface step, under
          // a heavier rule, in the largest weight in the block.
          Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              border: Border(top: BorderSide(color: AppColors.primary, width: 1.5)),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(AppRadius.lg - 1)),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? AppSpacing.s12 : AppSpacing.s16,
              vertical: compact ? AppSpacing.s10 : AppSpacing.s12,
            ),
            child: _Row(
              label: totalLabel ?? '',
              amount: Numbers.money(total),
              labelStyle: AppTextStyles.h4(AppColors.textPrimary),
              amountStyle: AppTextStyles.h3(AppColors.textPrimary)
                  .copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]),
            ),
          ),
          if (footnote != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s16, AppSpacing.s8, AppSpacing.s16, AppSpacing.s12),
              child: Text(footnote!, style: theme.textTheme.labelSmall),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.amount,
    required this.labelStyle,
    required this.amountStyle,
    this.note,
  });

  final String label;
  final String amount;
  final String? note;
  final TextStyle labelStyle;
  final TextStyle amountStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: labelStyle),
              if (note != null)
                Text(note!, style: DesignRules.captionStyle),
            ],
          ),
        ),
        AppSpacing.w12,
        // The amount never wraps and never shrinks: a number that breaks across
        // two lines stops being a column.
        Text(amount, style: amountStyle, textAlign: TextAlign.end, softWrap: false),
      ],
    );
  }
}
