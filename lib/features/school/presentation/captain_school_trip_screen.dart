import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/arabic_digits.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/entities/student_models.dart';
import 'providers/school_providers.dart';
import 'widgets/school_widgets.dart';

/// `/captain/school-trip/:id` — the captain marks who boarded, who came back
/// home and who is absent, then closes the run.
///
/// Gated by `school_captain_enabled`; the line itself stays claimable from the
/// existing captain school screen.
class CaptainSchoolTripScreen extends ConsumerWidget {
  const CaptainSchoolTripScreen({super.key, required this.lineId});

  static const String screenKey = 'captain-school-trip-screen';

  final String lineId;

  Future<void> _mark(
    BuildContext context,
    WidgetRef ref,
    String studentId,
    SchoolAttendanceStatus status,
  ) async {
    final String? error = await ref
        .read(captainSchoolRunProvider(lineId).notifier)
        .mark(studentId, status);
    if (error != null && context.mounted) AppToast.error(context, error);
  }

  Future<void> _finish(BuildContext context, SchoolRun run) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('إنهاء الرحلة؟'),
        content: Text(
          'سجّلت ${ArabicDigits.format(run.handled)} من ${ArabicDigits.format(run.total)} طفلًا. '
          'بعد الإنهاء لا يمكن تعديل حضور اليوم.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('رجوع'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('إنهاء'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    AppToast.success(context, 'تم إنهاء رحلة ${run.line.schoolName}.');
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.captainSchool);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<SchoolRun> async = ref.watch(captainSchoolRunProvider(lineId));

    return Scaffold(
      key: const ValueKey<String>(CaptainSchoolTripScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('رحلة مدرسية'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('run-refresh'),
            tooltip: 'تحديث',
            onPressed: () => ref.invalidate(captainSchoolRunProvider(lineId)),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 4, height: 80),
          error: (Object error, _) => ErrorState(
            message: 'تعذّر تحميل رحلة المدرسة.',
            onRetry: () => ref.invalidate(captainSchoolRunProvider(lineId)),
          ),
          data: (SchoolRun run) {
            if (run.students.isEmpty) {
              return const EmptyState(
                title: 'لا طلاب على هذا الخط',
                message: 'سيظهر الطلاب بعد أن يسجّلهم أولياء الأمور.',
                icon: Icons.groups_outlined,
              );
            }
            return Column(
              children: <Widget>[
                Expanded(
                  child: ListView(
                    padding: AppSpacing.page,
                    children: <Widget>[
                      _Header(run: run),
                      AppSpacing.h12,
                      for (final Student student in run.students) ...<Widget>[
                        _StudentRow(
                          student: student,
                          status: run.statusOf(student.id),
                          onMark: (SchoolAttendanceStatus status) =>
                              _mark(context, ref, student.id, status),
                        ),
                        AppSpacing.h8,
                      ],
                      const SizedBox(height: 80),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s16,
                    AppSpacing.s8,
                    AppSpacing.s16,
                    AppSpacing.s16,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const ValueKey<String>('run-finish'),
                      onPressed: run.complete ? () => _finish(context, run) : null,
                      icon: const Icon(Icons.flag_rounded, size: 18),
                      label: Text(
                        run.complete
                            ? 'إنهاء الرحلة'
                            : 'باقٍ ${ArabicDigits.format(run.total - run.handled)} طفلًا',
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.run});

  final SchoolRun run;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.primarySoft,
      borderColor: AppColors.primary.withValues(alpha: 0.25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(run.line.schoolName, style: AppTextStyles.h3(AppColors.textPrimary)),
          Text(
            '${run.line.scheduleLabel} • ${run.line.morningTime}'
            '${run.line.returnTime == null ? ' • ذهاب فقط' : ' • عودة ${run.line.returnTime}'}',
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          if (run.line.matronName != null) ...<Widget>[
            AppSpacing.h4,
            Text(
              'المشرفة ${run.line.matronName}'
              '${run.line.matronPhone == null ? '' : ' • ${run.line.matronPhone}'}',
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
          AppSpacing.h12,
          ClipRRect(
            borderRadius: AppRadius.pillAll,
            child: LinearProgressIndicator(
              key: const ValueKey<String>('run-progress'),
              value: run.progress,
              minHeight: 8,
              backgroundColor: AppColors.surface,
              color: AppColors.primary,
            ),
          ),
          AppSpacing.h8,
          Text(
            '${ArabicDigits.format(run.handled)} من ${ArabicDigits.format(run.total)}',
            key: const ValueKey<String>('run-count'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _StudentRow extends StatelessWidget {
  const _StudentRow({
    required this.student,
    required this.status,
    required this.onMark,
  });

  final Student student;
  final SchoolAttendanceStatus status;
  final ValueChanged<SchoolAttendanceStatus> onMark;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ValueKey<String>('run-student-${student.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          StudentIdentity(
            student: student,
            subtitle: student.pickupAddress.isEmpty ? student.grade : student.pickupAddress,
            radius: 18,
            titleStyle: AppTextStyles.body13(AppColors.textPrimary),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(status.icon, size: 16, color: AppColors.textSecondary),
                const SizedBox(width: 4),
                Text(status.label, style: AppTextStyles.caption11(AppColors.textSecondary)),
              ],
            ),
          ),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: _MarkButton(
                  buttonKey: 'run-pickup-${student.id}',
                  label: 'صعد',
                  selected: status == SchoolAttendanceStatus.pickedUp,
                  onTap: () => onMark(SchoolAttendanceStatus.pickedUp),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: _MarkButton(
                  buttonKey: 'run-drop-${student.id}',
                  label: 'وصل',
                  selected: status == SchoolAttendanceStatus.droppedOff,
                  onTap: () => onMark(SchoolAttendanceStatus.droppedOff),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: _MarkButton(
                  buttonKey: 'run-absent-${student.id}',
                  label: 'غائب',
                  selected: status == SchoolAttendanceStatus.absent,
                  onTap: () => onMark(SchoolAttendanceStatus.absent),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MarkButton extends StatelessWidget {
  const _MarkButton({
    required this.buttonKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String buttonKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: selected
          ? FilledButton(
              key: ValueKey<String>(buttonKey),
              onPressed: onTap,
              style: FilledButton.styleFrom(padding: EdgeInsets.zero),
              child: Text(label, style: AppTextStyles.caption11(Colors.white)),
            )
          : OutlinedButton(
              key: ValueKey<String>(buttonKey),
              onPressed: onTap,
              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
              child: Text(label, style: AppTextStyles.caption11(AppColors.textPrimary)),
            ),
    );
  }
}
