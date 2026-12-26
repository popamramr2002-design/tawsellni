import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/format/numbers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../captain/presentation/providers/captain_providers.dart';
import '../domain/entities/school_models.dart';
import 'providers/school_providers.dart';

/// «خطوط المدارس» for captains: the lines already assigned today and the free
/// lines waiting for a verified captain. A line pays monthly, not per trip.
class CaptainSchoolScreen extends ConsumerStatefulWidget {
  const CaptainSchoolScreen({super.key});

  @override
  ConsumerState<CaptainSchoolScreen> createState() => _CaptainSchoolScreenState();
}

class _CaptainSchoolScreenState extends ConsumerState<CaptainSchoolScreen> {
  String? _accepting;

  Future<void> _accept(SchoolSubscription line) async {
    setState(() => _accepting = line.id);
    try {
      await ref.read(schoolRepositoryForProvider(true)).acceptLine(line);
      ref.invalidate(availableSchoolLinesProvider);
      ref.invalidate(captainSchoolRunsProvider);
      if (mounted) {
        showAppSnack(context, 'تم استلام الخط. اتصل بولي الأمر قبل بداية الشهر.');
      }
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _accepting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<SchoolSubscription>> runs = ref.watch(captainSchoolRunsProvider);
    final AsyncValue<List<SchoolSubscription>> available = ref.watch(availableSchoolLinesProvider);
    final List<SchoolSubscription> myRuns = runs.valueOrNull ?? const <SchoolSubscription>[];
    // The rate the money actually charges him, from `my_commission_rate()`
    // through the calculator, not the settings row: an admin's 0% window must
    // reach this card too.
    final double commissionPercent = ref
        .watch(commissionCalculatorProvider)
        .rateFor(ref.watch(captainProfileProvider).valueOrNull?.level);
    final double monthlyIncome = myRuns.fold<double>(
        0, (double sum, SchoolSubscription s) => sum + s.captainNet(commissionPercent));

    return Scaffold(
      appBar: AppBar(
        title: const Text('خطوط المدارس'),
        actions: <Widget>[
          IconButton(
            tooltip: 'تحديث',
            onPressed: () {
              ref.invalidate(captainSchoolRunsProvider);
              ref.invalidate(availableSchoolLinesProvider);
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(captainSchoolRunsProvider);
          ref.invalidate(availableSchoolLinesProvider);
          await ref.read(availableSchoolLinesProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                gradient: AppColors.headerGradient,
                borderRadius: AppRadius.lgAll,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'دخل شهري ثابت من خطوط المدارس',
                    style: TextStyle(fontFamily: AppTextStyles.fontFamily, color: Colors.white70, fontSize: 12),
                  ),
                  AppSpacing.h8,
                  Text(
                    Money.label(monthlyIncome),
                    style: const TextStyle(
                      fontFamily: AppTextStyles.fontFamily,
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  AppSpacing.h4,
                  Text(
                    'بعد خصم عمولة المنصة ${Numbers.number(commissionPercent.round())}% • ${myRuns.length} خط',
                    style: const TextStyle(fontFamily: AppTextStyles.fontFamily, color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ),
            AppSpacing.h16,
            const SectionHeader(
              title: 'خطوطي',
              subtitle: 'الطلاب الذين تنقلهم كل يوم دراسي',
            ),
            runs.when(
              loading: () => const SkeletonList(itemCount: 1, height: 120),
              error: (Object error, StackTrace stack) => ErrorView(
                message: AppErrors.message(error),
                onRetry: () => ref.invalidate(captainSchoolRunsProvider),
              ),
              data: (List<SchoolSubscription> list) => list.isEmpty
                  ? AppCard(
                      child: Text(
                        'لا يوجد خط مستلم بعد. استلم خطًا من القائمة بالأسفل ويظهر الطلاب هنا.',
                        style: theme.textTheme.labelMedium,
                      ),
                    )
                  : Column(
                      children: <Widget>[
                        for (final SchoolSubscription line in list) ...<Widget>[
                          _LineCard(
                            line: line,
                            assigned: true,
                            commissionPercent: commissionPercent,
                          ),
                          AppSpacing.h8,
                        ],
                      ],
                    ),
            ),
            AppSpacing.h16,
            SectionHeader(
              title: 'خطوط متاحة',
              subtitle: available.valueOrNull == null
                  ? null
                  : '${available.valueOrNull!.length} خط بانتظار كابتن',
            ),
            available.when(
              loading: () => const SkeletonList(itemCount: 2, height: 120),
              error: (Object error, StackTrace stack) => ErrorView(
                message: AppErrors.message(error),
                onRetry: () => ref.invalidate(availableSchoolLinesProvider),
              ),
              data: (List<SchoolSubscription> list) => list.isEmpty
                  ? AppCard(
                      child: Text(
                        'كل الخطوط مستلمة حاليًا. فعّل الإشعارات لنبلغك بأول خط جديد في منطقتك.',
                        style: theme.textTheme.labelMedium,
                      ),
                    )
                  : Column(
                      children: <Widget>[
                        for (final SchoolSubscription line in list) ...<Widget>[
                          _LineCard(
                            line: line,
                            assigned: false,
                            commissionPercent: commissionPercent,
                            busy: _accepting == line.id,
                            onAccept: () => _accept(line),
                          ),
                          AppSpacing.h8,
                        ],
                      ],
                    ),
            ),
            AppSpacing.h16,
            AppCard(
              color: AppColors.warning.withValues(alpha: 0.08),
              borderColor: AppColors.warning.withValues(alpha: 0.3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.info_outline_rounded, color: AppColors.warning),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      'استلام الخط يعني الالتزام بمواعيد الأيام المحددة. تأكد من سعة الفان أو الملاكي، '
                      'ومن مراجعة وثائقك سارية قبل بداية الشهر.',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.line,
    required this.assigned,
    required this.commissionPercent,
    this.busy = false,
    this.onAccept,
  });

  final SchoolSubscription line;
  final bool assigned;

  /// The platform commission, from the admin's `commission_rides` row.
  final double commissionPercent;
  final bool busy;
  final VoidCallback? onAccept;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.primarySoft,
                child: Icon(line.vehicle.icon, color: AppColors.primaryDark, size: 20),
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(line.childName, style: theme.textTheme.titleSmall),
                    Text(
                      '${line.childGrade} • ${line.schoolName}',
                      style: theme.textTheme.labelSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Text(
                Money.label(assigned ? line.captainNet(commissionPercent) : line.monthlyPrice),
                style: theme.textTheme.titleSmall?.copyWith(color: AppColors.accent),
              ),
            ],
          ),
          const Divider(height: 18),
          _row(theme, Icons.location_on_rounded, line.pickupAddress),
          _row(
            theme,
            Icons.schedule_rounded,
            '${line.morningTime}${line.roundTrip ? ' • العودة ${line.returnTime}' : ' • ذهاب فقط'} • ${line.scheduleLabel}',
          ),
          _row(
            theme,
            Icons.straighten_rounded,
            '${line.distanceKm} كم • ${line.vehicle.label} (${line.vehicle.seats} مقاعد)',
          ),
          if (assigned) ...<Widget>[
            _row(theme, Icons.phone_android_rounded, line.guardianPhone),
            if ((line.notes ?? '').isNotEmpty)
              _row(theme, Icons.notes_rounded, line.notes!),
          ] else ...<Widget>[
            AppSpacing.h8,
            AppButton(
              label: 'استلام الخط',
              icon: Icons.check_circle_outline_rounded,
              loading: busy,
              onPressed: onAccept,
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(ThemeData theme, IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 15, color: AppColors.textSecondary),
            AppSpacing.w8,
            Expanded(child: Text(text, style: theme.textTheme.labelSmall, maxLines: 2)),
          ],
        ),
      );
}
