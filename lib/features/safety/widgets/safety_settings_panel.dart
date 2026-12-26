import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/safety_toggle_row.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../data/safety_settings.dart';
import '../providers/safety_providers.dart';
import 'female_captain_gate.dart';

/// Shared collapsible safety panel.
///
/// Collapsed it says how many switches are on; expanded it shows the same ten
/// switches as the Safety screen plus a shortcut to the contacts editor. It
/// reads and writes through [safetyControllerProvider], so a toggle here is
/// saved exactly like a toggle on `/settings/safety`.
class SafetySettingsPanel extends ConsumerStatefulWidget {
  const SafetySettingsPanel({super.key, this.initiallyExpanded = false});

  final bool initiallyExpanded;

  @override
  ConsumerState<SafetySettingsPanel> createState() => _SafetySettingsPanelState();
}

class _SafetySettingsPanelState extends ConsumerState<SafetySettingsPanel> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final AsyncValue<SafetySettings> async = ref.watch(safetySettingsProvider);
    final SafetySettings settings = ref.watch(safetyControllerProvider);
    final String? gender = ref.watch(currentUserProvider)?.gender;
    final bool loading = async.isLoading && !async.hasValue;

    return Semantics(
      container: true,
      label: context.l10n.t('safetyPanelTitle'),
      child: AppCard(
        key: const ValueKey<String>('safety-panel'),
        padding: const EdgeInsets.fromLTRB(AppSpacing.s16, AppSpacing.s8, AppSpacing.s8, AppSpacing.s8),
        borderColor: AppColors.success.withValues(alpha: 0.25),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.12),
                    borderRadius: AppRadius.mdAll,
                  ),
                  child: Icon(Icons.shield_rounded, size: 19, color: AppColors.success),
                ),
                AppSpacing.w12,
                Expanded(
                  child: Text(
                    loading
                        ? 'جارٍ تحميل إعدادات الأمان…'
                        : '${settings.visibleEnabledCountFor(gender)} إعدادات أمان مفعّلة',
                    key: const ValueKey<String>('safety-panel-summary'),
                    style: AppTextStyles.h4(AppColors.textPrimary),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('safety-panel-toggle'),
                  tooltip: _expanded ? 'طي لوحة الأمان' : 'عرض إعدادات الأمان',
                  onPressed: () => setState(() => _expanded = !_expanded),
                  icon: Icon(
                    _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            if (_expanded) ...<Widget>[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.only(left: AppSpacing.s8),
                child: Column(
                  children: <Widget>[
                    for (final SafetyToggle toggle in SafetyToggle.visibleFor(gender,
                        femalePreferenceStoredOn: settings.isOn(SafetyToggle.femaleDriverOnly),))
                      SafetyToggleRow(
                        id: 'panel-${toggle.dbColumn}',
                        icon: SafetyToggleMeta.of(toggle).icon,
                        title: SafetyToggleMeta.of(toggle).label,
                        description: SafetyToggleMeta.of(toggle).description,
                        value: settings.isOn(toggle),
                        onChanged: (bool next) async {
                          // Same gate as `/settings/safety`: the switch does not
                          // move for an account that is not a verified female.
                          if (toggle == SafetyToggle.femaleDriverOnly && next) {
                            final bool allowed = await ensureFemaleCaptainAllowed(context, ref);
                            if (!allowed) return;
                          }
                          ref.read(safetyControllerProvider.notifier).toggle(toggle);
                        },
                      ),
                  ],
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey<String>('safety-panel-edit-contacts'),
                  onPressed: () => context.push(AppRoutes.emergencySettings),
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: const Text('تعديل جهات الاتصال'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
