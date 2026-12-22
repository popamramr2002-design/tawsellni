import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/student_models.dart';
import 'providers/school_providers.dart';
import 'widgets/school_widgets.dart';
import '../../../core/l10n/locale_controller.dart';

/// `/school` — the guardian's home: every child, where they are today and the
/// three things a parent opens the app for (absence, bills, a new seat).
///
/// Gated by `school_parent_enabled`; with the flag off the route keeps the
/// existing subscription screen.
class SchoolHomeScreen extends ConsumerWidget {
  const SchoolHomeScreen({super.key});

  static const String screenKey = 'school-home-screen';

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(studentsProvider);
    ref.invalidate(studentTripsProvider);
    ref.invalidate(schoolInvoicesProvider);
    await ref.read(studentTripsProvider.future);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<StudentTrip>> trips = ref.watch(studentTripsProvider);
    final AsyncValue<List<SchoolInvoice>> invoices = ref.watch(schoolInvoicesProvider);
    final double due = invoicesDue(invoices.value ?? const <SchoolInvoice>[]);

    return ServiceScaffold(
      serviceId: 'school',
      title: context.l10n.t('schoolAppBarTitle'),
      screenKey: const ValueKey<String>(SchoolHomeScreen.screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('school-appbar-invoices'),
          tooltip: context.l10n.t('drawer_orders'),
          onPressed: () => context.pushSchoolInvoices(),
          icon: const Icon(Icons.receipt_long_rounded),
        ),
      ],
      body: SafeArea(
        child: trips.when(
          // The skeleton brings its own scroll view, so it stays the indicator's
          // only child while the first read is still in flight.
          loading: () => RefreshIndicator(
            onRefresh: () => _refresh(ref),
            child: const LoadingSkeleton(itemCount: 3, height: 150),
          ),
          error: (Object error, _) => ServicePageBody(
            onRefresh: () => _refresh(ref),
            children: <Widget>[
              ServicePageNote(text: context.l10n.t('home_school_desc')),
              ErrorState(
                message: 'تعذّر تحميل بيانات الأبناء.',
                onRetry: () => ref.invalidate(studentTripsProvider),
              ),
            ],
          ),
          data: (List<StudentTrip> list) {
            return ServicePageBody(
              onRefresh: () => _refresh(ref),
              children: <Widget>[
                // A bill that is owed outranks everything else here, the way a
                // live order outranks the question on `/home`.
                if (due > 0) ...<Widget>[
                  _DueBanner(due: due),
                  AppSpacing.h12,
                ],
                ServicePageNote(text: context.l10n.t('home_school_desc')),
                if (list.isEmpty)
                  EmptyState(
                    title: 'لم تسجّل طالبًا بعد',
                    message: 'أضف بيانات طفلك ومدرسته لنعرض حالته اليومية وفواتيره هنا.',
                    icon: Icons.school_outlined,
                    actionLabel: 'تسجيل طالب',
                    onAction: () => context.pushSchoolAddStudent(),
                  )
                else ...<Widget>[
                  // The three shortcuts sit where `/home` puts its rail: under
                  // the opening line, above the detail cards.
                  _QuickActions(onAdd: () => context.pushSchoolAddStudent()),
                  AppSpacing.h16,
                  for (final StudentTrip trip in list) ...<Widget>[
                    _ChildCard(trip: trip),
                    AppSpacing.h12,
                  ],
                  AppSpacing.h4,
                  TextButton.icon(
                    key: const ValueKey<String>('school-booking-cta'),
                    onPressed: () => context.push(AppRoutes.schoolBooking),
                    icon: const Icon(Icons.event_seat_rounded, size: 18),
                    label: const Text('اشتراك مقعد جديد'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

}

class _DueBanner extends StatelessWidget {
  const _DueBanner({required this.due});

  final double due;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey<String>('school-due-banner'),
      color: AppColors.warning.withValues(alpha: 0.1),
      borderColor: AppColors.warning.withValues(alpha: 0.35),
      onTap: () => context.pushSchoolInvoices(),
      child: Row(
        children: <Widget>[
          Icon(Icons.receipt_long_rounded, color: AppColors.warning),
          AppSpacing.w8,
          Expanded(
            child: Text(
              'مستحق ${Money.label(due)} — اضغط لعرض الفواتير',
              style: AppTextStyles.body13(AppColors.textPrimary),
            ),
          ),
          const Icon(Icons.chevron_left_rounded, size: 18),
        ],
      ),
    );
  }
}

class _ChildCard extends StatelessWidget {
  const _ChildCard({required this.trip});

  final StudentTrip trip;

  @override
  Widget build(BuildContext context) {
    final Student student = trip.student;
    return AppCard(
      key: ValueKey<String>('school-child-${student.id}'),
      onTap: () => context.pushSchoolTracking(student.id),
      semanticLabel: '${student.name}، ${trip.phase.label}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          StudentIdentity(
            student: student,
            subtitle: '${student.grade} • ${trip.routeLabel}',
            trailing: PhaseChip(phase: trip.phase),
          ),
          const Divider(height: AppSpacing.s24),
          Row(
            children: <Widget>[
              Icon(Icons.wb_twilight_rounded, size: 15, color: AppColors.textSecondary),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  trip.morningTime == null
                      ? 'لم يُحدَّد خط بعد'
                      : 'انطلاق ${trip.morningTime}${trip.returnTime == null ? ' • ذهاب فقط' : ' • عودة ${trip.returnTime}'}',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ),
            ],
          ),
          if (trip.captainName != null || trip.matronName != null) ...<Widget>[
            AppSpacing.h4,
            Row(
              children: <Widget>[
                Icon(Icons.person_pin_circle_rounded,
                    size: 15, color: AppColors.textSecondary),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    [
                      if (trip.captainName != null) 'الكابتن ${trip.captainName}',
                      if (trip.matronName != null) 'المشرفة ${trip.matronName}',
                    ].join(' • '),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  key: ValueKey<String>('school-track-${student.id}'),
                  onPressed: () => context.pushSchoolTracking(student.id),
                  icon: const Icon(Icons.near_me_rounded, size: 18),
                  label: const Text('تتبع اليوم'),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: TextButton.icon(
                  key: ValueKey<String>('school-absence-${student.id}'),
                  onPressed: () => context.pushParentAbsence(student.id),
                  icon: const Icon(Icons.event_busy_rounded, size: 18),
                  label: const Text('تسجيل غياب'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _Action(
            actionKey: 'school-quick-add',
            icon: Icons.person_add_alt_1_rounded,
            label: 'طالب جديد',
            onTap: onAdd,
          ),
        ),
        AppSpacing.w8,
        Expanded(
          child: _Action(
            actionKey: 'school-quick-invoices',
            icon: Icons.receipt_long_rounded,
            label: 'الفواتير',
            onTap: () => context.pushSchoolInvoices(),
          ),
        ),
        AppSpacing.w8,
        Expanded(
          child: _Action(
            actionKey: 'school-quick-dashboard',
            icon: Icons.dashboard_rounded,
            label: 'لوحة ولي الأمر',
            onTap: () => context.pushParentDashboard(),
          ),
        ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.actionKey,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String actionKey;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ValueKey<String>(actionKey),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12, horizontal: AppSpacing.s8),
      onTap: onTap,
      child: Column(
        children: <Widget>[
          Icon(icon, color: AppColors.primary, size: 22),
          AppSpacing.h8,
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            style: AppTextStyles.caption11(AppColors.textPrimary),
          ),
        ],
      ),
    );
  }
}
