import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/brand_marks.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../../wallet/presentation/widgets/payout_prompt.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../domain/entities/captain_models.dart';
import 'providers/captain_providers.dart';
import 'widgets/captain_widgets.dart';
import '../../../core/format/numbers.dart';

/// Captain home matching the reference: profile header, availability switch,
/// "الكل" filter with a live promo strip, and order cards with accept/bid.
class CaptainHomeScreen extends ConsumerStatefulWidget {
  const CaptainHomeScreen({super.key});

  @override
  ConsumerState<CaptainHomeScreen> createState() => _CaptainHomeScreenState();
}

class _CaptainHomeScreenState extends ConsumerState<CaptainHomeScreen> {
  bool _toggling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybePromptPayout(context, ref, captain: true);
    });
  }

  Future<void> _toggle(bool value) async {
    setState(() => _toggling = true);
    try {
      await ref.read(captainAvailabilityProvider.notifier).toggle(value);
      ref.invalidate(captainProfileProvider);
      if (mounted) {
        showAppSnack(context, value ? 'أصبحت متاحًا لاستقبال الطلبات' : 'تم إيقاف استقبال الطلبات');
      }
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<CaptainProfile> profile = ref.watch(captainProfileProvider);
    final AsyncValue<List<RideRequest>> nearby = ref.watch(nearbyRequestsProvider);
    final AsyncValue<DocumentSummary> docs = ref.watch(documentsSummaryProvider);
    final bool active = ref.watch(captainAvailabilityProvider).valueOrNull ?? false;
    final CaptainProfile? p = profile.valueOrNull;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(nearbyRequestsProvider);
          ref.invalidate(captainProfileProvider);
          await ref.read(nearbyRequestsProvider.future);
        },
        child: ListView(
          padding: EdgeInsets.zero,
          children: <Widget>[
            _CaptainHeader(profile: p),
            Transform.translate(
              offset: const Offset(0, -16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Column(
                  children: <Widget>[
                    _AvailabilityCard(
                      active: active,
                      busy: _toggling,
                      onChanged: _toggle,
                    ),
                    AppSpacing.h8,
                    AppCard(
                      onTap: () => context.push(AppRoutes.captainSchool),
                      color: BrandMarks.schoolTrip.withValues(alpha: 0.06),
                      borderColor: BrandMarks.schoolTrip.withValues(alpha: 0.28),
                      child: Row(
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.s8),
                            decoration: const BoxDecoration(
                              color: BrandMarks.schoolTrip,
                              borderRadius: AppRadius.mdAll,
                            ),
                            child: const Icon(Icons.school_rounded, color: Colors.white, size: 20),
                          ),
                          AppSpacing.w12,
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text('خطوط المدارس', style: theme.textTheme.titleSmall),
                                Text(
                                  'استلم خط مدرسة بدخل شهري ثابت بدلًا من الرحلات المتناثرة',
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_left_rounded),
                        ],
                      ),
                    ),
                    if (docs.valueOrNull != null && !(docs.valueOrNull!.allApproved)) ...<Widget>[
                      AppSpacing.h8,
                      AppCard(
                        color: AppColors.warning.withValues(alpha: 0.08),
                        borderColor: AppColors.warning.withValues(alpha: 0.35),
                        onTap: () => context.push(AppRoutes.onboarding),
                        child: Row(
                          children: <Widget>[
                            Icon(Icons.warning_amber_rounded, color: AppColors.warning),
                            AppSpacing.w8,
                            Expanded(
                              child: Text(
                                'وثائقك ${docs.valueOrNull!.completionPercent}% — لا يمكنك استقبال الطلبات قبل الاعتماد.',
                                style: theme.textTheme.labelSmall,
                              ),
                            ),
                            const Icon(Icons.chevron_left_rounded, size: 18),
                          ],
                        ),
                      ),
                    ],
                    AppSpacing.h12,
                    Row(
                      children: <Widget>[
                        StatusBadge(label: 'الكل', color: AppColors.primary, filled: true),
                        AppSpacing.w8,
                        StatusBadge(
                          label: p?.levelName ?? 'مبتدئ',
                          color: AppColors.warning,
                          icon: Icons.workspace_premium_rounded,
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () => ref.invalidate(nearbyRequestsProvider),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('تحديث'),
                        ),
                      ],
                    ),
                    if (nearby.valueOrNull != null && nearby.valueOrNull!.isNotEmpty) ...<Widget>[
                      AppSpacing.h4,
                      _PromoStrip(count: nearby.valueOrNull!.length),
                    ],
                    AppSpacing.h12,
                    if (!active)
                      StateViews.empty(
                        title: 'أنت غير متاح الآن',
                        message: 'فعّل «نشط» عشان توصلك طلبات الركاب القريبة منك.',
                        icon: Icons.location_off_rounded,
                        actionLabel: 'تصفح الطلبات على أي حال',
                        onAction: () => ref.invalidate(nearbyRequestsProvider),
                      )
                    else
                      nearby.when(
                        loading: () => const SkeletonList(itemCount: 3, height: 160),
                        error: (Object error, StackTrace stack) => StateViews.error(
                          error: error,
                          onRetry: () => ref.invalidate(nearbyRequestsProvider),
                        ),
                        data: (List<RideRequest> requests) {
                          if (requests.isEmpty) {
                            return StateViews.empty(
                              title: 'لا توجد طلبات قريبة الآن',
                              message: 'هيظهر هنا أي طلب جديد في منطقتك فورًا.',
                              icon: Icons.explore_off_rounded,
                              actionLabel: 'تحديث',
                              onAction: () => ref.invalidate(nearbyRequestsProvider),
                            );
                          }
                          return Column(
                            children: requests
                                .take(8)
                                .map(
                                  (RideRequest request) => Padding(
                                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                                    child: CaptainRequestCard(
                                      request: request,
                                      onTap: () => context.push(
                                        request.isScheduled
                                            ? AppRoutes.captainScheduled
                                            : AppRoutes.captainRequest(request.id),
                                      ),
                                      onAccept: () => context.push(AppRoutes.captainRequest(request.id)),
                                      onBid: () => context.push(AppRoutes.captainRequest(request.id)),
                                    ),
                                  ),
                                )
                                .toList(),
                          );
                        },
                      ),
                    AppSpacing.h24,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CaptainHeader extends StatelessWidget {
  const _CaptainHeader({required this.profile});

  final CaptainProfile? profile;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // A fresh account can carry an empty name, and `characters.first` on an
    // empty string throws: fall back to the label before it is shown.
    final String rawName = (profile?.name ?? '').trim();
    final String name = rawName.isEmpty ? 'كابتن' : rawName;
    final String vehicle = profile?.vehicle == null
        ? 'بدون مركبة مسجلة'
        : '${profile!.vehicle!.brand} ${profile!.vehicle!.model} • ${profile!.vehicle!.plate}';

    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s10, AppSpacing.md, 30),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 22,
                  backgroundColor: Colors.white.withValues(alpha: 0.25),
                  child: Text(
                    name.characters.first,
                    style: const TextStyle(
                      fontFamily: AppTextStyles.fontFamily,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        name,
                        style: theme.textTheme.titleSmall?.copyWith(color: Colors.white),
                      ),
                      Text(
                        vehicle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => context.push(AppRoutes.captainWallet),
                  icon: const Icon(Icons.account_balance_wallet_rounded, color: Colors.white),
                ),
                IconButton(
                  onPressed: () => context.push(AppRoutes.notifications),
                  icon: Badge(
                    backgroundColor: AppColors.danger,
                    label: const Text('3', style: TextStyle(fontSize: 12)),
                    child: const Icon(Icons.notifications_none_rounded, color: Colors.white),
                  ),
                ),
              ],
            ),
            AppSpacing.h12,
            Row(
              children: <Widget>[
                if ((profile?.rating ?? 0) > 0) ...<Widget>[
                  Icon(Icons.star_rounded, size: 15, color: AppColors.warning),
                  AppSpacing.w4,
                  Text(
                    (profile?.rating ?? 0).fmt(1),
                    style: theme.textTheme.labelSmall?.copyWith(color: Colors.white),
                  ),
                  AppSpacing.w12,
                ],
                const Icon(Icons.route_rounded, size: 15, color: Colors.white70),
                AppSpacing.w4,
                Text(
                  '${profile?.tripsCount ?? 0} رحلة',
                  style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
                ),
                const Spacer(),
                StatusBadge(
                  label: profile?.levelName ?? 'مبتدئ',
                  color: AppColors.warning,
                  icon: Icons.workspace_premium_rounded,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AvailabilityCard extends StatelessWidget {
  const _AvailabilityCard({
    required this.active,
    required this.busy,
    required this.onChanged,
  });

  final bool active;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.s6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: GestureDetector(
              onTap: busy ? null : () => onChanged(true),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.s10),
                decoration: BoxDecoration(
                  color: active ? AppColors.accent : Colors.transparent,
                  borderRadius: AppRadius.smAll,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(Icons.power_settings_new_rounded, size: 16, color: active ? Colors.white : AppColors.textSecondary),
                    AppSpacing.w6,
                    Text(
                      'نشط',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: active ? Colors.white : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: busy ? null : () => onChanged(false),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.s10),
                decoration: BoxDecoration(
                  color: !active ? AppColors.surfaceMuted : Colors.transparent,
                  borderRadius: AppRadius.smAll,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(Icons.pause_circle_outline_rounded, size: 16, color: !active ? AppColors.textPrimary : AppColors.textSecondary),
                    AppSpacing.w6,
                    Text(
                      'غير نشط',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: !active ? AppColors.textPrimary : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PromoStrip extends StatelessWidget {
  const _PromoStrip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.s8),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.12),
        borderRadius: AppRadius.smAll,
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.bolt_rounded, size: 16, color: AppColors.warning),
          AppSpacing.w8,
          Expanded(
            child: Text(
              context.l10n.plural('captainAvailableOrders', count),
              style: theme.textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}
