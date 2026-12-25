import '../../../core/l10n/locale_controller.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/captain_models.dart';
import 'providers/captain_providers.dart';
import '../../wallet/presentation/wallet_screen.dart';
import 'screens/captain_trips_history_screen.dart';
import 'widgets/go_online_gate.dart';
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
  ConsumerState<CaptainDashboardScreen> createState() =>
      _CaptainDashboardScreenState();
}

class _CaptainDashboardScreenState
    extends ConsumerState<CaptainDashboardScreen> {
  bool _toggling = false;
  int _tab = 0;
  DateTime _lastCheck = DateTime.now();

  /// Why the switch refused, in the server's own words. Shown once, next to
  /// the control that caused it, and cleared on the next attempt.
  GoOnlineRefusal? _blockedReason;

  /// Hides one request from this captain's board. The rider and every other
  /// captain still see it, so nothing here cancels work.
  Future<void> _hide(RideRequest request) async {
    try {
      await ref.read(captainRepositoryProvider).dismissRequest(request.id);
      if (!mounted) return;
      ref.invalidate(nearbyRequestsProvider);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  /// A complaint goes to the admin attached to the request; the request stays
  /// live. The reason is his words, not a menu of ours.
  Future<void> _complain(RideRequest request) async {
    final String? reason = await showDialog<String>(
      context: context,
      builder: (BuildContext dialog) => _ComplaintDialog(request: request),
    );
    if (reason == null || reason.trim().isEmpty) return;
    try {
      await ref.read(captainRepositoryProvider).complainAboutRequest(request.id, reason.trim());
      if (mounted) showAppSnack(context, 'تم إرسال الشكوى للإدارة');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  Future<void> _toggle(bool value) async {
    setState(() => _toggling = true);
    try {
      if (value) {
        // Papers, vehicle, position and the wallet floor are all checked before
        // the switch moves, and each refusal says which one it is and where to
        // fix it. The server still refuses too; this is the half that speaks.
        final GoOnlineRefusal? refusal = await captainGoOnlineRefusal(context, ref);
        if (!mounted) return;
        if (refusal != null) {
          setState(() => _blockedReason = refusal.hasWords ? refusal : null);
          if (refusal.hasWords) showAppSnack(context, refusal.reason, error: true);
          return;
        }
      }
      await ref.read(captainAvailabilityProvider.notifier).toggle(value);
      ref.invalidate(captainProfileProvider);
      if (mounted) setState(() => _blockedReason = null);
    } catch (error) {
      if (mounted) setState(() => _blockedReason = GoOnlineRefusal(AppErrors.message(error)));
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<CaptainProfile> profile =
        ref.watch(captainProfileProvider);
    // The feed is a stream now (DEBT-022): no timer lives in this screen. Every
    // successful frame is the moment the list was last confirmed fresh.
    ref.listen<AsyncValue<List<RideRequest>>>(nearbyRequestsProvider, (_, __) {
      if (!mounted) return;
      setState(() => _lastCheck = DateTime.now());
    });
    final AsyncValue<List<RideRequest>> nearby =
        ref.watch(nearbyRequestsProvider);
    final bool active =
        ref.watch(captainAvailabilityProvider).valueOrNull ?? false;
    final CaptainProfile? me = profile.valueOrNull;
    final bool hasVerifiedVehicle = (me?.vehicle?.verified ?? false) ||
        (me?.vehicles.any((VehicleInfo v) => v.verified) ?? false);
    final GoOnlineRefusal? refusal = _blockedReason ??
        (hasVerifiedVehicle
            ? null
            : GoOnlineRefusal(
                context.l10n.t('captainDashboardNoVehicleReason'),
                actionLabel: 'بيانات المركبة',
                route: AppRoutes.captainVehicle,
              ));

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
      // In the Scaffold's bottom slot, not stacked at the end of the body: the
      // body then gets the bar's height as a real inset and no list ends up
      // under it.
      bottomBar: NavigationBar(
    key: const ValueKey<String>('dashboard-tabs'),
    selectedIndex: _tab,
    onDestinationSelected: (int index) => setState(() => _tab = index),
    destinations: const <NavigationDestination>[
      NavigationDestination(
        key: ValueKey<String>('dashboard-tab-orders'),
        icon: Icon(Icons.list_alt_rounded),
        label: 'الطلبات',
      ),
      NavigationDestination(
        key: ValueKey<String>('dashboard-tab-trips'),
        icon: Icon(Icons.route_rounded),
        label: 'مشاويري',
      ),
      NavigationDestination(
        key: ValueKey<String>('dashboard-tab-wallet'),
        icon: Icon(Icons.account_balance_wallet_outlined),
        label: 'المحفظة',
      ),
    ],
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
              child: Column(
                children: <Widget>[
              // A thin bar, not a card: the state, a dot, and the tap is the
              // action. Nothing in the middle of the screen but orders.
              Material(
                key: const ValueKey<String>('dashboard-availability'),
                color: active
                    ? AppColors.accent.withValues(alpha: 0.12)
                    : AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: InkWell(
                  key: const ValueKey<String>('dashboard-toggle'),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: _toggling ? null : () => _toggle(!active),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: active
                                ? AppColors.accent
                                : AppColors.textSecondary,
                          ),
                        ),
                        AppSpacing.w8,
                        Text(
                          active
                              ? context.l10n.t('captainDashboardOnline')
                              : context.l10n.t('captainDashboardOffline'),
                          key: const ValueKey<String>('dashboard-availability-state'),
                          style: theme.textTheme.titleSmall,
                        ),
                        const Spacer(),
                        if (_toggling)
                          const SizedBox(
                            height: 14,
                            width: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              // The reason he cannot go online, said once, in its own words,
              // with the one button that fixes it.
              if (!active && refusal != null) ...<Widget>[
                AppSpacing.h8,
                AppCard(
                  key: const ValueKey<String>('dashboard-availability-reason'),
                  color: AppColors.warningBg,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(Icons.info_outline_rounded,
                              size: 18, color: AppColors.warning),
                          AppSpacing.w8,
                          Expanded(
                            child: Text(refusal.reason,
                                style: theme.textTheme.labelSmall),
                          ),
                        ],
                      ),
                      if (refusal.actionLabel != null && refusal.route != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            key: const ValueKey<String>('dashboard-availability-fix'),
                            onPressed: () => context.push(refusal.route!),
                            child: Text(refusal.actionLabel!),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
                ],
              ),
            ),
            Expanded(
              // Built one at a time on purpose: a tab that is not open must not
              // run its queries, and an unselected tab that throws would take
              // the whole screen down with it.
              child: switch (_tab) {
                1 => const CaptainTripsHistoryBody(),
                2 => const WalletBody(captainView: true),
                _ => _ordersTab(nearby),
              },
            ),
          ],
        ),
      ),
    );
  }

  /// The orders tab: the nearby feed, and nothing else.
  Widget _ordersTab(AsyncValue<List<RideRequest>> nearby) {
    final ThemeData theme = Theme.of(context);
    final bool active = ref.watch(captainAvailabilityProvider).valueOrNull ?? false;
    final CaptainProfile? me = ref.watch(captainProfileProvider).valueOrNull;
    final bool hasVerifiedVehicle = (me?.vehicle?.verified ?? false) ||
        (me?.vehicles.any((VehicleInfo v) => v.verified) ?? false);
    return RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(nearbyRequestsProvider);
          ref.invalidate(captainProfileProvider);
          await ref.read(nearbyRequestsProvider.future);
        },
        child: ListView(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.md, AppSpacing.md, 32),
            children: <Widget>[
              AppSpacing.h16,
              SectionHeader(
                title: 'طلبات قريبة',
                subtitle:
                    'تحديث تلقائي كل ${CaptainDashboardScreen.pollInterval.inSeconds} ثانية',
                actionLabel: 'تحديث',
                onAction: () => ref.invalidate(nearbyRequestsProvider),
              ),
              if (!active)
                // Nothing is said here: the card at the top already carries the
                // state and, when it applies, the reason. A second sentence
                // saying the same thing is what he objected to.
                const SizedBox.shrink()
              else if (!hasVerifiedVehicle)
                StateViews.empty(
                  title: 'أضف مركبة',
                  message:
                      'أضف مركبة أولاً من «بيانات المركبة» ثم انتظر اعتمادها.',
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
                        message:
                            'آخر فحص ${_clock(_lastCheck)} — سنحدّث تلقائيًا.',
                        icon: Icons.explore_off_rounded,
                      );
                    }
                    return Column(
                      children: <Widget>[
                        for (final RideRequest request in requests.take(3))
                          Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: CaptainRequestCard(
                              key: ValueKey<String>(
                                  'dashboard-request-${request.id}'),
                              request: request,
                              // From his live position, never a city centre;
                              // null when the position is unknown and the card
                              // says so instead of inventing a number.
                              distanceFromCaptainKm: (me?.lat != null && me?.lng != null)
                                  ? distanceBetween(
                                      GeoPoint(lat: me!.lat!, lng: me.lng!),
                                      request.pickup,
                                    )
                                  : null,
                              onTap: () => context
                                  .push(AppRoutes.captainRequest(request.id)),
                              onAccept: () => context
                                  .push(AppRoutes.captainRequest(request.id)),
                              // Swipe left, or «إخفاء» after a right swipe: one
                              // function, one meaning, and the server keeps it.
                              onHide: () => _hide(request),
                              onComplaint: () => _complain(request),
                              onShowDetails: () => context
                                  .push(AppRoutes.captainRequest(request.id)),
                            ),
                          ),
                      ],
                    );
                  },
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
    );
  }
}

/// Local HH:mm without `intl` locale data (the dashboard renders before any
/// `initializeDateFormatting` call, and a time label must not crash the screen).
String _clock(DateTime at) =>
    '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';

/// The complaint sheet: his words in a field, sent to the admin attached to the
/// request. It never takes the request off the board, and the dialog says so.
class _ComplaintDialog extends StatefulWidget {
  const _ComplaintDialog({required this.request});

  final RideRequest request;

  @override
  State<_ComplaintDialog> createState() => _ComplaintDialogState();
}

class _ComplaintDialogState extends State<_ComplaintDialog> {
  final TextEditingController _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('شكوى على الطلب'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text('الشكوى تذهب للإدارة مع الطلب، والطلب يظل متاحًا لباقي الكباتن.'),
          AppSpacing.h12,
          TextField(
            key: const ValueKey<String>('complaint-reason'),
            controller: _reason,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: 'اكتب سبب الشكوى'),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey<String>('complaint-send'),
          onPressed: () => Navigator.of(context).pop(_reason.text),
          child: const Text('إرسال'),
        ),
      ],
    );
  }
}
