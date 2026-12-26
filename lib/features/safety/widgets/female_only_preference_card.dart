import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/female_only_store.dart';
import '../data/female_only_window.dart';
import '../data/safety_settings.dart';
import '../providers/safety_providers.dart';
import 'female_captain_gate.dart';

/// «سائقات فقط» as a preference with a time window (0076).
///
/// The plain toggle in [SafetySettingsPanel] stays the on/off switch — it is what
/// the twelve-column model, the snapshot and the existing tests know. This card
/// adds the third state the product owner asked for: on, but only from a time she
/// picks. Choosing a mode writes the boolean *and* the window in one row update,
/// so the two can never disagree, and the database reads the window itself
/// (`female_only_window_active`) — the app never decides who may take a ride.
class FemaleOnlyPreferenceCard extends ConsumerStatefulWidget {
  const FemaleOnlyPreferenceCard({
    super.key,
    required this.gender,
    required this.enabled,
    this.genderVerified = false,
  });

  /// `users.gender` of the signed-in account; `null` = not filled yet.
  final String? gender;

  /// True after an admin approves her national ID.
  final bool genderVerified;

  /// The current `female_driver_only` value, read by the screen.
  final bool enabled;

  static const String cardKey = 'female-only-preference-card';
  static const String offKey = 'female-only-mode-off';
  static const String alwaysKey = 'female-only-mode-always';
  static const String afterKey = 'female-only-mode-after';
  static const String fromKey = 'female-only-from';
  static const String toKey = 'female-only-to';

  @override
  ConsumerState<FemaleOnlyPreferenceCard> createState() => _FemaleOnlyPreferenceCardState();
}

class _FemaleOnlyPreferenceCardState extends ConsumerState<FemaleOnlyPreferenceCard> {
  bool _busy = false;

  /// The verification gate, exactly as the toggle applies it: a declared and
  /// verified female account, nothing else. A man never sees this card.
  bool get _allowed => widget.gender == 'female' && widget.genderVerified;

  Future<void> _apply(FemaleOnlyWindow next) async {
    if (!_allowed) {
      // The same message as the switch: the reason, the upload, and a way out.
      final bool allowed = await ensureFemaleCaptainAllowed(context, ref);
      if (!allowed || !mounted) return;
    }
    final FemaleOnlyStore? store = ref.read(femaleOnlyStoreProvider);
    if (store == null) return;

    setState(() => _busy = true);
    try {
      await store.write(next);
      // Keep the twelve-column model in step: it is what the snapshot freezes
      // into `requests.safety_snapshot` at booking time.
      final bool currentlyOn =
          ref.read(safetyControllerProvider).isOn(SafetyToggle.femaleDriverOnly);
      if (currentlyOn != next.isOn) {
        ref.read(safetyControllerProvider.notifier).toggle(SafetyToggle.femaleDriverOnly);
      }
      ref.invalidate(femaleOnlyWindowProvider);
    } catch (_) {
      if (mounted) showAppSnack(context, context.l10n.t('femaleOnlySaveFailed'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickTime({required FemaleOnlyWindow current, required bool isFrom}) async {
    final int minutes = isFrom ? current.fromMinutes : current.toMinutes;
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      helpText: context.l10n.t(isFrom ? 'femaleOnlyFrom' : 'femaleOnlyTo'),
    );
    if (picked == null) return;
    final int value = picked.hour * 60 + picked.minute;
    await _apply(
      current.copyWith(
        mode: FemaleOnlyMode.afterTime,
        fromMinutes: isFrom ? value : current.fromMinutes,
        toMinutes: isFrom ? current.toMinutes : value,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Men and unfilled profiles have nothing to choose here; the toggle's own
    // "for women only" note covers discoverability.
    if (widget.gender != null && widget.gender != 'female') return const SizedBox.shrink();

    final AsyncValue<FemaleOnlyWindow?> async = ref.watch(femaleOnlyWindowProvider);
    final Object? readError = async.error;
    if (readError != null) {
      // The read failed. Hiding the card made her window look absent while the
      // server still enforced it: say what failed, and offer the retry.
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.s12),
        child: AppCard(
          key: const ValueKey<String>(FemaleOnlyPreferenceCard.cardKey),
          child: Row(
            children: <Widget>[
              Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.danger),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  AppErrors.message(readError),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ),
              TextButton(
                onPressed: () => ref.invalidate(femaleOnlyWindowProvider),
                child: Text(context.l10n.t('retry')),
              ),
            ],
          ),
        ),
      );
    }
    final FemaleOnlyWindow? window = async.valueOrNull;
    // 0076 not applied (or no session): the plain toggle is the whole feature.
    if (window == null) return const SizedBox.shrink();

    final FemaleOnlyWindow current = widget.enabled
        ? (window.mode == FemaleOnlyMode.off ? FemaleOnlyWindow.always : window)
        : FemaleOnlyWindow.off;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s12),
      child: AppCard(
        key: const ValueKey<String>(FemaleOnlyPreferenceCard.cardKey),
        semanticLabel: context.l10n.t('femaleOnlyTitle'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.female_rounded, size: 18, color: AppColors.primary),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    context.l10n.t('femaleOnlyTitle'),
                    style: AppTextStyles.h4(AppColors.textPrimary),
                  ),
                ),
              ],
            ),
            AppSpacing.h4,
            Text(
              context.l10n.t('femaleOnlyDesc'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h8,
            _ModeRow(
              rowKey: FemaleOnlyPreferenceCard.offKey,
              label: context.l10n.t('femaleOnlyModeOff'),
              selected: current.mode == FemaleOnlyMode.off,
              busy: _busy,
              onTap: () => _apply(FemaleOnlyWindow.off),
            ),
            _ModeRow(
              rowKey: FemaleOnlyPreferenceCard.alwaysKey,
              label: context.l10n.t('femaleOnlyModeAlways'),
              selected: current.mode == FemaleOnlyMode.always,
              busy: _busy,
              onTap: () => _apply(FemaleOnlyWindow.always),
            ),
            _ModeRow(
              rowKey: FemaleOnlyPreferenceCard.afterKey,
              label: context.l10n.t('femaleOnlyModeAfter'),
              selected: current.mode == FemaleOnlyMode.afterTime,
              busy: _busy,
              onTap: () => _apply(
                current.copyWith(mode: FemaleOnlyMode.afterTime),
              ),
            ),
            if (current.mode == FemaleOnlyMode.afterTime) ...<Widget>[
              AppSpacing.h8,
              Row(
                children: <Widget>[
                  Expanded(
                    child: _TimeChip(
                      chipKey: FemaleOnlyPreferenceCard.fromKey,
                      label: context.l10n.t('femaleOnlyFrom'),
                      value: FemaleOnlyWindow.formatMinutes(current.fromMinutes),
                      onTap: _busy ? null : () => _pickTime(current: current, isFrom: true),
                    ),
                  ),
                  AppSpacing.w8,
                  Expanded(
                    child: _TimeChip(
                      chipKey: FemaleOnlyPreferenceCard.toKey,
                      label: context.l10n.t('femaleOnlyTo'),
                      value: FemaleOnlyWindow.formatMinutes(current.toMinutes),
                      onTap: _busy ? null : () => _pickTime(current: current, isFrom: false),
                    ),
                  ),
                ],
              ),
              AppSpacing.h4,
              Text(
                context.l10n.t('femaleOnlyWindowNote'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModeRow extends StatelessWidget {
  const _ModeRow({
    required this.rowKey,
    required this.label,
    required this.selected,
    required this.busy,
    required this.onTap,
  });

  final String rowKey;
  final String label;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: ValueKey<String>(rowKey),
      onTap: busy ? null : onTap,
      borderRadius: AppRadius.smAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
        child: Row(
          children: <Widget>[
            Icon(
              selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              size: 18,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
            AppSpacing.w8,
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.body13(
                  selected ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeChip extends StatelessWidget {
  const _TimeChip({
    required this.chipKey,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String chipKey;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: ValueKey<String>(chipKey),
      onTap: onTap,
      borderRadius: AppRadius.smAll,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: AppSpacing.s8),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: AppRadius.smAll,
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.schedule_rounded, size: 16, color: AppColors.primary),
            AppSpacing.w8,
            Expanded(
              child: Text(
                '$label $value',
                style: AppTextStyles.body13(AppColors.primaryDeep),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
