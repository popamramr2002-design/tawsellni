import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../format/numbers.dart';

/// Large monospace digits the rider reads to the captain before the trip
/// starts. Never put this value in a tooltip or a share sheet.
///
/// A code is read digit by digit, never as a number: "6922" is six-nine-two-two,
/// and formatting it through `Numbers.number` produced «6,922» — a thousands
/// separator that a screen reader reads as "six thousand nine hundred
/// twenty-two", and that turns a leading zero into no zero at all. Both cards
/// that use this widget (the ride code and the delivery code) are four digits a
/// person says out loud, so the semantics label says them the same way.
class PinDisplay extends StatelessWidget {
  const PinDisplay({
    super.key,
    required this.pin,
    this.length = 4,
    this.label = '',
    this.note,
    this.obscured = false,
    this.compact = false,
  });

  final String pin;
  final int length;

  /// Visible caption above the boxes. Empty when the card around it already
  /// says which code this is, so the same words are not read twice.
  final String label;

  final String? note;
  final bool obscured;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final String western = Numbers.normalisePhone(pin);
    final List<String> digits = List<String>.generate(
      length,
      (int index) => index < western.length ? western[index] : '•',
    );

    final String spoken = digits.where((String digit) => digit != '•').join(' ');
    final String semantics = obscured
        ? label
        : <String>[if (label.isNotEmpty) label, spoken]
            .where((String part) => part.isNotEmpty)
            .join(': ');

    return Semantics(
      label: semantics,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (label.isNotEmpty) Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
          if (label.isNotEmpty) AppSpacing.h8,
          Row(
            key: const ValueKey<String>('pin-display'),
            mainAxisAlignment: MainAxisAlignment.center,
            textDirection: TextDirection.ltr,
            children: <Widget>[
              for (int i = 0; i < digits.length; i++) ...<Widget>[
                Container(
                  width: compact ? 38 : 52,
                  height: compact ? 46 : 60,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: AppRadius.mdAll,
                    border: Border.all(color: AppColors.primary.withValues(alpha: 0.18)),
                  ),
                  child: Text(
                    obscured ? '•' : digits[i],
                    style: (compact ? AppTextStyles.h2(AppColors.primaryDeep) : AppTextStyles.display32(AppColors.primaryDeep))
                        .copyWith(fontFamily: 'monospace', fontWeight: FontWeight.w800),
                  ),
                ),
                if (i != digits.length - 1) SizedBox(width: compact ? 6 : 10),
              ],
            ],
          ),
          if (note != null) ...<Widget>[
            AppSpacing.h8,
            Text(note!, textAlign: TextAlign.center, style: AppTextStyles.micro9(AppColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}
