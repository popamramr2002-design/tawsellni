import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/commission.dart';
import '../domain/entities/captain_models.dart';
import 'providers/captain_providers.dart';

/// Levels screen matching the reference: current tier, discount, monthly
/// progress, "if the month ended today" projection, and the city tier ladder.
class LevelsScreen extends ConsumerStatefulWidget {
  const LevelsScreen({super.key});

  @override
  ConsumerState<LevelsScreen> createState() => _LevelsScreenState();
}

class _LevelsScreenState extends ConsumerState<LevelsScreen> {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<CaptainLevel>> levelsAsync = ref.watch(captainLevelsProvider);
    final AsyncValue<CaptainProfile> profileAsync = ref.watch(captainProfileProvider);
    final CommissionCalculator calculator = ref.watch(commissionCalculatorProvider);
    final CaptainProfile? profile = profileAsync.valueOrNull;
    final CaptainLevel? current = profile?.level;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('المستويات'),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
      ),
      body: levelsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(captainLevelsProvider),
        ),
        data: (List<CaptainLevel> list) {
          final List<CaptainLevel> sorted = List<CaptainLevel>.of(list)
            ..sort((CaptainLevel a, CaptainLevel b) => a.minTrips.compareTo(b.minTrips));
          final int index = sorted.indexWhere((CaptainLevel l) => l.id == current?.id);
          final CaptainLevel? next = index >= 0 && index < sorted.length - 1 ? sorted[index + 1] : null;
          final double discountPoints = current?.commissionDiscount ?? 0;
          final String month = DateFormat('MMMM yyyy', 'ar_EG').format(DateTime.now());
          final int daysLeft = calculator.daysUntilRenewal(DateTime.now());
          final int trips = profile?.tripsCount ?? 0;
          final int needed = next == null ? 0 : (next.minTrips - trips).clamp(0, next.minTrips);
          final double progress = next == null
              ? 1
              : (trips / next.minTrips).clamp(0, 1).toDouble();

          return ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 32),
            children: <Widget>[
              AppCard(
                color: AppColors.primarySoft,
                borderColor: AppColors.primarySoft,
                child: Column(
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            borderRadius: AppRadius.mdAll,
                          ),
                          child: Icon(Icons.workspace_premium_rounded, color: AppColors.warning, size: 28),
                        ),
                        AppSpacing.w12,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text('مستواك الحالي', style: theme.textTheme.labelSmall),
                              Text(
                                current?.name ?? 'مبتدئ',
                                style: theme.textTheme.titleLarge?.copyWith(color: AppColors.primaryDark),
                              ),
                              Text(
                                discountPoints == 0
                                    ? 'بدون خصم على عمولة الشركة'
                                    : 'خصم ${discountPoints.toStringAsFixed(0)}% على عمولة الشركة',
                                style: theme.textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.h12,
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        borderRadius: AppRadius.smAll,
                      ),
                      child: Text(
                        'مستواك طول شهر $month بفضل شغلك في الشهر اللي فات: '
                        '${current?.minTrips ?? 0}+ رحلة مكتملة وشكاوى أقل من ${current?.maxComplaints ?? 0}.',
                        style: theme.textTheme.labelSmall?.copyWith(height: 1.6),
                      ),
                    ),
                  ],
                ),
              ),
              AppSpacing.h12,
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          DateFormat('EEEE d MMMM yyyy', 'ar_EG').format(DateTime.now()),
                          style: theme.textTheme.titleSmall,
                        ),
                        const Spacer(),
                        StatusBadge(
                          label: 'باقي $daysLeft يوم',
                          color: AppColors.warning,
                          icon: Icons.timer_outlined,
                        ),
                      ],
                    ),
                    if (next != null) ...<Widget>[
                      AppSpacing.h12,
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'عشان توصل لـ ${next.name} (خصم ${next.commissionDiscount.toStringAsFixed(0)}%)',
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                          Text(
                            '$trips من ${next.minTrips}',
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                      AppSpacing.h8,
                      ClipRRect(
                        borderRadius: AppRadius.pillAll,
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 8,
                          backgroundColor: AppColors.surfaceMuted,
                        ),
                      ),
                      AppSpacing.h8,
                      Text(
                        needed == 0
                            ? 'أكملت شرط الرحلات — باقي الالتزام بعدد الشكاوى.'
                            : 'ناقصك $needed رحلة للوصول للمستوى التالي.',
                        style: theme.textTheme.labelSmall,
                      ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'أنت في أعلى مستوى — حافظ على شغلك للاستمرار.',
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    const Divider(height: 20),
                    Row(
                      children: <Widget>[
                        Icon(Icons.report_outlined, size: 15, color: AppColors.textSecondary),
                        AppSpacing.w8,
                        Expanded(
                          child: Text(
                            'الشكاوى المسموحة: ${current?.maxComplaints ?? 0} شكوى في الشهر',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              AppSpacing.h12,
              AppCard(
                color: AppColors.warning.withValues(alpha: 0.1),
                borderColor: AppColors.warning.withValues(alpha: 0.3),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.info_outline_rounded, color: AppColors.warning, size: 18),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(
                        'لو الشهر خلص النهارده: هتكون ${current?.name ?? 'مبتدئ'} '
                        '(${discountPoints.toStringAsFixed(0)}% خصم) وهتتجدد أول الشهر الجاي.',
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                  ],
                ),
              ),
              AppSpacing.h16,
              const SectionHeader(title: 'مستويات المدينة', subtitle: 'الترقية بتتم أول كل شهر'),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: <Widget>[
                    for (int i = 0; i < sorted.length; i++) ...<Widget>[
                      if (i > 0) const Divider(height: 1),
                      _TierRow(
                        level: sorted[i],
                        isCurrent: sorted[i].id == current?.id,
                      ),
                    ],
                  ],
                ),
              ),
              AppSpacing.h16,
              const SectionHeader(title: 'احسب أرباحك', subtitle: 'اسحب لتغيير سعر الرحلة'),
              _ProfitCalculator(calculator: calculator, level: current),
              AppSpacing.h16,
              Text(
                'المستوى بيتحدث أول كل شهر حسب رحلاتك المكتملة وشكاويك في مدينتك في الشهر اللي فات. '
                'عمولة المنصة الأساسية ${calculator.baseRate.toStringAsFixed(0)}%.',
                style: theme.textTheme.labelSmall,
                textAlign: TextAlign.center,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TierRow extends StatelessWidget {
  const _TierRow({required this.level, required this.isCurrent});

  final CaptainLevel level;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      color: isCurrent ? AppColors.primarySoft.withValues(alpha: 0.6) : null,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 10),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 16,
            backgroundColor: isCurrent ? AppColors.warning.withValues(alpha: 0.2) : AppColors.surfaceMuted,
            child: Text(
              level.name.characters.first,
              style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(level.name, style: theme.textTheme.titleSmall?.copyWith(fontSize: 13)),
                    if (isCurrent) ...<Widget>[
                      AppSpacing.w8,
                      StatusBadge(label: 'مستواك', color: AppColors.warning, filled: true),
                    ],
                  ],
                ),
                Text(
                  '${level.minTrips}+ رحلة • حتى ${level.maxComplaints} شكوى',
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          Text(
            level.commissionDiscount == 0
                ? 'خصم 0%'
                : 'خصم ${level.commissionDiscount.toStringAsFixed(0)}%',
            style: theme.textTheme.labelMedium?.copyWith(
              color: level.commissionDiscount == 0 ? AppColors.textSecondary : AppColors.accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfitCalculator extends StatefulWidget {
  const _ProfitCalculator({required this.calculator, required this.level});

  final CommissionCalculator calculator;
  final CaptainLevel? level;

  @override
  State<_ProfitCalculator> createState() => _ProfitCalculatorState();
}

class _ProfitCalculatorState extends State<_ProfitCalculator> {
  double _price = 120;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final CommissionBreakdown breakdown =
        widget.calculator.breakdown(price: _price, level: widget.level);
    return AppCard(
      child: Column(
        children: <Widget>[
          Text(
            Money.format(_price),
            style: theme.textTheme.headlineSmall?.copyWith(color: AppColors.primaryDark),
          ),
          Slider(
            value: _price,
            min: 30,
            max: 600,
            divisions: 19,
            label: Money.format(_price, withCurrency: false),
            onChanged: (double value) => setState(() => _price = value.roundToDouble()),
          ),
          InfoRow(
            label: 'عمولة المنصة (${breakdown.ratePercent.toStringAsFixed(0)}%)',
            value: '- ${Money.format(breakdown.commission)}',
            valueColor: AppColors.danger,
          ),
          InfoRow(
            label: 'خصم مستواك',
            value: '${breakdown.discountPoints.toStringAsFixed(0)} نقطة',
          ),
          InfoRow(
            label: 'صافي أرباحك',
            value: Money.format(breakdown.netEarning),
            valueColor: AppColors.accent,
          ),
        ],
      ),
    );
  }
}
