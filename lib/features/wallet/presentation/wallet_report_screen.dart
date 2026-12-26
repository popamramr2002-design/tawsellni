import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/entities/wallet_models.dart';
import '../../../core/format/numbers.dart';

/// Daily and monthly wallet reports: trips, kilometres, average price per km and
/// every deposit/withdrawal in the selected period.
class WalletReportScreen extends ConsumerStatefulWidget {
  const WalletReportScreen({super.key, this.captain = false});

  final bool captain;

  @override
  ConsumerState<WalletReportScreen> createState() => _WalletReportScreenState();
}

class _WalletReportScreenState extends ConsumerState<WalletReportScreen> {
  bool _monthly = true;
  DateTime _anchor = DateTime.now();
  Future<WalletReport>? _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final DateTime from;
    final DateTime to;
    if (_monthly) {
      from = DateTime(_anchor.year, _anchor.month);
      to = DateTime(_anchor.year, _anchor.month + 1).subtract(const Duration(days: 1));
    } else {
      from = DateTime(_anchor.year, _anchor.month, _anchor.day);
      to = from;
    }
    _future = ref
        .read(walletRepositoryFamilyProvider(widget.captain))
        .report(from: from, to: to);
  }

  void _setMonthly(bool value) {
    setState(() {
      _monthly = value;
      _anchor = DateTime.now();
      _load();
    });
  }

  Future<void> _pickDay() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _anchor,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
      locale: const Locale('ar', 'EG'),
    );
    if (picked == null) return;
    setState(() {
      _anchor = picked;
      _load();
    });
  }

  void _shiftMonth(int delta) {
    setState(() {
      _anchor = DateTime(_anchor.year, _anchor.month + delta, 1);
      _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(_monthly ? 'التقرير الشهري' : 'التقرير اليومي')),
      body: FutureBuilder<WalletReport>(
        future: _future,
        builder: (BuildContext context, AsyncSnapshot<WalletReport> snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return StateViews.error(
              error: snapshot.error!,
              onRetry: () => setState(_load),
            );
          }
          final WalletReport report = snapshot.data ?? WalletReport.empty(_anchor, _anchor);
          final List<WalletReportDay> days = report.days;
          return ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.s32),
            children: <Widget>[
              SegmentedButton<bool>(
                segments: const <ButtonSegment<bool>>[
                  ButtonSegment<bool>(value: true, label: Text('شهري'), icon: Icon(Icons.calendar_month_rounded)),
                  ButtonSegment<bool>(value: false, label: Text('يومي'), icon: Icon(Icons.today_rounded)),
                ],
                selected: <bool>{_monthly},
                onSelectionChanged: (Set<bool> value) => _setMonthly(value.first),
              ),
              AppSpacing.h12,
              Row(
                children: <Widget>[
                  if (_monthly)
                    IconButton(
                      onPressed: () => _shiftMonth(-1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDay,
                      icon: const Icon(Icons.event_rounded),
                      label: Text(
                        _monthly
                            ? '${_anchor.month.toString().padLeft(2, '0')} / ${_anchor.year}'
                            : Dates.day(_anchor),
                      ),
                    ),
                  ),
                  if (_monthly)
                    IconButton(
                      onPressed: DateTime(_anchor.year, _anchor.month + 1).isAfter(DateTime.now())
                          ? null
                          : () => _shiftMonth(1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                ],
              ),
              AppSpacing.h16,
              AppCard(
                color: AppColors.primarySoft,
                borderColor: AppColors.primary.withValues(alpha: 0.2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('ملخص الفترة', style: theme.textTheme.titleSmall),
                    AppSpacing.h12,
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: <Widget>[
                        _Kpi(label: 'عدد الرحلات', value: '${report.trips}', icon: Icons.local_taxi_rounded),
                        _Kpi(
                          label: 'إجمالي الكيلومترات',
                          value: '${report.distanceKm.fmt(1)} كم',
                          icon: Icons.route_rounded,
                        ),
                        _Kpi(
                          label: 'متوسط سعر الكيلومتر',
                          value: Money.format(report.avgPerKm),
                          icon: Icons.speed_rounded,
                        ),
                        _Kpi(
                          label: 'إجمالي الأرباح',
                          value: Money.format(report.gross),
                          icon: Icons.trending_up_rounded,
                        ),
                        _Kpi(
                          label: 'عمولة المنصة',
                          value: Money.format(report.commission),
                          icon: Icons.percent_rounded,
                        ),
                        _Kpi(
                          label: 'إيداعات',
                          value: Money.format(report.topUps),
                          icon: Icons.south_west_rounded,
                        ),
                        _Kpi(
                          label: 'مسحوبات',
                          value: Money.format(report.withdrawals),
                          icon: Icons.north_east_rounded,
                        ),
                        _Kpi(
                          label: 'الصافي',
                          value: Money.format(report.net),
                          icon: Icons.account_balance_wallet_rounded,
                          highlight: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (days.isNotEmpty) ...<Widget>[
                AppSpacing.h16,
                const SectionHeader(title: 'الأرباح اليومية', subtitle: 'إجمالي قيمة الرحلات'),
                AppCard(child: _Bars(days: days.take(31).toList().reversed.toList())),
              ],
              AppSpacing.h16,
              const SectionHeader(title: 'تفصيل الأيام'),
              if (days.isEmpty)
                const EmptyView(
                  title: 'لا توجد حركات في هذه الفترة',
                  message: 'اختر شهرًا أو يومًا آخر، أو أكمل رحلة/إيداعًا لتظهر البيانات.',
                  icon: Icons.bar_chart_rounded,
                )
              else
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < days.length; i++) ...<Widget>[
                        ExpansionTile(
                          leading: CircleAvatar(
                            backgroundColor: AppColors.primarySoft,
                            child: Text(
                              '${days[i].day.day}',
                              style: TextStyle(
                                fontFamily: AppTextStyles.fontFamily,
                                fontSize: 12,
                                color: AppColors.primaryDark,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          title: Text(Dates.day(days[i].day), style: theme.textTheme.bodyMedium),
                          subtitle: Text(
                            '${days[i].trips} رحلة • ${days[i].distanceKm.fmt(1)} كم • متوسط ${Money.format(days[i].avgPerKm)}/كم',
                            style: theme.textTheme.labelSmall,
                          ),
                          trailing: Text(
                            Money.format(days[i].net),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: days[i].net >= 0 ? AppColors.accent : AppColors.danger,
                            ),
                          ),
                          children: <Widget>[
                            _Row(label: 'أرباح الرحلات', value: Money.format(days[i].gross)),
                            _Row(label: 'العمولة', value: '- ${Money.format(days[i].commission)}'),
                            _Row(label: 'إيداعات', value: Money.format(days[i].topUps)),
                            _Row(label: 'مسحوبات', value: Money.format(days[i].withdrawals)),
                            AppSpacing.h10,
                          ],
                        ),
                        if (i != days.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
                ),
              AppSpacing.h16,
              Text(
                'التقرير يُحسب من الرحلات المكتملة والحركات المالية. متوسط سعر الكيلومتر = إجمالي الأرباح ÷ إجمالي الكيلومترات.',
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

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.label,
    required this.value,
    required this.icon,
    this.highlight = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SizedBox(
      width: 140,
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: highlight ? AppColors.accent : AppColors.primaryDark),
          AppSpacing.w8,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  value,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: highlight ? AppColors.accent : null,
                  ),
                ),
                Text(label, style: theme.textTheme.labelSmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars({required this.days});

  final List<WalletReportDay> days;

  @override
  Widget build(BuildContext context) {
    final double max = days.fold<double>(
      0,
      (double value, WalletReportDay day) => day.gross > value ? day.gross : value,
    );
    return SizedBox(
      height: 140,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: days
            .map(
              (WalletReportDay day) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        day.gross == 0 ? '' : day.gross.fmt(0),
                        style: const TextStyle(fontFamily: AppTextStyles.fontFamily, fontSize: 12),
                      ),
                      AppSpacing.h2,
                      Container(
                        height: max <= 0 ? 2 : (day.gross / max) * 100 + 2,
                        decoration: BoxDecoration(
                          gradient: AppColors.primaryGradient,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      AppSpacing.h4,
                      Text(
                        '${day.day.day}',
                        style: const TextStyle(fontFamily: AppTextStyles.fontFamily, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s20, vertical: AppSpacing.s4),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: Theme.of(context).textTheme.labelSmall)),
          Text(value, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
