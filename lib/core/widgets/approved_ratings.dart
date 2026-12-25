import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/captain/domain/entities/captain_stats.dart';
import '../../features/captain/presentation/providers/captain_providers.dart';
import '../errors/app_exception.dart';
import '../l10n/app_localizations.dart';
import '../l10n/locale_controller.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../utils/formatters.dart';
import 'app_card.dart';
import 'rating_stars.dart';

/// The approved ratings of one person, as that person reads them.
///
/// One number at the top — the same figure the profile shows — then a card per
/// day. Inside a card each rating is two lines: «مستخدم» and the stars (and the
/// date at the far end), then the words underneath. A horizontal rule separates
/// one rating from the next; the card's own edge is the vertical one. That is
/// the shape the owner asked for, after reading the first two attempts: aligned
/// enough to be a table, not so rigid that the comment is squeezed into a column
/// three words wide.
class ApprovedRatingsList extends StatelessWidget {
  const ApprovedRatingsList({super.key, required this.entries, this.summary});

  final List<RatingEntry> entries;
  final RatingSummary? summary;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    if (entries.isEmpty && summary == null) {
      return _EmptyArchive(l10n: l10n);
    }

    // Grouped by the approval day, newest first. The approval date is the only
    // date this list has — the trip's date is not in the payload at all.
    final Map<DateTime, List<RatingEntry>> byDay = <DateTime, List<RatingEntry>>{};
    for (final RatingEntry entry in entries) {
      final DateTime day = entry.approvedAt == null
          ? DateTime(1970)
          : DateTime(entry.approvedAt!.year, entry.approvedAt!.month, entry.approvedAt!.day);
      byDay.putIfAbsent(day, () => <RatingEntry>[]).add(entry);
    }
    final List<DateTime> days = byDay.keys.toList()
      ..sort((DateTime a, DateTime b) => b.compareTo(a));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (summary != null) ...<Widget>[
          _SummaryHeader(summary: summary!),
          AppSpacing.h12,
        ],
        if (entries.isEmpty)
          _EmptyArchive(l10n: l10n)
        else
          for (int i = 0; i < days.length; i++) ...<Widget>[
            _DayCard(day: days[i], rows: byDay[days[i]]!),
            if (i != days.length - 1) AppSpacing.h12,
          ],
      ],
    );
  }
}

/// The one figure: the person's average over the newest N approved ratings.
///
/// It is `users.rating` — the same column the profile prints — so there is one
/// number for one person, not a second one that happens to look similar.
class _SummaryHeader extends StatelessWidget {
  const _SummaryHeader({required this.summary});

  final RatingSummary summary;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    return AppCard(
      color: AppColors.primarySoft,
      borderColor: AppColors.primary.withValues(alpha: 0.2),
      child: Row(
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.t('ratingsSummaryLabel'),
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.primaryDark),
              ),
              AppSpacing.h4,
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(
                    summary.count == 0 ? '—' : summary.rating.toStringAsFixed(1),
                    key: const ValueKey<String>('ratings-summary-value'),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDark,
                    ),
                  ),
                  AppSpacing.w4,
                  Text(
                    l10n.t('ratingsSummaryOutOf'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ],
              ),
            ],
          ),
          const Spacer(),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              if (summary.count > 0)
                RatingStars(rating: summary.rating, size: 16)
              else
                const SizedBox(height: 16),
              AppSpacing.h4,
              Text(
                // `count` is formatted by the resolver, so it must stay a number.
                l10n.t('ratingsSummaryWindow', <String, Object?>{
                  'count': summary.window,
                }),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One day: the day and how many ratings it carried, then the ratings.
class _DayCard extends StatelessWidget {
  const _DayCard({required this.day, required this.rows});

  final DateTime day;
  final List<RatingEntry> rows;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.s12, AppSpacing.md, AppSpacing.s12),
            child: Row(
              children: <Widget>[
                Icon(Icons.event_note_rounded, size: 16, color: AppColors.primaryDark),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    Dates.day(day),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  l10n.plural('ratingsDayCount', rows.length),
                  key: ValueKey<String>('ratings-day-count-${day.toIso8601String()}'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.border),
          for (int i = 0; i < rows.length; i++) ...<Widget>[
            _RatingBlock(entry: rows[i], index: i),
            if (i != rows.length - 1)
              Divider(
                height: 1,
                color: AppColors.border,
                indent: AppSpacing.md,
                endIndent: AppSpacing.md,
              ),
          ],
        ],
      ),
    );
  }
}

/// One rating: the person, the stars and the date on the first line; the words
/// underneath, full width, so a sentence is a sentence and not a column.
class _RatingBlock extends StatelessWidget {
  const _RatingBlock({required this.entry, required this.index});

  final RatingEntry entry;
  final int index;

  /// A rating of three or less is red: a weak day should look weak before the
  /// words are read, not after.
  bool get _weak => entry.stars <= 3;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    return Padding(
      key: ValueKey<String>('ratings-archive-row-$index'),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.s12, AppSpacing.md, AppSpacing.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadius.pillAll,
                ),
                child: Text(
                  l10n.t('ratingsRowUser'),
                  maxLines: 1,
                  style: AppTextStyles.caption11(AppColors.primaryDark)
                      .copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              AppSpacing.w8,
              RatingStars(
                rating: entry.stars.toDouble(),
                size: 16,
                color: _weak ? AppColors.danger : AppColors.warning,
              ),
              const Spacer(),
              if (entry.approvedAt != null)
                Text(
                  Dates.dayShort(entry.approvedAt!),
                  style: AppTextStyles.caption11(AppColors.textTertiary),
                ),
            ],
          ),
          AppSpacing.h6,
          Text(
            entry.comment ?? l10n.t('ratingsNoComment'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: entry.comment == null ? AppColors.textTertiary : AppColors.textPrimary,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Not a grey line. The archive is empty until someone approves something, and
/// that is a state worth explaining properly.
class _EmptyArchive extends StatelessWidget {
  const _EmptyArchive({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg, vertical: AppSpacing.s32),
      child: Column(
        children: <Widget>[
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.workspace_premium_rounded, size: 30, color: AppColors.primaryDark),
          ),
          AppSpacing.h12,
          Text(
            l10n.t('ratingsEmptyTitle'),
            key: const ValueKey<String>('ratings-archive-empty'),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          AppSpacing.h4,
          Text(
            l10n.t('ratingsEmptyBody'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// The sheet both profiles open: the captain's «أرشيف التقييمات» and the
/// customer's «التقييمات». One list, one place to change.
Future<void> showApprovedRatingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (BuildContext sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      builder: (BuildContext _, ScrollController controller) => Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? child) {
          final AsyncValue<List<RatingEntry>> rows = ref.watch(ratingsArchiveProvider);
          final AsyncValue<RatingSummary> summary = ref.watch(ratingSummaryProvider);
          final AppLocalizations l10n = context.l10n;
          return ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.md, AppSpacing.s32),
            children: <Widget>[
              Text(
                l10n.t('ratingsArchiveTitle'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              AppSpacing.h4,
              Text(
                l10n.t('ratingsArchiveNote'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
              AppSpacing.h12,
              rows.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (Object error, StackTrace stack) => Text(
                  AppErrors.message(error),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                data: (List<RatingEntry> entries) => ApprovedRatingsList(
                  entries: entries,
                  summary: summary.valueOrNull,
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
