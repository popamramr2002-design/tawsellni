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
import 'rating_stars.dart';

/// The approved ratings of one person, as the person themself reads them.
///
/// One list for both sides of the app — a captain and a customer read the same
/// thing here, because since 20270310 both read it the same way: the stars, the
/// words a reviewer approved, and **the date the reviewer approved them**. No
/// author, no trip, no order, no trip date.
///
/// The approval date is the only date the owner allowed, and it is the safe one:
/// when a review happened says nothing about which ride produced the rating, so
/// it cannot be walked back to a trip and from a trip to a person.
class ApprovedRatingsList extends StatelessWidget {
  const ApprovedRatingsList({super.key, required this.entries});

  final List<RatingEntry> entries;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    if (entries.isEmpty) {
      return Text(
        l10n.t('ratingsArchiveEmpty'),
        key: const ValueKey<String>('ratings-archive-empty'),
        style: theme.textTheme.bodySmall,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          l10n.t('ratingsArchiveNote'),
          key: const ValueKey<String>('ratings-archive-note'),
          style: theme.textTheme.labelSmall?.copyWith(color: AppColors.textSecondary),
        ),
        AppSpacing.h8,
        for (int i = 0; i < entries.length; i++) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s8),
            child: Row(
              key: ValueKey<String>('ratings-archive-row-$i'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                RatingStars(rating: entries[i].stars.toDouble(), size: 14),
                AppSpacing.w8,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        entries[i].comment ?? l10n.t('ratingsNoComment'),
                        style: theme.textTheme.bodySmall,
                      ),
                      if (entries[i].approvedAt != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            l10n.t('ratingsApprovedOn', <String, Object?>{
                              'date': Dates.dayShort(entries[i].approvedAt!),
                            }),
                            style: AppTextStyles.caption11(AppColors.textTertiary),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// The sheet both profiles open. Same list, same rules, one place to change.
Future<void> showApprovedRatingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (BuildContext _, ScrollController controller) => Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? child) {
          final AsyncValue<List<RatingEntry>> rows =
              ref.watch(ratingsArchiveProvider);
          return ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.md, AppSpacing.s32),
            children: <Widget>[
              Text(
                context.l10n.t('ratingsArchiveTitle'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              AppSpacing.h12,
              rows.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (Object error, StackTrace stack) => Text(
                  AppErrors.message(error),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                data: (List<RatingEntry> entries) =>
                    ApprovedRatingsList(entries: entries),
              ),
            ],
          );
        },
      ),
    ),
  );
}
