import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/entities/student_models.dart';
import 'providers/school_providers.dart';
import 'widgets/school_widgets.dart';

/// `/parent/dashboard` — the whole picture for a guardian: every child today,
/// what is due, and the latest absence notices.
///
/// Gated by `school_parent_enabled`.
class ParentDashboardScreen extends ConsumerWidget {
  const ParentDashboardScreen({super.key});

  static const String screenKey = 'parent-dashboard-screen';

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(studentTripsProvider);
    ref.invalidate(schoolInvoicesProvider);
    ref.invalidate(schoolAbsencesProvider);
    await ref.read(studentTripsProvider.future);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<StudentTrip>> trips = ref.watch(studentTripsProvider);
    final AsyncValue<List<SchoolInvoice>> invoices = ref.watch(schoolInvoicesProvider);
    final AsyncValue<List<AbsenceReport>> absences = ref.watch(schoolAbsencesProvider);
    final List<SchoolInvoice> bills = invoices.value ?? const <SchoolInvoice>[];
    final double due = invoicesDue(bills);

    return Scaffold(
      key: const ValueKey<String>(ParentDashboardScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('لوحة ولي الأمر'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('parent-refresh'),
            tooltip: 'تحديث',
            onPressed: () => _refresh(ref),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: trips.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 130),
          error: (Object error, _) => ErrorState(
            message: 'تعذّر تحميل لوحة ولي الأمر.',
            onRetry: () => ref.invalidate(studentTripsProvider),
          ),
          data: (List<StudentTrip> list) {
            if (list.isEmpty) {
              return EmptyState(
                title: 'لا أبناء مسجّلين',
                message: 'سجّل طفلك الأول لعرض حالته اليومية وفواتيره.',
                icon: Icons.family_restroom_rounded,
                actionLabel: 'تسجيل طالب',
                onAction: () => context.pushSchoolAddStudent(),
              );
            }
            final List<AbsenceReport> recent =
                (absences.value ?? const <AbsenceReport>[]).take(3).toList();
            return RefreshIndicator(
              onRefresh: () => _refresh(ref),
              child: ListView(
                padding: AppSpacing.page,
                children: <Widget>[
                  AppCard(
                    color: AppColors.primarySoft,
                    borderColor: AppColors.primary.withValues(alpha: 0.25),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.account_balance_wallet_rounded,
                            color: AppColors.primaryDark),
                        AppSpacing.w12,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'إجمالي مستحق',
                                style: AppTextStyles.caption11(AppColors.textSecondary),
                              ),
                              Text(
                                Money.label(due),
                                key: const ValueKey<String>('parent-due-total'),
                                style: AppTextStyles.h2(AppColors.textPrimary),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${list.length} أبناء',
                          style: AppTextStyles.caption11(AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.h16,
                  Row(
                    children: <Widget>[
                      Text('الأبناء اليوم', style: AppTextStyles.h3(AppColors.textPrimary)),
                      const Spacer(),
                      TextButton.icon(
                        key: const ValueKey<String>('parent-add-child'),
                        onPressed: () => context.pushSchoolAddStudent(),
                        icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                        label: const Text('إضافة'),
                      ),
                    ],
                  ),
                  for (final StudentTrip trip in list) ...<Widget>[
                    _ChildRow(trip: trip),
                    AppSpacing.h8,
                  ],
                  if (recent.isNotEmpty) ...<Widget>[
                    AppSpacing.h16,
                    Text('آخر بلاغات الغياب', style: AppTextStyles.h3(AppColors.textPrimary)),
                    AppSpacing.h8,
                    for (final AbsenceReport report in recent)
                      _AbsenceRow(
                        report: report,
                        studentName: _nameOf(list, report.studentId),
                      ),
                  ],
                  AppSpacing.h16,
                  TextButton.icon(
                    key: const ValueKey<String>('parent-invoices-cta'),
                    onPressed: () => context.pushSchoolInvoices(),
                    icon: const Icon(Icons.receipt_long_rounded, size: 18),
                    label: const Text('كل الفواتير'),
                  ),
                  const SizedBox(height: 40),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  static String _nameOf(List<StudentTrip> trips, String studentId) {
    for (final StudentTrip trip in trips) {
      if (trip.student.id == studentId) return trip.student.name;
    }
    return 'طالب';
  }
}

class _ChildRow extends StatelessWidget {
  const _ChildRow({required this.trip});

  final StudentTrip trip;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ValueKey<String>('parent-child-${trip.student.id}'),
      child: Column(
        children: <Widget>[
          StudentIdentity(
            student: trip.student,
            subtitle: '${trip.student.grade} • ${trip.routeLabel}',
            radius: 20,
            trailing: PhaseChip(phase: trip.phase),
          ),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              IconButton(
                key: ValueKey<String>('parent-track-${trip.student.id}'),
                tooltip: 'تتبع اليوم',
                onPressed: () => context.pushSchoolTracking(trip.student.id),
                icon: const Icon(Icons.near_me_rounded, size: 20),
              ),
              IconButton(
                key: ValueKey<String>('parent-absence-${trip.student.id}'),
                tooltip: 'تسجيل غياب',
                onPressed: () => context.pushParentAbsence(trip.student.id),
                icon: const Icon(Icons.event_busy_rounded, size: 20),
              ),
              const Spacer(),
              if (trip.student.hasLine)
                TextButton.icon(
                  key: ValueKey<String>('parent-chat-${trip.student.id}'),
                  onPressed: () => context.pushParentChat(trip.student.lineId!),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                  label: const Text('المحادثة'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AbsenceRow extends StatelessWidget {
  const _AbsenceRow({required this.report, required this.studentName});

  final AbsenceReport report;
  final String studentName;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s8),
      child: Row(
        key: ValueKey<String>('parent-absence-report-${report.id}'),
        children: <Widget>[
          Icon(Icons.event_busy_rounded, size: 16, color: AppColors.warning),
          AppSpacing.w8,
          Expanded(
            child: Text(
              '$studentName • ${report.reason.label} • ${schoolDate(report.date)}',
              style: AppTextStyles.caption11(AppColors.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
