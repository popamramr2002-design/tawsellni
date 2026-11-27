import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../utils/arabic_digits.dart';

/// Large monospace digits the rider reads to the captain before the trip
/// starts. Never put this value in a tooltip or a share sheet.
class PinDisplay extends StatelessWidget {
  const PinDisplay({
    super.key,
    required this.pin,
    this.length = 4,
    this.label = 'رمز الرحلة',
    this.note = 'لا تشاركه إلا مع الكابتن',
    this.obscured = false,
    this.compact = false,
  });

  final String pin;
  final int length;
  final String label;
  final String? note;
  final bool obscured;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final String western = ArabicDigits.normalisePhone(pin);
    final List<String> digits = List<String>.generate(
      length,
      (int index) => index < western.length ? western[index] : '•',
    );

    return Semantics(
      label: '$label: ${obscured ? 'مخفي' : ArabicDigits.format(int.tryParse(western) ?? 0)}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
          AppSpacing.h8,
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
                    obscured ? '•' : ArabicDigits.toArabic(digits[i]),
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
