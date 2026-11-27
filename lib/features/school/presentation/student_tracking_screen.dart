import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/entities/student_models.dart';
import 'providers/school_providers.dart';
import 'widgets/school_widgets.dart';

/// `/school/tracking/:id` — today's state of one child: the phase, the line,
/// the people on it and the way to call them.
///
/// The phase is derived from the line schedule and today's attendance; there is
/// no live GPS feed yet (DEBT-019), so the screen says so instead of drawing a
/// bus that is not there.
class StudentTrackingScreen extends ConsumerWidget {
  const StudentTrackingScreen({super.key, required this.studentId});

  static const String screenKey = 'student-tracking-screen';

  final String studentId;

  Future<void> _call(BuildContext context, String? phone) async {
    final String number = (phone ?? '').trim();
    if (number.isEmpty) {
      AppToast.error(context, 'لا يوجد رقم متاح للاتصال.');
      return;
    }
    try {
      await launchUrl(Uri.parse('tel:$number'));
    } catch (_) {
      if (context.mounted) AppToast.error(context, 'تعذّر فتح تطبيق الاتصال.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<StudentTrip?> async = ref.watch(studentTripProvider(studentId));

    return Scaffold(
      key: const ValueKey<String>(StudentTrackingScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('تتبع الطالب'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('tracking-refresh'),
            tooltip: 'تحديث',
            onPressed: () => ref.invalidate(studentTripProvider(studentId)),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 120),
          error: (Object error, _) => ErrorState(
            message: 'تعذّر تحميل حالة الطالب.',
            onRetry: () => ref.invalidate(studentTripProvider(studentId)),
          ),
          data: (StudentTrip? trip) {
            if (trip == null) {
              return const EmptyState(
                title: 'الطالب غير موجود',
                message: 'ربما حُذف السجل أو أنه لا يخص حسابك.',
                icon: Icons.person_off_rounded,
              );
            }
            return _Body(trip: trip, onCall: (String? phone) => _call(context, phone));
          },
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.trip, required this.onCall});

  final StudentTrip trip;
  final ValueChanged<String?> onCall;

  @override
  Widget build(BuildContext context) {
    final StudentPhase phase = trip.phase;
    return ListView(
      padding: AppSpacing.page,
      children: <Widget>[
        AppCard(
          color: schoolPhaseColor(phase).withValues(alpha: 0.08),
          borderColor: schoolPhaseColor(phase).withValues(alpha: 0.3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              StudentIdentity(
                student: trip.student,
                subtitle: '${trip.student.grade} • ${trip.routeLabel}',
                radius: 26,
                titleStyle: AppTextStyles.h2(AppColors.textPrimary),
              ),
              AppSpacing.h16,
              Row(
                children: <Widget>[
                  Icon(phase.icon, color: schoolPhaseColor(phase), size: 20),
                  AppSpacing.w8,
                  Text(phase.label, style: AppTextStyles.h4(schoolPhaseColor(phase))),
                ],
              ),
              AppSpacing.h12,
              ClipRRect(
                borderRadius: AppRadius.pillAll,
                child: LinearProgressIndicator(
                  key: const ValueKey<String>('tracking-progress'),
                  value: trip.progress,
                  minHeight: 8,
                  backgroundColor: AppColors.surfaceMuted,
                  color: schoolPhaseColor(phase),
                ),
              ),
              AppSpacing.h8,
              Text(
                trip.attendance.label,
                key: const ValueKey<String>('tracking-attendance'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ],
          ),
        ),
        AppSpacing.h12,
        AppCard(
          child: Column(
            children: <Widget>[
              _Row(icon: Icons.school_rounded, label: 'المدرسة', value: trip.routeLabel),
              _Row(
                icon: Icons.wb_twilight_rounded,
                label: 'الانطلاق',
                value: trip.morningTime ?? 'لم يُحدَّد',
              ),
              _Row(
                icon: Icons.nightlight_round,
                label: 'العودة',
                value: trip.returnTime ?? 'ذهاب فقط',
              ),
              _Row(
                icon: Icons.badge_rounded,
                label: 'الكابتن',
                value: trip.captainName ?? 'بانتظار التعيين',
              ),
              _Row(
                icon: Icons.supervisor_account_rounded,
                label: 'المشرفة',
                value: trip.matronName ?? 'غير محددة',
              ),
            ],
          ),
        ),
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey<String>('tracking-call'),
                onPressed: trip.hasContact ? () => onCall(trip.contactPhone) : null,
                icon: const Icon(Icons.phone_rounded, size: 18),
                label: const Text('اتصل بالمشرفة'),
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: TextButton.icon(
                key: const ValueKey<String>('tracking-absence'),
                onPressed: () => context.pushParentAbsence(trip.student.id),
                icon: const Icon(Icons.event_busy_rounded, size: 18),
                label: const Text('تسجيل غياب'),
              ),
            ),
          ],
        ),
        AppSpacing.h12,
        AppCard(
          key: const ValueKey<String>('tracking-note'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.textTertiary),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  'الحالة محسوبة من جدول الخط وتسجيل الحضور، وليست موقعًا حيًا. '
                  'التتبع اللحظي سيُربط بموقع الحافلة في المرحلة 12.',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: AppColors.textSecondary),
          AppSpacing.w8,
          Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body13(AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
