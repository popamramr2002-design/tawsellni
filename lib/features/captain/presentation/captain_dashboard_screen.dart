import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../wallet/domain/entities/wallet_models.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/captain_models.dart';
import 'providers/captain_providers.dart';
import 'widgets/active_vehicle_gate.dart';
import 'widgets/captain_widgets.dart';

/// Captain dashboard: who you are, are you online, what is waiting, and what you
/// earned. Deliberately thin — the detailed list lives on `CaptainHomeScreen`,
/// and no business rule is duplicated here.
class CaptainDashboardScreen extends ConsumerStatefulWidget {
  const CaptainDashboardScreen({super.key});

  static const String screenKey = 'captain-dashboard-screen';

  /// How often the incoming list refreshes when realtime is off. The live path
  /// is now a provider stream (DEBT-022), so this is the fallback cadence.
  static const Duration pollInterval = captainFeedPollInterval;

  @override
  ConsumerState<CaptainDashboardScreen> createState() => _CaptainDashboardScreenState();
}

class _CaptainDashboardScreenState extends ConsumerState<CaptainDashboardScreen> {
  bool _toggling = false;
  DateTime _lastCheck = DateTime.now();

  Future<void> _toggle(bool value) async {
    setState(() => _toggling = true);
    try {
      if (value && !await ensureActiveVehicle(context, ref)) return;
      if (!mounted) return;
      await ref.read(captainAvailabilityProvider.notifier).toggle(value);
      ref.invalidate(captainProfileProvider);
      if (mounted) {
        showAppSnack(context, value ? 'أنت متاح الآن لاستقبال الطلبات' : 'تم إيقاف استقبال الطلبات');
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
    // The feed is a stream now (DEBT-022): no timer lives in this screen. Every
    // successful frame is the moment the list was last confirmed fresh.
    ref.listen<AsyncValue<List<RideRequest>>>(nearbyRequestsProvider, (_, __) {
      if (!mounted) return;
      setState(() => _lastCheck = DateTime.now());
    });
    final AsyncValue<List<RideRequest>> nearby = ref.watch(nearbyRequestsProvider);
    final AsyncValue<WalletSummary> earnings = ref.watch(walletSummaryForProvider(true));
    final bool active = ref.watch(captainAvailabilityProvider).valueOrNull ?? false;
    final CaptainProfile? me = profile.valueOrNull;

    return ServiceScaffold(
      serviceId: 'dashboard',
      isCaptain: true,
      // Part J: the dashboard is a drawer screen like every other captain one, so
      // the six-tab bar is gone and the menu button is the only navigation.
      title: 'لوحة الكابتن',
      screenKey: const ValueKey<String>(CaptainDashboardScreen.screenKey),
      actions: <Widget>[
        IconButton(
          tooltip: 'المحفظة',
          onPressed: () => context.push(AppRoutes.captainWallet),
          icon: const Icon(Icons.account_balance_wallet_rounded),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(nearbyRequestsProvider);
          ref.invalidate(captainProfileProvider);
          await ref.read(nearbyRequestsProvider.future);
        },
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 32),
            children: <Widget>[
              AppCard(
                child: Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: AppColors.primarySoft,
                      child: Text(
                        (me?.name.isNotEmpty ?? false) ? me!.name.characters.first : 'ك',
                        style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
                      ),
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(me?.name ?? 'كابتن', style: theme.textTheme.titleSmall),
                          Text(
                            me?.vehicle?.summary ?? 'بدون مركبة مسجلة',
                            style: theme.textTheme.labelSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    StatusBadge(
                      label: me?.levelName ?? 'مبتدئ',
                      color: AppColors.warning,
                      icon: Icons.workspace_premium_rounded,
                    ),
                  ],
                ),
              ),
              AppSpacing.h12,
              AppCard(
                key: const ValueKey<String>('dashboard-availability'),
                child: Row(
                  children: <Widget>[
                    Icon(
                      active ? Icons.bolt_rounded : Icons.pause_circle_outline_rounded,
                      color: active ? AppColors.accent : AppColors.textSecondary,
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(active ? 'متاح للطلبات' : 'غير متاح', style: theme.textTheme.titleSmall),
                          Text(
                            active
                                ? 'تستقبل طلبات الركاب القريبة منك الآن.'
                                : 'فعّل الاستقبال لتظهر لك الطلبات.',
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      key: const ValueKey<String>('dashboard-toggle'),
                      value: active,
                      onChanged: _toggling ? null : _toggle,
                    ),
                  ],
                ),
              ),
              AppSpacing.h12,
              AppCard(
                key: const ValueKey<String>('dashboard-earnings'),
                color: AppColors.primarySoft,
                borderColor: AppColors.primary.withValues(alpha: 0.2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(Icons.savings_rounded, size: 16, color: AppColors.primaryDark),
                        AppSpacing.w8,
                        Text('أرباح الشهر', style: theme.textTheme.labelSmall),
                        const Spacer(),
                        Text(
                          earnings.valueOrNull == null
                              ? '—'
                              : Money.format(earnings.valueOrNull!.monthEarnings),
                          style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                    AppSpacing.h8,
                    Text(
                      earnings.valueOrNull == null
                          ? 'جارٍ تحميل الأرباح…'
                          : '${earnings.valueOrNull!.monthTrips} رحلة • صافي الرصيد '
                              '${Money.format(earnings.valueOrNull!.balance)}',
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              AppSpacing.h16,
              SectionHeader(
                title: 'طلبات قريبة',
                subtitle: 'تحديث تلقائي كل ${CaptainDashboardScreen.pollInterval.inSeconds} ثانية',
                actionLabel: 'تحديث',
                onAction: () => ref.invalidate(nearbyRequestsProvider),
              ),
              if (!active)
                StateViews.empty(
                  title: 'أنت غير متاح',
                  message: 'فعّل الاستقبال أعلى الشاشة لتظهر الطلبات.',
                  icon: Icons.location_off_rounded,
                )
              else if (!((me?.vehicle?.verified ?? false) ||
                  (me?.vehicles.any((VehicleInfo v) => v.verified) ?? false)))
                StateViews.empty(
                  title: 'أضف مركبة',
                  message: 'أضف مركبة أولاً من «بيانات المركبة» ثم انتظر اعتمادها.',
                  icon: Icons.directions_car_outlined,
                )
              else
                nearby.when(
                  loading: () => const SkeletonList(itemCount: 2, height: 150),
                  error: (Object error, StackTrace stack) => StateViews.error(
                    error: error,
                    onRetry: () => ref.invalidate(nearbyRequestsProvider),
                  ),
                  data: (List<RideRequest> requests) {
                    if (requests.isEmpty) {
                      return StateViews.empty(
                        title: 'لا توجد طلبات الآن',
                        message: 'آخر فحص ${_clock(_lastCheck)} — سنحدّث تلقائيًا.',
                        icon: Icons.explore_off_rounded,
                      );
                    }
                    return Column(
                      children: <Widget>[
                        for (final RideRequest request in requests.take(3))
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: CaptainRequestCard(
                              key: ValueKey<String>('dashboard-request-${request.id}'),
                              request: request,
                              onTap: () => context.push(AppRoutes.captainRequest(request.id)),
                              onAccept: () => context.push(AppRoutes.captainRequest(request.id)),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              AppSpacing.h16,
              const SectionHeader(title: 'اختصارات'),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _Shortcut(
                      keyName: 'dashboard-stats',
                      label: 'إحصائياتي',
                      icon: Icons.insights_rounded,
                      onTap: () => context.push(AppRoutes.captainStats),
                    ),
                  ),
                  AppSpacing.w8,
                  Expanded(
                    child: _Shortcut(
                      keyName: 'dashboard-vehicle',
                      label: 'مركبتي',
                      icon: Icons.directions_car_rounded,
                      onTap: () => context.push(AppRoutes.captainVehicle),
                    ),
                  ),
                  AppSpacing.w8,
                  Expanded(
                    child: _Shortcut(
                      keyName: 'dashboard-withdraw',
                      label: 'سحب',
                      icon: Icons.account_balance_rounded,
                      onTap: () => context.push(AppRoutes.captainWithdraw),
                    ),
                  ),
                ],
              ),
              AppSpacing.h12,
              Text(
                'الوضع الحالي: ${AppConfig.demoMode ? 'بيانات تجريبية' : 'متصل بالخادم'} — '
                'التحديث كل ${CaptainDashboardScreen.pollInterval.inSeconds} ثانية.',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Local HH:mm without `intl` locale data (the dashboard renders before any
/// `initializeDateFormatting` call, and a time label must not crash the screen).
String _clock(DateTime at) =>
    '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.keyName,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String keyName;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: ValueKey<String>(keyName),
      onTap: onTap,
      child: Column(
        children: <Widget>[
          Icon(icon, color: AppColors.primary),
          AppSpacing.h8,
          Text(label, style: theme.textTheme.labelSmall, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
