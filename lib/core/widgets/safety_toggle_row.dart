import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// One safety setting: icon + Arabic title + explanation + switch.
///
/// Used by `SafetySettingsPanel` (Step 4) for all ten toggles, so the panel is
/// just a list of these rows and every switch is keyboard/screen-reader ready.
class SafetyToggleRow extends StatelessWidget {
  const SafetyToggleRow({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.isNew = false,
    this.tint,
    this.id,
  });

  /// Stable suffix for the switch key. Defaults to [title] so every existing
  /// caller keeps `safety-toggle-<title>`; the Safety screen passes the database
  /// column instead, which stays stable if the Arabic copy is edited.
  final String? id;

  final IconData icon;
  final String title;
  final String description;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;
  final bool isNew;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final Color color = tint ?? AppColors.primary;
    return Semantics(
      toggled: value,
      enabled: enabled,
      label: '$title. $description',
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: AppRadius.mdAll,
                ),
                child: Icon(icon, size: 20, color: color),
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(title, style: AppTextStyles.h4(AppColors.textPrimary)),
                        ),
                        if (isNew) ...<Widget>[
                          AppSpacing.w8,
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.secondarySoft,
                              borderRadius: AppRadius.pillAll,
                            ),
                            child: Text(
                              'جديد',
                              style: AppTextStyles.micro9(AppColors.secondary)
                                  .copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(description, style: AppTextStyles.caption11(AppColors.textSecondary)),
                  ],
                ),
              ),
              AppSpacing.w8,
              Switch(
                key: ValueKey<String>('safety-toggle-${id ?? title}'),
                value: value,
                onChanged: enabled ? onChanged : null,
                activeThumbColor: Colors.white,
                activeTrackColor: AppColors.success,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
