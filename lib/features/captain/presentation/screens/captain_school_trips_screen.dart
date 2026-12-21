import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/errors/app_exception.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import '../../../school/domain/entities/school_models.dart';
import '../../../school/presentation/providers/school_providers.dart';

/// `/captain/school-trips` — open school seats and the lines this captain runs.
///
/// A guardian's new seat request appears at the top with an accept button, so
/// the captain never has to wait for the school to assign the line. Accepting
/// stamps the captain on the subscription in one database call.
class CaptainSchoolTripsScreen extends ConsumerWidget {
  const CaptainSchoolTripsScreen({super.key});

  static const String screenKey = 'captain-school-trips-screen';

  Future<void> _accept(
    BuildContext context,
    WidgetRef ref,
    SchoolSubscription line,
  ) async {
    try {
      await ref.read(schoolRepositoryForProvider(true)).acceptLine(line);
      ref.invalidate(availableSchoolLinesProvider);
      ref.invalidate(captainSchoolRunsProvider);
      if (context.mounted) {
        showAppSnack(context, 'تم استلام خط ${line.childName} — ${line.schoolName}');
      }
    } catch (error) {
      if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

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
          onPressed: () {
            ref.invalidate(availableSchoolLinesProvider);
            ref.invalidate(captainSchoolRunsProvider);
          },
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
            child: SectionHeader(
              title: 'طلبات مدارس متاحة',
              subtitle: 'اطلب استلام الخط مباشرة دون الرجوع إلى المدرسة',
            ),
          ),
          Expanded(
            flex: 2,
            child: ref.watch(availableSchoolLinesProvider).when(
                  loading: () => const SkeletonList(itemCount: 1, height: 110),
                  error: (Object error, StackTrace stack) => StateViews.error(
                    error: error,
                    onRetry: () => ref.invalidate(availableSchoolLinesProvider),
                  ),
                  data: (List<SchoolSubscription> lines) {
                    if (lines.isEmpty) {
                      return const EmptyView(
                        title: 'لا توجد طلبات جديدة',
                        message: 'طلبات أولياء الأمور الجديدة تظهر هنا فور إرسالها.',
                        icon: Icons.school_outlined,
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: lines.length,
                      itemBuilder: (BuildContext context, int index) {
                        final SchoolSubscription line = lines[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: AppCard(
                            key: ValueKey<String>('captain-school-offer-${line.id}'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '${line.childName} — ${line.childGrade}',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                AppSpacing.h4,
                                Text(
                                  '${line.schoolName} • ${line.schoolArea}',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                Text(
                                  '${line.vehicle.label} • ${line.scheduleLabel} • ${line.morningTime}',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                AppSpacing.h8,
                                Row(
                                  children: <Widget>[
                                    Text(
                                      l10n.money(line.monthlyPrice),
                                      style: Theme.of(context).textTheme.titleSmall,
                                    ),
                                    const Spacer(),
                                    FilledButton(
                                      key: ValueKey<String>('captain-school-accept-${line.id}'),
                                      onPressed: () => _accept(context, ref, line),
                                      child: const Text('استلام الخط'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
          ),
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
            child: SectionHeader(title: 'خطوطي الحالية'),
          ),
          Expanded(
            flex: 3,
            child: ref.watch(captainSchoolRunsProvider).when(
                  loading: () => const SkeletonList(itemCount: 2, height: 130),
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
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: runs.length,
                      itemBuilder: (BuildContext context, int index) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: _runCard(context, l10n, runs[index]),
                      ),
                    );
                  },
                ),
          ),
        ],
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
              StatusBadge(label: run.status.label, color: AppColors.primary),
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
