import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import '../../../school/domain/entities/school_models.dart';
import '../../../school/presentation/providers/school_providers.dart';

/// `/captain/school-trips` — the school lines assigned to this captain.
///
/// One card per line, with the children, the pickup and a start button that
/// opens the trip screen (the PIN, the attendance and the checkpoints live
/// there, not here).
class CaptainSchoolTripsScreen extends ConsumerWidget {
  const CaptainSchoolTripsScreen({super.key});

  static const String screenKey = 'captain-school-trips-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'school_trips',
      isCaptain: true,
      title: l10n.t('captain_school_trips_title'),
      screenKey: const ValueKey<String>(CaptainSchoolTripsScreen.screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('captain-school-refresh'),
          tooltip: l10n.t('retry'),
          onPressed: () => ref.invalidate(captainSchoolRunsProvider),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: ref.watch(captainSchoolRunsProvider).when(
            loading: () => const SkeletonList(itemCount: 2, height: 150),
            error: (Object error, StackTrace stack) => StateViews.error(
              error: error,
              onRetry: () => ref.invalidate(captainSchoolRunsProvider),
            ),
            data: (List<SchoolSubscription> runs) {
              if (runs.isEmpty) {
                return StateViews.empty(
                  title: l10n.t('captain_school_empty'),
                  message: l10n.t('captain_school_empty_hint'),
                  icon: Icons.directions_bus_outlined,
                );
              }
              return ListView.builder(
                padding: AppSpacing.page,
                itemCount: runs.length,
                itemBuilder: (BuildContext context, int index) => Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _runCard(context, l10n, runs[index]),
                ),
              );
            },
          ),
    );
  }

  Widget _runCard(BuildContext context, AppLocalizations l10n, SchoolSubscription run) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: ValueKey<String>('captain-school-run-${run.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.school_rounded, size: 18, color: AppColors.primaryDark),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  run.schoolName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              StatusBadge(label: run.status.name, color: AppColors.primary),
            ],
          ),
          AppSpacing.h8,
          Text('${run.childName} • ${run.childGrade}', style: theme.textTheme.labelSmall),
          Text(run.pickupAddress, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Text(run.morningTime, style: theme.textTheme.labelMedium),
              AppSpacing.w8,
              Text(l10n.money(run.monthlyPrice), style: theme.textTheme.labelMedium),
              const Spacer(),
              FilledButton(
                key: ValueKey<String>('captain-school-start-${run.id}'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => context.push(AppRoutes.captainSchoolTrip(run.id)),
                child: Text(l10n.t('captain_school_start')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
