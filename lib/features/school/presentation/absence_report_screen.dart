import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../domain/entities/student_models.dart';
import 'providers/school_providers.dart';
import 'widgets/school_widgets.dart';

/// `/parent/absence/:studentId` — tells the line that a child will not ride.
///
/// Gated by `school_parent_enabled`. The app accepts today and the previous
/// seven days, one report per child per day (a second report updates the first).
class AbsenceReportScreen extends ConsumerStatefulWidget {
  const AbsenceReportScreen({super.key, required this.studentId});

  static const String screenKey = 'absence-report-screen';

  final String studentId;

  @override
  ConsumerState<AbsenceReportScreen> createState() => _AbsenceReportScreenState();
}

class _AbsenceReportScreenState extends ConsumerState<AbsenceReportScreen> {
  final TextEditingController _notes = TextEditingController();

  DateTime _date = dateOnly(DateTime.now());
  AbsenceReason _reason = AbsenceReason.sick;
  bool _notifySchool = true;
  bool _notifyMatron = true;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final DateTime today = dateOnly(DateTime.now());
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: today.subtract(const Duration(days: 7)),
      lastDate: today,
      helpText: 'يوم الغياب',
    );
    if (picked != null) setState(() => _date = dateOnly(picked));
  }

  Future<void> _submit(Student student) async {
    final AbsenceDraft draft = AbsenceDraft(
      studentId: student.id,
      guardianId: ref.read(currentUserProvider)?.id ?? student.guardianId,
      date: _date,
      reason: _reason,
      notes: _notes.text,
      notifySchool: _notifySchool,
      notifyMatron: _notifyMatron,
    );
    final AbsenceReport? report =
        await ref.read(absenceProvider.notifier).submit(draft);
    if (!mounted) return;
    if (report == null) {
      AppToast.error(context, ref.read(absenceProvider).error ?? 'تعذّر تسجيل الغياب.');
      return;
    }
    AppToast.success(context, 'تم تسجيل غياب ${student.name} يوم ${schoolDay(report.date)}.');
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.school);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<Student?> async = ref.watch(studentByIdProvider(widget.studentId));
    final bool submitting = ref.watch(absenceProvider).submitting;

    return Scaffold(
      key: const ValueKey<String>(AbsenceReportScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('تسجيل غياب'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 2, height: 110),
          error: (Object error, _) => ErrorState(
            message: 'تعذّر تحميل بيانات الطالب.',
            onRetry: () => ref.invalidate(studentByIdProvider(widget.studentId)),
          ),
          data: (Student? student) {
            if (student == null) {
              return const EmptyState(
                title: 'الطالب غير موجود',
                message: 'لا يمكن تسجيل غياب لطالب غير مسجّل على حسابك.',
                icon: Icons.person_off_rounded,
              );
            }
            final bool alreadyReported = _reportedOn(_date);
            return Column(
              children: <Widget>[
                Expanded(
                  child: ListView(
                    padding: AppSpacing.page,
                    children: <Widget>[
                      AppCard(
                        child: StudentIdentity(
                          student: student,
                          subtitle: '${student.grade} • ${student.schoolName}',
                        ),
                      ),
                      AppSpacing.h12,
                      AppCard(
                        key: const ValueKey<String>('absence-date'),
                        onTap: _pickDate,
                        child: Row(
                          children: <Widget>[
                            Icon(Icons.event_busy_rounded, color: AppColors.primary),
                            AppSpacing.w12,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text('يوم الغياب',
                                      style: AppTextStyles.caption11(AppColors.textSecondary)),
                                  Text(
                                    schoolDate(_date),
                                    key: const ValueKey<String>('absence-date-value'),
                                    style: AppTextStyles.h4(AppColors.textPrimary),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.edit_outlined, size: 18),
                          ],
                        ),
                      ),
                      if (alreadyReported) ...<Widget>[
                        AppSpacing.h8,
                        Text(
                          'يوجد بلاغ مسجل لهذا اليوم — الحفظ سيحدّثه.',
                          key: const ValueKey<String>('absence-existing'),
                          style: AppTextStyles.caption11(AppColors.warning),
                        ),
                      ],
                      AppSpacing.h16,
                      Text('السبب', style: AppTextStyles.h4(AppColors.textPrimary)),
                      AppSpacing.h8,
                      Wrap(
                        spacing: AppSpacing.s8,
                        runSpacing: AppSpacing.s8,
                        children: <Widget>[
                          for (final AbsenceReason reason in AbsenceReason.values)
                            ChoiceChip(
                              key: ValueKey<String>('absence-reason-${reason.name}'),
                              label: Text(reason.label),
                              selected: _reason == reason,
                              onSelected: (_) => setState(() => _reason = reason),
                            ),
                        ],
                      ),
                      AppSpacing.h16,
                      AppTextField(
                        controller: _notes,
                        label: 'ملاحظات للمدرسة',
                        hint: 'مثال: حرارة مرتفعة، راحة يومين',
                        fieldKey: const ValueKey<String>('absence-notes'),
                        maxLines: 3,
                      ),
                      AppSpacing.h12,
                      AppCard(
                        // A transparent Material keeps the switches' ink on this
                        // card instead of the page behind its DecoratedBox.
                        child: Material(
                          type: MaterialType.transparency,
                          child: Column(
                          children: <Widget>[
                            SwitchListTile(
                              key: const ValueKey<String>('absence-notify-school'),
                              contentPadding: EdgeInsets.zero,
                              value: _notifySchool,
                              onChanged: (bool value) =>
                                  setState(() => _notifySchool = value),
                              secondary: const Icon(Icons.school_rounded),
                              title: const Text('إبلاغ المدرسة'),
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              key: const ValueKey<String>('absence-notify-matron'),
                              contentPadding: EdgeInsets.zero,
                              value: _notifyMatron,
                              onChanged: (bool value) =>
                                  setState(() => _notifyMatron = value),
                              secondary: const Icon(Icons.supervisor_account_rounded),
                              title: const Text('إبلاغ مشرفة الخط'),
                            ),
                          ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 90),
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
                  child: PrimaryButton(
                    key: const ValueKey<String>('absence-submit'),
                    label: 'تسجيل الغياب',
                    icon: Icons.event_busy_rounded,
                    loading: submitting,
                    enabled: !submitting,
                    onPressed: () => _submit(student),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  bool _reportedOn(DateTime day) {
    final List<AbsenceReport> reports =
        ref.watch(schoolAbsencesProvider).value ?? const <AbsenceReport>[];
    return reports.any((AbsenceReport report) =>
        report.studentId == widget.studentId && dateOnly(report.date) == dateOnly(day));
  }
}
