import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/state_views.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_widgets.dart' show kitchenErrorText;

/// `/cook/hours` — the days and hours she cooks.
///
/// Their own cooks complain that a kitchen cannot set its own opening hours. This
/// is where she sets them: one switch per day, two times when the switch is on.
///
/// Two decisions the screen makes for her, because both are the right default and
/// both are easy to change afterwards:
///
/// - **A day she turns on starts at 18:00–23:00.** Home kitchens here cook in the
///   evening; starting every day at midnight would be a number she has to correct
///   seven times.
/// - **A window that closes before it opens runs past midnight**, and the row says
///   so in words. A woman cooking 18:00 to 02:00 should not have to wonder whether
///   the app understood her.
///
/// The whole week is saved in one call: a half-saved week is a kitchen closed on a
/// day she cooks.
class KitchenHoursScreen extends ConsumerStatefulWidget {
  const KitchenHoursScreen({super.key, required this.kitchenId});

  static const String screenKey = 'kitchen-hours-screen';

  final String kitchenId;

  @override
  ConsumerState<KitchenHoursScreen> createState() => _KitchenHoursScreenState();
}

class _KitchenHoursScreenState extends ConsumerState<KitchenHoursScreen> {
  /// The draft she is editing. Null while the stored week is still loading.
  Map<int, ({TimeOfDayValue opens, TimeOfDayValue closes})>? _draft;
  bool _busy = false;

  /// Sunday first, matching `weekday` 0 = Sunday. The names come from the ARB
  /// like every other word on the screen.
  String _dayName(BuildContext context, int weekday) =>
      context.l10n.t('cookDay_$weekday');

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<KitchenHoursDay>> stored =
        ref.watch(kitchenHoursProvider(widget.kitchenId));

    return Scaffold(
      key: const ValueKey<String>(KitchenHoursScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppPageBar(title: context.l10n.t('cookHoursTitle')),
      body: SafeArea(
        child: stored.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 72),
          error: (Object error, StackTrace _) => ErrorState(
            message: context.l10n.t('cookHoursLoadError'),
            onRetry: () => ref.invalidate(kitchenHoursProvider(widget.kitchenId)),
          ),
          data: (List<KitchenHoursDay> days) {
            _draft ??= <int, ({TimeOfDayValue opens, TimeOfDayValue closes})>{
              for (final KitchenHoursDay day in days)
                day.weekday: (opens: day.opensAt, closes: day.closesAt),
            };
            final Map<int, ({TimeOfDayValue opens, TimeOfDayValue closes})> draft =
                _draft!;
            return ListView(
              padding: AppSpacing.page,
              children: <Widget>[
                Text(
                  context.l10n.t('cookHoursHint'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                AppSpacing.h12,
                AppCard(
                  child: Column(
                    children: <Widget>[
                      for (int weekday = 0; weekday < 7; weekday++) ...<Widget>[
                        if (weekday > 0) const Divider(height: AppSpacing.s16),
                        _dayRow(context, weekday, draft),
                      ],
                    ],
                  ),
                ),
                AppSpacing.h16,
                PrimaryButton(
                  key: const ValueKey<String>('cook-hours-save'),
                  label: context.l10n.t('cookHoursSave'),
                  loading: _busy,
                  onPressed: _busy ? null : () => _save(draft),
                ),
                AppSpacing.h12,
                // The other half of the rule, said out loud: her switch closes
                // the kitchen now, the week says when it opens by itself.
                Text(
                  context.l10n.t('cookHoursSwitchNote'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _dayRow(
    BuildContext context,
    int weekday,
    Map<int, ({TimeOfDayValue opens, TimeOfDayValue closes})> draft,
  ) {
    final ({TimeOfDayValue opens, TimeOfDayValue closes})? day = draft[weekday];
    final bool on = day != null;
    return Padding(
      key: ValueKey<String>('cook-hours-day-$weekday'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _dayName(context, weekday),
                  style: on
                      ? AppTextStyles.body13Strong(AppColors.textPrimary)
                      : AppTextStyles.body13(AppColors.textSecondary),
                ),
              ),
              Switch(
                key: ValueKey<String>('cook-hours-switch-$weekday'),
                value: on,
                onChanged: (bool value) => setState(() {
                  if (value) {
                    // The evening default: what a home kitchen actually does.
                    draft[weekday] = (
                      opens: const TimeOfDayValue(18 * 60),
                      closes: const TimeOfDayValue(23 * 60),
                    );
                  } else {
                    draft.remove(weekday);
                  }
                }),
              ),
            ],
          ),
          if (day != null) ...<Widget>[
            AppSpacing.h4,
            Row(
              children: <Widget>[
                Expanded(
                  child: _timeChip(
                    context,
                    key: 'cook-hours-opens-$weekday',
                    label: context.l10n.t('cookHoursOpens'),
                    value: day.opens,
                    onPicked: (TimeOfDayValue value) => setState(() {
                      draft[weekday] = (opens: value, closes: day.closes);
                    }),
                  ),
                ),
                AppSpacing.w8,
                Expanded(
                  child: _timeChip(
                    context,
                    key: 'cook-hours-closes-$weekday',
                    label: context.l10n.t('cookHoursCloses'),
                    value: day.closes,
                    onPicked: (TimeOfDayValue value) => setState(() {
                      draft[weekday] = (opens: day.opens, closes: value);
                    }),
                  ),
                ),
              ],
            ),
            if (day.closes.minutes <= day.opens.minutes) ...<Widget>[
              AppSpacing.h4,
              Text(
                context.l10n.t('cookHoursPastMidnight'),
                key: ValueKey<String>('cook-hours-overnight-$weekday'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _timeChip(
    BuildContext context, {
    required String key,
    required String label,
    required TimeOfDayValue value,
    required ValueChanged<TimeOfDayValue> onPicked,
  }) {
    return InkWell(
      key: ValueKey<String>(key),
      borderRadius: AppRadius.mdAll,
      onTap: () async {
        final TimeOfDay? picked = await showTimePicker(
          context: context,
          initialTime: TimeOfDay(hour: value.hour, minute: value.minute),
          // Arabic 12-hour clock with ص/م: the way a time is said out loud here.
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
            child: child ?? const SizedBox.shrink(),
          ),
        );
        if (picked == null) return;
        onPicked(TimeOfDayValue(picked.hour * 60 + picked.minute));
      },
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s12,
          vertical: AppSpacing.s8,
        ),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: AppRadius.mdAll,
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.schedule_rounded, size: 16, color: AppColors.primaryDark),
            AppSpacing.w8,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                  Text(
                    value.display,
                    key: ValueKey<String>('$key-value'),
                    style: AppTextStyles.body13Strong(AppColors.textPrimary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(
    Map<int, ({TimeOfDayValue opens, TimeOfDayValue closes})> draft,
  ) async {
    setState(() => _busy = true);
    try {
      final List<KitchenHoursDay> days = draft.entries
          .map((MapEntry<int, ({TimeOfDayValue opens, TimeOfDayValue closes})> e) =>
              KitchenHoursDay(
                weekday: e.key,
                opensAt: e.value.opens,
                closesAt: e.value.closes,
              ))
          .toList()
        ..sort((KitchenHoursDay a, KitchenHoursDay b) => a.weekday.compareTo(b.weekday));

      await ref
          .read(kitchenRepositoryProvider)
          .setKitchenHours(widget.kitchenId, days);
      if (!mounted) return;
      ref.invalidate(kitchenHoursProvider(widget.kitchenId));
      showAppSnack(context, context.l10n.t('cookHoursSaved'));
    } on KitchenException catch (error) {
      if (!mounted) return;
      showAppSnack(context, kitchenErrorText(context, error.code), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
