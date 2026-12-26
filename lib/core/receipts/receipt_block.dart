import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// One shape for the money on every receipt in the app.
///
/// Items 119 and 120 of the agreement list: every receipt reads the same way,
/// and the newest one is that shape. What is shared is the *arrangement* — the
/// lines in a fixed order, the same weights, the same colours for paid, due and
/// total — and not the fields: a kitchen receipt carries food, commission and a
/// delivery fee; a trip carries a fare and a distance; a captain's slip carries
/// an earning and a commission. The block prints the lines it is handed, in the
/// order it is handed them, so nothing is dropped to fit a common shape.
enum ReceiptLineKind {
  /// A fact about the money that is neither paid nor owed: a method, a rate.
  plain,

  /// Money that moved: the customer paid it, the captain earned it.
  paid,

  /// Money still owed, or charged.
  due,

  /// The number the receipt exists to state.
  total,
}

class ReceiptLine {
  const ReceiptLine(
    this.label,
    this.value, {
    this.kind = ReceiptLineKind.plain,
    this.key,
  });

  final String label;
  final String value;
  final ReceiptLineKind kind;
  final Key? key;
}

/// The money, in one arrangement, wherever it is printed.
class ReceiptBlock extends StatelessWidget {
  const ReceiptBlock({
    super.key,
    required this.lines,
    this.semanticKey,
  });

  final List<ReceiptLine> lines;

  /// The key the screen or a test reaches the block by.
  final String? semanticKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: semanticKey == null ? null : ValueKey<String>(semanticKey!),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      padding: const EdgeInsets.all(AppSpacing.s12),
      child: Column(
        children: <Widget>[
          for (final ReceiptLine line in lines) _row(context, line),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, ReceiptLine line) {
    final bool total = line.kind == ReceiptLineKind.total;
    final Color valueColor = switch (line.kind) {
      ReceiptLineKind.paid => AppColors.success,
      ReceiptLineKind.due => AppColors.danger,
      ReceiptLineKind.total => AppColors.primary,
      ReceiptLineKind.plain => AppColors.textPrimary,
    };
    return Padding(
      key: line.key,
      padding: EdgeInsets.only(
        top: total ? AppSpacing.s8 : AppSpacing.s2,
        bottom: AppSpacing.s2,
      ),
      child: Column(
        children: <Widget>[
          if (total) ...<Widget>[
            Divider(height: 1, color: Theme.of(context).dividerColor),
            AppSpacing.h8,
          ],
          Row(
            children: <Widget>[
              Text(
                line.label,
                style: total
                    ? AppTextStyles.body13(AppColors.textPrimary)
                    : AppTextStyles.caption11(AppColors.textSecondary),
              ),
              const Spacer(),
              Text(
                line.value,
                style: total ? AppTextStyles.h3(valueColor) : AppTextStyles.body13(valueColor),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
