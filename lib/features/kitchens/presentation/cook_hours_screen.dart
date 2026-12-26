import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_widgets.dart';

/// Her week, on its own screen.
///
/// Not a section inside her settings: her settings already have a save at the
/// bottom for the form, and a second green button in the middle of it means the
/// day she fixes her minimum order and taps the wrong one she loses the edit and
/// never learns why. One screen, one save.
class CookHoursScreen extends ConsumerWidget {
  const CookHoursScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<CookKitchen>> kitchens =
        ref.watch(myKitchensProvider);
    return ServiceScaffold(
      serviceId: 'cook-hours',
      title: context.l10n.t('cookHoursTitle'),
      screenKey: const ValueKey<String>('cook-hours-screen'),
      body: kitchens.when(
        loading: () => const LoadingSkeleton(itemCount: 3, height: 96),
        error: (Object error, StackTrace _) => ErrorState(
          message: kitchenErrorText(
              context, error is KitchenException ? error.code : 'generic'),
          onRetry: () => ref.invalidate(myKitchensProvider),
        ),
        data: (List<CookKitchen> list) {
          if (list.isEmpty) {
            return Center(
              child: EmptyState(
                title: context.l10n.t('cookPendingTitle'),
                message: context.l10n.t('cookPendingBody'),
              ),
            );
          }
          return ListView(
            padding: AppSpacing.page,
            children: <Widget>[_HoursSection(kitchenId: list.first.id)],
          );
        },
      ),
    );
  }
}

/// Her week: seven days, when she opens and when she shuts.
///
/// Built for one thumb on a phone. Two things make that work: a day she has not
/// set is one tap from being set, and one day can be copied to the rest — seven
/// rows typed by hand is the form people abandon halfway, and most kitchens keep
/// the same hours six days and differ on one.
///
/// Overnight is a choice, not a validation error. A kitchen that shuts at two in
/// the morning is normal for food; the form stores the close as it was given and
/// the database reads a close at or before the open as a window past midnight.
class _HoursSection extends ConsumerStatefulWidget {
  const _HoursSection({required this.kitchenId});

  final String kitchenId;

  @override
  ConsumerState<_HoursSection> createState() => _HoursSectionState();
}

class _HoursSectionState extends ConsumerState<_HoursSection> {
  /// Null until the read lands or she changes something. The provider's value is
  /// the truth; this is only what she has touched since.
  List<KitchenHours>? _draft;
  bool _saving = false;

  /// Postgres' `extract(dow)` runs Sunday 0 to Saturday 6, and 7 January 2024 was
  /// a Sunday — so this is the anchor that turns a dow into a name without a
  /// second numbering to get wrong.
  static DateTime _dayDate(int weekday) => DateTime(2024, 1, 7 + weekday);

  KitchenHours? _for(int weekday) =>
      _draft?.where((KitchenHours h) => h.weekday == weekday).firstOrNull;

  void _set(int weekday, {int? opens, int? closes}) {
    final List<KitchenHours> next =
        List<KitchenHours>.of(_draft ?? <KitchenHours>[]);
    final KitchenHours? existing = _for(weekday);
    final KitchenHours row = existing == null
        ? KitchenHours(
            weekday: weekday,
            opensMinutes: opens ?? 10 * 60,
            closesMinutes: closes ?? 23 * 60,
          )
        : existing.copyWith(opensMinutes: opens, closesMinutes: closes);
    next.removeWhere((KitchenHours h) => h.weekday == weekday);
    next.add(row);
    next.sort(
        (KitchenHours a, KitchenHours b) => a.weekday.compareTo(b.weekday));
    setState(() => _draft = next);
  }

  void _close(int weekday) {
    final List<KitchenHours> next =
        List<KitchenHours>.of(_draft ?? <KitchenHours>[])
          ..removeWhere((KitchenHours h) => h.weekday == weekday);
    setState(() => _draft = next);
  }

  Future<void> _pick(int weekday, {required bool open}) async {
    final KitchenHours? row = _for(weekday);
    final int current =
        open ? (row?.opensMinutes ?? 10 * 60) : (row?.closesMinutes ?? 23 * 60);
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null) return;
    final int minutes = picked.hour * 60 + picked.minute;
    _set(weekday, opens: open ? minutes : null, closes: open ? null : minutes);
  }

  Future<void> _save() async {
    final List<KitchenHours> hours = _draft ?? const <KitchenHours>[];
    setState(() => _saving = true);
    try {
      final int written = await ref
          .read(kitchenRepositoryProvider)
          .saveKitchenHours(widget.kitchenId, hours);
      ref.invalidate(myKitchenHoursProvider(widget.kitchenId));
      if (!mounted) return;
      // Two different outcomes, two different sentences. A week with every day
      // closed writes nothing, and the same silence for "saved" and "nothing to
      // save" is how a cook believes she set hours she never set.
      if (written == 0) {
        AppToast.show(context, context.l10n.t('cookHoursNothingToSave'),
            tone: AppToastTone.warning);
      } else {
        AppToast.success(context, context.l10n.t('cookHoursSaved'));
      }
      setState(() => _draft = null);
    } on KitchenException catch (error) {
      if (mounted) {
        AppToast.error(context, kitchenErrorText(context, error.code));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<KitchenHours>> live =
        ref.watch(myKitchenHoursProvider(widget.kitchenId));
    return live.when(
      loading: () => const SizedBox.shrink(),
      error: (Object error, StackTrace _) => const SizedBox.shrink(),
      data: (List<KitchenHours> hours) {
        final List<KitchenHours> rows = _draft ?? hours;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppSpacing.h12,
            Text(context.l10n.t('cookHoursHint'),
                style: AppTextStyles.caption11(AppColors.textSecondary)),
            AppSpacing.h8,
            for (int weekday = 0; weekday < 7; weekday++)
              _HoursRow(
                weekday: weekday,
                date: _dayDate(weekday),
                row: rows
                    .where((KitchenHours h) => h.weekday == weekday)
                    .firstOrNull,
                onOpen: () => _pick(weekday, open: true),
                onClose: () => _pick(weekday, open: false),
                onEnable: () => _set(weekday),
                onDisable: () => _close(weekday),
              ),
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Expanded(
                  child: AppButton(
                    key: const ValueKey<String>('cook-hours-copy'),
                    label: context.l10n.t('cookHoursCopy'),
                    tone: AppButtonTone.neutral,
                    onPressed: rows.isEmpty
                        ? null
                        : () => setState(() {
                              final KitchenHours first = rows.first;
                              _draft = <KitchenHours>[
                                for (int day = 0; day < 7; day++)
                                  KitchenHours(
                                      weekday: day,
                                      opensMinutes: first.opensMinutes,
                                      closesMinutes: first.closesMinutes),
                              ];
                            }),
                  ),
                ),
                AppSpacing.w12,
                Expanded(
                  child: AppButton(
                    key: const ValueKey<String>('cook-hours-save'),
                    label: context.l10n.t('cookHoursSave'),
                    loading: _saving,
                    onPressed: _saving ? null : _save,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// One day: its name, its window, and one tap to open or shut it.
class _HoursRow extends StatelessWidget {
  const _HoursRow({
    required this.weekday,
    required this.date,
    required this.row,
    required this.onOpen,
    required this.onClose,
    required this.onEnable,
    required this.onDisable,
  });

  final int weekday;
  final DateTime date;
  final KitchenHours? row;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final VoidCallback onEnable;
  final VoidCallback onDisable;

  @override
  Widget build(BuildContext context) {
    final KitchenHours? hours = row;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 76,
            child: Text(Dates.weekday(date),
                style: AppTextStyles.body13Strong(AppColors.textPrimary)),
          ),
          if (hours == null)
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox(
                  width: 96,
                  child: AppButton(
                    key: ValueKey<String>('cook-hours-enable-$weekday'),
                    label: context.l10n.t('cookHoursOpen'),
                    tone: AppButtonTone.neutral,
                    expand: false,
                    onPressed: onEnable,
                  ),
                ),
              ),
            )
          else ...<Widget>[
            Expanded(
              child: InkWell(
                key: ValueKey<String>('cook-hours-open-$weekday'),
                onTap: onOpen,
                child: Text(
                  '${context.l10n.t('cookHoursFrom')} ${Dates.minutesOfDay(hours.opensMinutes)}',
                  style: AppTextStyles.body13(AppColors.textTitle),
                ),
              ),
            ),
            Expanded(
              child: InkWell(
                key: ValueKey<String>('cook-hours-close-$weekday'),
                onTap: onClose,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${context.l10n.t('cookHoursTo')} ${Dates.minutesOfDay(hours.closesMinutes)}',
                      style: AppTextStyles.body13(AppColors.textTitle),
                    ),
                    // «من 2:00 م لحد 2:00 ص» scans backwards and a cook reading
                    // it at a glance can take it for a shut day. The note sits
                    // under the one row that needs it and nowhere else.
                    if (hours.isOvernight)
                      Text(
                        context.l10n.t('cookHoursOvernight'),
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              key: ValueKey<String>('cook-hours-disable-$weekday'),
              onPressed: onDisable,
              icon: const Icon(Icons.close_rounded, size: 18),
              tooltip: context.l10n.t('cookHoursClosed'),
            ),
          ],
        ],
      ),
    );
  }
}
