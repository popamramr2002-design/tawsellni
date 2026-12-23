import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/entities/captain_stats.dart';
import 'providers/captain_providers.dart';
import '../../../core/format/numbers.dart';

/// The captain's own numbers: earnings, trips, acceptance, peak hours, rating.
///
/// Everything is computed in `CaptainRepository.stats()` — this screen never
/// adds up money itself, so the demo and the database cannot drift apart.
class CaptainStatsScreen extends ConsumerStatefulWidget {
  const CaptainStatsScreen({super.key});

  static const String screenKey = 'captain-stats-screen';

  @override
  ConsumerState<CaptainStatsScreen> createState() => _CaptainStatsScreenState();
}

class _CaptainStatsScreenState extends ConsumerState<CaptainStatsScreen> {
  CaptainPeriod _period = CaptainPeriod.week;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<CaptainStats> stats = ref.watch(captainStatsProvider(_period));

    return Scaffold(
      key: const ValueKey<String>(CaptainStatsScreen.screenKey),
      appBar: AppBar(
        title: const Text('إحصائياتي'),
        actions: <Widget>[
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => ref.invalidate(captainStatsProvider(_period)),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 32),
          children: <Widget>[
            Row(
              children: <Widget>[
                for (final CaptainPeriod period in CaptainPeriod.values) ...<Widget>[
                  Expanded(
                    child: ChoiceChip(
                      key: ValueKey<String>('stats-period-${period.name}'),
                      label: Center(child: Text(period.label)),
                      selected: _period == period,
                      onSelected: (_) => setState(() => _period = period),
                    ),
                  ),
                  if (period != CaptainPeriod.values.last) AppSpacing.w8,
                ],
              ],
            ),
            AppSpacing.h16,
            stats.when(
              loading: () => const SkeletonList(itemCount: 3, height: 96),
              error: (Object error, StackTrace stack) => StateViews.error(
                error: error,
                onRetry: () => ref.invalidate(captainStatsProvider(_period)),
              ),
              data: (CaptainStats data) => _StatsBody(stats: data),
            ),
            AppSpacing.h16,
            Text(
              'الأرقام من رحلاتك المكتملة في الفترة المختارة. متوسط التقييم من آخر 50 تقييمًا.',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsBody extends StatelessWidget {
  const _StatsBody({required this.stats});

  final CaptainStats stats;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    if (stats.isEmpty) {
      return StateViews.empty(
        title: 'لا توجد بيانات في هذه الفترة',
        message: 'أكمل رحلاتك الأولى لتظهر أرباحك ومعدل قبولك وساعات الذروة.',
        icon: Icons.insights_rounded,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            gradient: AppColors.headerGradient,
            borderRadius: AppRadius.lgAll,
            boxShadow: AppShadow.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'صافي الأرباح',
                style: TextStyle(fontFamily: AppTextStyles.fontFamily, color: Colors.white70, fontSize: 12),
              ),
              AppSpacing.h8,
              Text(
                Money.format(stats.net),
                key: const ValueKey<String>('stats-net'),
                style: const TextStyle(
                  fontFamily: AppTextStyles.fontFamily,
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                ),
              ),
              AppSpacing.h8,
              Text(
                'إجمالي ${Money.format(stats.gross)} • عمولة ${Money.format(stats.commission)}',
                style: const TextStyle(fontFamily: AppTextStyles.fontFamily, color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: _MetricTile(
                keyName: 'stats-trips',
                label: 'رحلات مكتملة',
                value: '${stats.trips}',
                icon: Icons.route_rounded,
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: _MetricTile(
                keyName: 'stats-acceptance',
                label: 'معدل القبول',
                value: '${stats.acceptancePercent.fmt(0)}%',
                icon: Icons.thumb_up_alt_rounded,
              ),
            ),
          ],
        ),
        AppSpacing.h8,
        Row(
          children: <Widget>[
            Expanded(
              child: _MetricTile(
                keyName: 'stats-distance',
                label: 'كيلومترات',
                value: stats.distanceKm.fmt(1),
                icon: Icons.speed_rounded,
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: _MetricTile(
                keyName: 'stats-rating',
                label: 'متوسط التقييم',
                value: stats.ratingCount == 0 ? '—' : stats.averageRating.fmt(1),
                icon: Icons.star_rounded,
              ),
            ),
          ],
        ),
        AppSpacing.h16,
        const SectionHeader(
          title: 'ساعات الذروة',
          subtitle: 'عدد الرحلات المكتملة في كل ساعة — الأغمق أكثر ازدحامًا',
        ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                height: 96,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    for (int hour = 0; hour < 24; hour++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: Tooltip(
                            message: '$hour:00 — ${hour < stats.hourlyTrips.length ? stats.hourlyTrips[hour] : 0} رحلة',
                            child: Container(
                              key: ValueKey<String>('stats-hour-$hour'),
                              height: _barHeight(stats, hour),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(
                                  alpha: 0.18 + 0.82 * _intensity(stats, hour),
                                ),
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              AppSpacing.h8,
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text('12 ص', style: theme.textTheme.labelSmall),
                  Text('6 ص', style: theme.textTheme.labelSmall),
                  Text('12 م', style: theme.textTheme.labelSmall),
                  Text('6 م', style: theme.textTheme.labelSmall),
                  Text('11 م', style: theme.textTheme.labelSmall),
                ],
              ),
              if (stats.peakHour != null) ...<Widget>[
                AppSpacing.h8,
                Text(
                  'ذروتك حول الساعة ${stats.peakHour}:00',
                  key: const ValueKey<String>('stats-peak'),
                  style: theme.textTheme.labelSmall?.copyWith(color: AppColors.primaryDark),
                ),
              ],
            ],
          ),
        ),
        AppSpacing.h16,
        const SectionHeader(title: 'آخر التقييمات'),
        if (stats.recentRatings.isEmpty)
          const EmptyView(
            title: 'لا توجد تقييمات بعد',
            message: 'تقييمات الركاب تظهر هنا بعد أول رحلاتك.',
            icon: Icons.star_border_rounded,
          )
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                for (int i = 0; i < stats.recentRatings.length; i++) ...<Widget>[
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppColors.warning.withValues(alpha: 0.14),
                      child: Text(
                        '${stats.recentRatings[i].stars}',
                        style: TextStyle(
                          fontFamily: AppTextStyles.fontFamily,
                          color: AppColors.warning,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    title: Row(
                      children: <Widget>[
                        for (int s = 0; s < 5; s++)
                          Icon(
                            s < stats.recentRatings[i].stars
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            size: 14,
                            color: AppColors.warning,
                          ),
                      ],
                    ),
                    subtitle: Text(
                      stats.recentRatings[i].comment ??
                          (stats.recentRatings[i].at == null
                              ? 'بدون تعليق'
                              : Dates.full(stats.recentRatings[i].at!)),
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                  if (i != stats.recentRatings.length - 1) const Divider(height: 1),
                ],
              ],
            ),
          ),
      ],
    );
  }

  double _intensity(CaptainStats stats, int hour) {
    final int max = stats.maxHourly;
    if (max == 0 || hour >= stats.hourlyTrips.length) return 0;
    return stats.hourlyTrips[hour] / max;
  }

  double _barHeight(CaptainStats stats, int hour) {
    final int count = hour < stats.hourlyTrips.length ? stats.hourlyTrips[hour] : 0;
    if (count == 0) return 4;
    return (12 + 72 * _intensity(stats, hour)).clamp(6, 84).toDouble();
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.keyName,
    required this.label,
    required this.value,
    required this.icon,
  });

  final String keyName;
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: ValueKey<String>(keyName),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 15, color: AppColors.primary),
              AppSpacing.w8,
              Expanded(child: Text(label, style: theme.textTheme.labelSmall)),
            ],
          ),
          AppSpacing.h8,
          Text(value, style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark)),
        ],
      ),
    );
  }
}
