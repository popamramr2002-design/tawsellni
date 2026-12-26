import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/entities/school_models.dart';
import 'providers/school_providers.dart';

/// «توصيل المدارس»: monthly school seats for a child, with the parent's live
/// subscriptions, the served schools and the steps of the service.
class SchoolTransportScreen extends ConsumerWidget {
  const SchoolTransportScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(schoolsProvider);
    ref.invalidate(mySchoolSubscriptionsProvider);
    await ref.read(mySchoolSubscriptionsProvider.future);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<SchoolSubscription>> mine = ref.watch(mySchoolSubscriptionsProvider);
    final AsyncValue<List<School>> schools = ref.watch(schoolsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('توصيل المدارس')),
      body: RefreshIndicator(
        onRefresh: () => _refresh(ref),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 96),
          children: <Widget>[
            _HeroCard(onBooking: () => context.push(AppRoutes.schoolBooking)),
            AppSpacing.h16,
            SectionHeader(
              title: 'اشتراكاتي',
              subtitle: mine.valueOrNull == null ? null : '${mine.valueOrNull!.length} اشتراك',
              actionLabel: 'اشتراك جديد',
              onAction: () => context.push(AppRoutes.schoolBooking),
            ),
            mine.when(
              loading: () => const SkeletonList(itemCount: 2, height: 96),
              error: (Object error, StackTrace stack) => AppCard(
                child: Row(
                  children: <Widget>[
                    Icon(Icons.error_outline_rounded, color: AppColors.danger),
                    AppSpacing.w8,
                    Expanded(child: Text(AppErrors.message(error), style: theme.textTheme.labelSmall)),
                  ],
                ),
              ),
              data: (List<SchoolSubscription> list) => list.isEmpty
                  ? AppCard(
                      color: AppColors.primarySoft,
                      borderColor: AppColors.primary.withValues(alpha: 0.2),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.event_seat_rounded, color: AppColors.primaryDark),
                          AppSpacing.w12,
                          Expanded(
                            child: Text(
                              'لا يوجد اشتراك بعد. احجز مقعدًا لطفلك بمواعيد ثابتة وكابتن معتمد.',
                              style: theme.textTheme.labelMedium,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      children: <Widget>[
                        for (final SchoolSubscription item in list) ...<Widget>[
                          _SubscriptionCard(
                            subscription: item,
                            onPause: () => _setStatus(ref, item, SchoolSubscriptionStatus.paused),
                            onResume: () => _setStatus(ref, item, SchoolSubscriptionStatus.active),
                            onCancel: () => _cancel(context, ref, item),
                          ),
                          AppSpacing.h8,
                        ],
                      ],
                    ),
            ),
            AppSpacing.h16,
            const SectionHeader(
              title: 'مدارس نخدمها',
              subtitle: 'اختر مدرسة الطفل وسنحدد أقرب كابتن على خطها',
            ),
            schools.when(
              loading: () => const SkeletonList(itemCount: 3, height: 64),
              error: (Object error, StackTrace stack) => ErrorView(
                message: AppErrors.message(error),
                onRetry: () => ref.invalidate(schoolsProvider),
              ),
              data: (List<School> list) => AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: <Widget>[
                    for (int i = 0; i < list.length; i++) ...<Widget>[
                      ListTile(
                        leading: CircleAvatar(
                          backgroundColor: AppColors.primarySoft,
                          child: Icon(Icons.school_rounded, color: AppColors.primaryDark, size: 20),
                        ),
                        title: Text(list[i].name, style: theme.textTheme.bodyMedium),
                        subtitle: Text(
                          '${list[i].area} • ${list[i].stages.join(' / ')}',
                          style: theme.textTheme.labelSmall,
                        ),
                        trailing: IconButton(
                          tooltip: 'اشترك في هذه المدرسة',
                          onPressed: () => context.push(
                            '${AppRoutes.schoolBooking}?school=${list[i].id}',
                          ),
                          icon: const Icon(Icons.add_circle_outline_rounded),
                        ),
                      ),
                      if (i != list.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
              ),
            ),
            AppSpacing.h16,
            const SectionHeader(title: 'كيف يعمل الاشتراك؟'),
            const AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _Step(
                    index: 1,
                    title: 'سجّل بيانات الطفل والمدرسة',
                    body: 'الاسم والصف ونقطة السكن من الخريطة، ونحسب المسافة حتى بوابة المدرسة.',
                  ),
                  _Step(
                    index: 2,
                    title: 'اختر الفان أو الملاكي',
                    body: 'الفان يشارك المقعد مع زملاء ومع مشرف، والملاكي أسرع وخصوصية أعلى.',
                  ),
                  _Step(
                    index: 3,
                    title: 'حدد الأيام والمواعيد',
                    body: 'السبت إلى الخميس، ذهاب فقط أو ذهاب وعودة، بوقت ثابت كل يوم.',
                  ),
                  _Step(
                    index: 4,
                    title: 'كابتن معتمد يستلم الخط',
                    body: 'نعتمد الكابتن ووثائقه، ويصلك إشعار بتفاصيل الخط ورقمه قبل بداية الشهر.',
                    last: true,
                  ),
                ],
              ),
            ),
            AppSpacing.h16,
            AppCard(
              color: AppColors.warning.withValues(alpha: 0.08),
              borderColor: AppColors.warning.withValues(alpha: 0.3),
              child: Row(
                children: <Widget>[
                  Icon(Icons.shield_outlined, color: AppColors.warning),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      'الاشتراك شهري (٤ أسابيع دراسية) ويُدفع كاش للكابتن أو يُخصم من المحفظة. '
                      'إيقاف الاشتراك متاح قبل بداية الشهر، والغياب الفردي لا يُسترد.',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.schoolBooking),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.school_rounded),
        label: const Text('احجز مقعد'),
      ),
    );
  }

  Future<void> _setStatus(
    WidgetRef ref,
    SchoolSubscription subscription,
    SchoolSubscriptionStatus status,
  ) async {
    try {
      await ref
          .read(schoolRepositoryForProvider(false))
          .setStatus(subscription.id, status);
      ref.invalidate(mySchoolSubscriptionsProvider);
    } catch (error) {
      if (ref.context.mounted) {
        showAppSnack(ref.context, AppErrors.message(error), error: true);
      }
    }
  }

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    SchoolSubscription subscription,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('إلغاء الاشتراك؟'),
        content: Text(
          'سيتم إلغاء مقعد ${subscription.childName} في ${subscription.schoolName}. '
          'يمكنك الاشتراك مرة أخرى في أي وقت.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('رجوع'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('تأكيد الإلغاء', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(schoolRepositoryForProvider(false))
          .setStatus(subscription.id, SchoolSubscriptionStatus.cancelled);
      ref.invalidate(mySchoolSubscriptionsProvider);
      if (context.mounted) showAppSnack(context, 'تم إلغاء الاشتراك');
    } catch (error) {
      if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.onBooking});

  final VoidCallback onBooking;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: AppRadius.lgAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(AppSpacing.s10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: AppRadius.mdAll,
                ),
                child: const Icon(Icons.school_rounded, color: Colors.white),
              ),
              AppSpacing.w12,
              const Expanded(
                child: Text(
                  'مدارس عمهم',
                  style: TextStyle(
                    fontFamily: AppTextStyles.fontFamily,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          const Text(
            'مقعد ثابت لطفلك في فان مدرسي أو ملاكي، كابتن معتمد ومواعيد لا تتأخر.',
            style: TextStyle(fontFamily: AppTextStyles.fontFamily, color: Colors.white70, fontSize: 13, height: 1.5),
          ),
          AppSpacing.h12,
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _HeroChip(icon: Icons.verified_user_rounded, label: 'كابتن موثّق'),
              _HeroChip(icon: Icons.ac_unit_rounded, label: 'تكييف ومشرف'),
              _HeroChip(icon: Icons.notifications_active_rounded, label: 'إشعار صعود ونزول'),
            ],
          ),
          AppSpacing.h16,
          AppButton(
            label: 'اشترك الآن',
            icon: Icons.event_seat_rounded,
            onPressed: onBooking,
          ),
          AppSpacing.h8,
          Text(
            'الأسعار تبدأ من ${Money.label(SchoolPricing.minMonthly)} شهريًا',
            style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
          ),
        ],
      ),
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s10, vertical: AppSpacing.s6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: AppRadius.pillAll,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: Colors.white),
          AppSpacing.w4,
          Text(
            label,
            style: const TextStyle(fontFamily: AppTextStyles.fontFamily, fontSize: 12, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({
    required this.subscription,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
  });

  final SchoolSubscription subscription;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCancel;

  Color get _statusColor => switch (subscription.status) {
        SchoolSubscriptionStatus.active => AppColors.accent,
        SchoolSubscriptionStatus.pending => AppColors.warning,
        SchoolSubscriptionStatus.paused => AppColors.info,
        SchoolSubscriptionStatus.cancelled => AppColors.danger,
      };

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // A child saved without a name must not crash the avatar initial.
    final String childName = subscription.childName.trim();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.primarySoft,
                child: Text(
                  childName.isEmpty ? 'ط' : childName.characters.first,
                  style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(subscription.childName, style: theme.textTheme.titleSmall),
                    Text(
                      '${subscription.schoolName} • ${subscription.schoolArea}',
                      style: theme.textTheme.labelSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              StatusBadge(label: subscription.status.label, color: _statusColor),
            ],
          ),
          const Divider(height: 18),
          _InfoRow(
            icon: Icons.calendar_month_rounded,
            text: subscription.scheduleLabel,
          ),
          _InfoRow(
            icon: Icons.schedule_rounded,
            text: subscription.roundTrip
                ? '${subscription.morningTime} صباحًا • العودة ${subscription.returnTime}'
                : '${subscription.morningTime} صباحًا • ذهاب فقط',
          ),
          _InfoRow(
            icon: subscription.vehicle.icon,
            text: '${subscription.vehicle.label} • ${subscription.distanceKm} كم',
          ),
          _InfoRow(
            icon: Icons.payments_rounded,
            text: '${Money.label(subscription.monthlyPrice)} شهريًا • '
                '${subscription.paymentMethod == 'wallet' ? 'خصم من المحفظة' : 'كاش للكابتن'}',
          ),
          _InfoRow(
            icon: Icons.person_pin_circle_rounded,
            text: subscription.hasCaptain
                ? 'الكابتن: ${subscription.captainName}'
                : 'لم يُحدَّد الكابتن بعد — نبحث عن أقرب كابتن على الخط',
          ),
          if (subscription.status == SchoolSubscriptionStatus.active ||
              subscription.status == SchoolSubscriptionStatus.paused) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: subscription.status == SchoolSubscriptionStatus.active
                        ? onPause
                        : onResume,
                    icon: Icon(
                      subscription.status == SchoolSubscriptionStatus.active
                          ? Icons.pause_circle_outline_rounded
                          : Icons.play_circle_outline_rounded,
                      size: 18,
                    ),
                    label: Text(
                      subscription.status == SchoolSubscriptionStatus.active
                          ? 'إيقاف مؤقت'
                          : 'استئناف',
                    ),
                  ),
                ),
                AppSpacing.w8,
                Expanded(
                  child: TextButton(
                    onPressed: onCancel,
                    child: Text('إلغاء', style: TextStyle(color: AppColors.danger)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 15, color: AppColors.textSecondary),
          AppSpacing.w8,
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.labelSmall,
              maxLines: 2,
            ),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.index, required this.title, required this.body, this.last = false});

  final int index;
  final String title;
  final String body;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Column(
          children: <Widget>[
            CircleAvatar(
              radius: 12,
              backgroundColor: AppColors.primarySoft,
              child: Text(
                '$index',
                style: theme.textTheme.labelSmall?.copyWith(color: AppColors.primaryDark),
              ),
            ),
            if (!last)
              Container(
                width: 1.5,
                height: 34,
                color: AppColors.primary.withValues(alpha: 0.25),
              ),
          ],
        ),
        AppSpacing.w12,
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: theme.textTheme.titleSmall),
                Text(body, style: theme.textTheme.labelSmall),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
