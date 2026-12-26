import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import '../../../core/network/bounded_read.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/cook_orders_channel.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/cook_order_detail.dart';
import 'widgets/stable_order_list.dart';
import 'widgets/kitchen_widgets.dart';
import 'widgets/refresh_scope.dart';

/// `/cook` — her kitchen, or the gate until the operator links it.
///
/// This is the primary path the owner asked for: she accepts an order, starts
/// cooking, and when the food is ready she sends it to the captain auction from
/// here. The panel's button calls the same two functions, so the fallback for a
/// kitchen that is not online is not a second code path.
///
/// One screen holds both states on purpose. A cook whose account is not linked
/// yet has exactly one question — "what am I waiting for?" — and sending her to a
/// different route to answer it would mean a screen with nothing else on it.
class CookOrdersScreen extends ConsumerStatefulWidget {
  const CookOrdersScreen({super.key});

  static const String screenKey = 'cook-orders-screen';

  @override
  ConsumerState<CookOrdersScreen> createState() => _CookOrdersScreenState();
}

class _CookOrdersScreenState extends ConsumerState<CookOrdersScreen> {
  /// The order a request is in flight for, so one card shows its spinner and the
  /// others stay readable.
  String? _busyOrderId;

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<CookKitchen>> kitchens =
        ref.watch(myKitchensProvider);

    // The cook side gets the same navigation the customer side has: the shared
    // ServiceScaffold and its drawer. It never had one, which read as a missing
    // menu rather than a gap we shipped.
    return ServiceScaffold(
      serviceId: 'kitchens',
      title: context.l10n.t('cookOrdersTitle'),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('cook-open-menu'),
          tooltip: context.l10n.t('cookMenuTitle'),
          icon: const Icon(Icons.restaurant_menu_rounded),
          onPressed: () => context.push(AppRoutes.cookMenu),
        ),
        IconButton(
          key: const ValueKey<String>('cook-logout'),
          tooltip: context.l10n.t('cookLogout'),
          icon: const Icon(Icons.logout_rounded),
          onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
        ),
      ],
      // Her menu is one tap away and visible from the first screen, because she
      // is the one who decides what she sells. The admin panel is review and
      // delete; this is where a dish is added.
      bottomBar: NavigationBar(
        key: const ValueKey<String>('cook-nav'),
        selectedIndex: 0,
        onDestinationSelected: (int index) {
          if (index == 1) context.push(AppRoutes.cookMenu);
          if (index == 2) context.push(AppRoutes.cookSettings);
        },
        destinations: <NavigationDestination>[
          NavigationDestination(
            icon: const Icon(Icons.receipt_long_rounded),
            label: context.l10n.t('cookOrdersTitle'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.restaurant_menu_rounded),
            label: context.l10n.t('cookMenuTitle'),
          ),
          NavigationDestination(
            key: const ValueKey<String>('cook-nav-settings'),
            icon: const Icon(Icons.settings_outlined),
            label: context.l10n.t('cookSettingsTitle'),
          ),
        ],
      ),
      body: SafeArea(
        child: kitchens.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 104),
          error: (Object error, StackTrace _) => ErrorState(
            message: kitchenErrorText(
              context,
              error is KitchenException ? error.code : 'generic',
            ),
            onRetry: () => ref.invalidate(myKitchensProvider),
          ),
          data: (List<CookKitchen> list) {
            if (list.isEmpty) return const _ActivationGate();
            final CookKitchen kitchen = list.first;
            return Column(
              children: <Widget>[
                _KitchenStrip(kitchen: kitchen),
                _ChannelLine(kitchenId: kitchen.id),
                Expanded(child: _orders(kitchen)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _orders(CookKitchen kitchen) {
    final AsyncValue<List<KitchenOrder>> orders =
        ref.watch(cookOrdersProvider(kitchen.id));
    return orders.when(
      loading: () => const LoadingSkeleton(itemCount: 3, height: 132),
      // Centred, not pinned to the top of the queue's box: «مفيش طلبات لسه» at
      // the top of 600 points of nothing reads as a screen that failed to
      // finish drawing, and a cook who has just opened her kitchen is exactly
      // the person who needs to believe the screen.
      error: (Object error, StackTrace _) => Center(
        child: ErrorState(
          // A read that never answered is not the generic «حصلت مشكلة»: a cook on
          // a slow line is the most likely failure she has, and «مش قادر أجيب
          // المطابخ» would name the wrong noun on her orders.
          message: kitchenErrorText(
            context,
            error is ReadTimedOut
                ? 'orders_timeout'
                : error is KitchenException
                    ? error.code
                    : 'generic',
          ),
          onRetry: () => ref.invalidate(cookOrdersProvider(kitchen.id)),
        ),
      ),
      data: (List<KitchenOrder> list) {
        if (list.isEmpty) {
          return Center(
            child: EmptyState(
              title: context.l10n.t('cookOrdersEmpty'),
              message: context.l10n.t('cookOrdersEmptyHint'),
              icon: Icons.receipt_long_rounded,
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(cookOrdersProvider(kitchen.id)),
          // The rows she can see keep their place when the poll brings a new
          // order: a list that re-orders itself under her finger opens the wrong
          // order. See [StableOrderList].
          child: StableOrderList(
            kitchenId: kitchen.id,
            orders: list,
            itemBuilder: (BuildContext context, KitchenOrder order) =>
                _CookOrderCard(
              order: order,
              busy: _busyOrderId == order.id,
              onStatus: (String status) => _setStatus(kitchen, order, status),
              onDispatch: () => _dispatch(kitchen, order),
              onOpen: () => showCookOrderDetail(context, order),
              onReport: () => _reportFailure(kitchen, order),
            ),
          ),
        );
      },
    );
  }

  /// Puts the order's money on hold and says so. Nothing is decided here and
  /// nothing moves: an admin names the cause before the money does anything.
  Future<void> _reportFailure(CookKitchen kitchen, KitchenOrder order) async {
    setState(() => _busyOrderId = order.id);
    try {
      await ref.read(kitchenRepositoryProvider).reportOrderFailure(order.id);
      if (!mounted) return;
      showAppSnack(context, context.l10n.t('kitchenReportSent'));
      ref.invalidate(cookOrdersProvider(kitchen.id));
    } catch (_) {
      if (mounted) {
        showAppSnack(context, context.l10n.t('kitchenReportFailed'), error: true);
      }
    } finally {
      if (mounted) setState(() => _busyOrderId = null);
    }
  }

  Future<void> _setStatus(
      CookKitchen kitchen, KitchenOrder order, String status) async {
    if (_busyOrderId != null) return;
    setState(() => _busyOrderId = order.id);
    final ProviderContainer refresh = refreshScope(context);
    try {
      await ref
          .read(kitchenRepositoryProvider)
          .setOrderStatus(order.id, status);
      refresh.invalidate(cookOrdersProvider(kitchen.id));
    } on KitchenException catch (error) {
      // `mounted` is the guard: the screen may be gone when the answer lands.
      if (mounted) _say(kitchenErrorText(context, error.code));
    } catch (_) {
      if (mounted) _say(kitchenErrorText(context, 'offline'));
    } finally {
      if (mounted) setState(() => _busyOrderId = null);
    }
  }

  Future<void> _dispatch(CookKitchen kitchen, KitchenOrder order) async {
    if (_busyOrderId != null) return;
    setState(() => _busyOrderId = order.id);
    final ProviderContainer refresh = refreshScope(context);
    try {
      await ref.read(kitchenRepositoryProvider).dispatchOrder(order.id);
      refresh.invalidate(cookOrdersProvider(kitchen.id));
    } on KitchenException catch (error) {
      // `mounted` is the guard: the screen may be gone when the answer lands.
      if (mounted) _say(kitchenErrorText(context, error.code));
    } catch (_) {
      if (mounted) _say(kitchenErrorText(context, 'offline'));
    } finally {
      if (mounted) setState(() => _busyOrderId = null);
    }
  }

  /// A refusal is a sentence she can act on, so it is said out loud and the list
  /// is refreshed: the order may have moved on another device.
  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Whether her list is live or refreshing every 25 seconds.
///
/// It is on screen in production, not only in debug, because she is the one who
/// needs to know her screen is lagging: a channel that dropped silently looks
/// exactly like a kitchen where nobody ordered.
class _ChannelLine extends ConsumerWidget {
  const _ChannelLine({required this.kitchenId});

  final String kitchenId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CookChannelState state =
        ref.watch(cookOrdersChannelProvider(kitchenId));
    final bool live = state == CookChannelState.live;
    return Container(
      key: const ValueKey<String>('cook-channel-line'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s16,
        vertical: AppSpacing.s6,
      ),
      color: live ? AppColors.successBg : AppColors.warningBg,
      child: Row(
        children: <Widget>[
          Icon(
            live ? Icons.bolt_rounded : Icons.sync_rounded,
            size: 14,
            color: live ? AppColors.success : AppColors.warning,
          ),
          AppSpacing.w4,
          Expanded(
            child: Text(
              live
                  ? context.l10n.t('cookChannelLive')
                  : context.l10n.t('cookChannelPolling', <String, Object?>{
                      'n': Numbers.number(
                        CookOrdersChannelController.pollInterval.inSeconds,
                      ),
                    }),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Her kitchen's name and whether she is taking orders today.
class _KitchenStrip extends StatelessWidget {
  const _KitchenStrip({required this.kitchen});

  final CookKitchen kitchen;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16, vertical: AppSpacing.s12),
      color: AppColors.primarySoft,
      child: Row(
        children: <Widget>[
          Icon(Icons.soup_kitchen_rounded,
              color: AppColors.primaryDark, size: 20),
          AppSpacing.w8,
          Expanded(
            child: Text(
              kitchen.name,
              key: const ValueKey<String>('cook-kitchen-name'),
              style: AppTextStyles.h3(AppColors.textPrimary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            context.l10n.t(kitchen.isOpen
                ? 'cookKitchenOpenToday'
                : 'cookKitchenClosedToday'),
            style: AppTextStyles.caption11(
              kitchen.isOpen ? AppColors.success : AppColors.danger,
            ),
          ),
        ],
      ),
    );
  }
}

/// The way out of every gate state. One widget rather than the same `TextButton`
/// written twice: the design guard counts hand-written buttons per file, and the
/// second copy was the count that failed it — correctly, because two copies of one
/// control drift.
class _SignOutButton extends ConsumerWidget {
  const _SignOutButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TextButton(
      key: const ValueKey<String>('cook-gate-logout'),
      onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
      child: Text(context.l10n.t('cookLogout')),
    );
  }
}

/// The gate: she has an account and a cook role, but no kitchen is linked to it
/// yet. It says what is happening and offers the one way out.
class _ActivationGate extends ConsumerWidget {
  const _ActivationGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final KitchenOwnerState? state =
        ref.watch(kitchenOwnerStatusProvider).valueOrNull?.state;
    // Three different women reach this screen and only one of them is waiting:
    // one has never applied, one is under review, and one is approved with her
    // account not linked yet. Telling the first «بنراجع طلبك» is a sentence about
    // a request she never made, and it hides the form she needs.
    final bool neverApplied = state == KitchenOwnerState.none;
    if (neverApplied) {
      return Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EmptyState(
                key: const ValueKey<String>('cook-never-applied'),
                title: context.l10n.t('cookNeverAppliedTitle'),
                message: context.l10n.t('cookNeverAppliedBody'),
                icon: Icons.soup_kitchen_rounded,
              ),
              AppSpacing.h12,
              PrimaryButton(
                key: const ValueKey<String>('cook-apply-cta'),
                label: context.l10n.t('cookApplyCta'),
                onPressed: () => context.push(AppRoutes.kitchensApply),
              ),
              const _SignOutButton(),
            ],
          ),
        ),
      );
    }
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // «حسابك لسه مش متفعّل» is the truth for an applicant still
            // waiting. For a woman whose kitchen was approved but whose
            // account the operator has not linked yet, it is the wrong
            // sentence — her kitchen exists, so say that instead.
            EmptyState(
              key: const ValueKey<String>('cook-activation-gate'),
              title: context.l10n.t(
                  ref.watch(kitchenOwnerStatusProvider).valueOrNull?.state ==
                          KitchenOwnerState.approved
                      ? 'kitchenApprovedUnlinkedTitle'
                      : 'cookPendingTitle'),
              message: context.l10n.t(
                  ref.watch(kitchenOwnerStatusProvider).valueOrNull?.state ==
                          KitchenOwnerState.approved
                      ? 'kitchenApprovedUnlinkedBody'
                      : 'cookPendingBody'),
              icon: Icons.hourglass_top_rounded,
            ),
            const _SignOutButton(),
          ],
        ),
      ),
    );
  }
}

/// One order, with exactly the actions its state allows.
///
/// The buttons are the transition table from `set_kitchen_order_status` in
/// screen form: accept or reject a new order, start cooking, and — when the food
/// is ready — send it to the captains. Anything else is text, because a button
/// the database will refuse is worse than no button.
class _CookOrderCard extends StatelessWidget {
  const _CookOrderCard({
    required this.order,
    required this.busy,
    required this.onStatus,
    required this.onDispatch,
    required this.onOpen,
    required this.onReport,
  });

  final KitchenOrder order;
  final bool busy;
  final ValueChanged<String> onStatus;
  final VoidCallback onDispatch;

  /// Tapping the card opens the order. It did nothing before, which read as a
  /// card that had more to say and no way to say it.
  final VoidCallback onOpen;

  /// Reports a problem with a closed order. It only creates the hold: the money
  /// does not move until an admin names the cause (20270355), and this card
  /// never decides one.
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    // The order's own reference, the number she reads to the captain. A slice
    // of the uuid is a developer's identifier, and it printed «طلب رقم order-»
    // the first time an id was not a uuid. Null on an order written before the
    // column existed, and then the card shows the time alone.
    final String? number = order.reference?.trim();
    return Container(
      key: ValueKey<String>('cook-order-${order.id}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.lgAll,
        border: Border.all(color: AppColors.border),
      ),
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      // With no reference the line is the kitchen's own words, not a
                      // fragment of an id dressed up as an order number.
                      // With no reference the line still has to tell two orders
                      // apart, so it carries the time: «طلب · 09:47» rather than
                      // «طلب جديد» twice, which makes a cook re-read both cards.
                      number == null || number.isEmpty
                          ? context.l10n.t(
                              'cookOrderNoNumberAt',
                              <String, Object?>{
                                'time': order.createdAt == null
                                    ? ''
                                    : _time(order.createdAt!),
                              },
                            )
                          : context.l10n.t('cookOrderNumber',
                              <String, Object?>{'number': number}),
                      style: AppTextStyles.h4(AppColors.textPrimary),
                    ),
                  ),
                  KitchenOrderStatusChip(status: order.status),
                  // A chevron, because a card that opens something should look like
                  // it does. It points the way the reader's eye travels.
                  Icon(Icons.chevron_left_rounded,
                      size: 18, color: AppColors.textSecondary),
                ],
              ),
              // The time is on the title when there is no reference to put
              // there; printing it twice on one card is noise.
              if (order.createdAt != null &&
                  number != null &&
                  number.isNotEmpty) ...<Widget>[
                AppSpacing.h4,
                Text(
                  _time(order.createdAt!),
                  textDirection: TextDirection.ltr,
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
              AppSpacing.h12,
              for (final KitchenOrderItem item in order.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.s4),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '${item.qty}×',
                        style: AppTextStyles.body13(AppColors.textSecondary),
                      ),
                      AppSpacing.w8,
                      Expanded(
                        child: Text(
                          item.name,
                          style: AppTextStyles.body13(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(kitchenMoney(item.unitPrice * item.qty),
                          style: AppTextStyles.body13()),
                    ],
                  ),
                ),
              if ((order.notes ?? '').trim().isNotEmpty) ...<Widget>[
                AppSpacing.h8,
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.s8),
                  decoration: BoxDecoration(
                    color: AppColors.warningBg,
                    borderRadius: AppRadius.smAll,
                  ),
                  child: Text(
                    context.l10n.t('cookOrderNotes',
                        <String, Object?>{'notes': order.notes!.trim()}),
                    style: AppTextStyles.caption11(),
                  ),
                ),
              ],
              AppSpacing.h12,
              Row(
                children: <Widget>[
                  Text(context.l10n.t('kitchenTotal'),
                      style: AppTextStyles.body13(AppColors.textSecondary)),
                  AppSpacing.w8,
                  Text(kitchenMoney(order.total),
                      style: AppTextStyles.h4(AppColors.primaryDark)),
                ],
              ),
              ..._actions(context),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _actions(BuildContext context) {
    final List<Widget> buttons = <Widget>[];
    switch (order.status) {
      case KitchenOrderStatus.pending:
        buttons.add(
            _button(context, 'cookOrderAccept', () => onStatus('accepted')));
        buttons.add(_button(
            context, 'cookOrderReject', () => onStatus('rejected'),
            primary: false));
      case KitchenOrderStatus.accepted:
        buttons.add(_button(
            context, 'cookOrderStartCooking', () => onStatus('preparing')));
      case KitchenOrderStatus.preparing:
        buttons.add(_button(context, 'cookOrderReadyDispatch', onDispatch));
      case KitchenOrderStatus.dispatching:
        buttons.add(_note(context, 'cookOrderDispatching'));
      case KitchenOrderStatus.dispatchStalled:
        buttons.add(_note(context, 'cookOrderStalled'));
      case KitchenOrderStatus.onTheWay:
      case KitchenOrderStatus.delivered:
      case KitchenOrderStatus.cancelled:
      case KitchenOrderStatus.rejected:
        // Closed: the only thing left is the money, and the cause that moves it
        // is the admin's. The card reads the settlement row and shows the same
        // sentence the customer's card shows, from the same place.
        if (order.faultHeld) {
          buttons.add(_note(context, 'kitchenFaultHeld'));
        } else if (order.faultCause != null && order.faultCause != 'undecided') {
          buttons.add(_note(
            context,
            switch (order.faultCause) {
              'courier' => 'kitchenFaultCourier',
              'kitchen' => 'kitchenFaultKitchen',
              'customer' => 'kitchenFaultCustomer',
              _ => 'kitchenFaultNone',
            },
          ));
        } else if (order.status.isClosed) {
          buttons.add(
              _button(context, 'kitchenReportProblem', onReport, primary: false));
        }
        break;
    }
    if (buttons.isEmpty) return const <Widget>[];
    return <Widget>[
      AppSpacing.h12,
      Wrap(spacing: AppSpacing.s8, runSpacing: AppSpacing.s8, children: buttons)
    ];
  }

  Widget _button(BuildContext context, String key, VoidCallback onPressed,
      {bool primary = true}) {
    final String label = context.l10n.t(key);
    return SizedBox(
      height: 44,
      child: primary
          ? FilledButton(
              onPressed: busy ? null : onPressed,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.secondary,
                foregroundColor: Colors.white,
                shape:
                    const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
              ),
              child: busy
                  ? const _Spinner()
                  : Text(label, style: AppTextStyles.h4(Colors.white)),
            )
          : OutlinedButton(
              onPressed: busy ? null : onPressed,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
                side:
                    BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
                shape:
                    const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
              ),
              child: Text(label, style: AppTextStyles.h4(AppColors.danger)),
            ),
    );
  }

  Widget _note(BuildContext context, String key) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.s4),
        child: Text(
          context.l10n.t(key),
          style: AppTextStyles.body13(AppColors.textSecondary),
        ),
      );

  /// Western digits, 24-hour clock. `formatTimeOfDay` under an Arabic locale
  /// returns Arabic-Indic digits and, inside an RTL paragraph, a colon that
  /// renders as punctuation soup; a time is a number and reads left to right.
  static String _time(DateTime at) {
    final DateTime local = at.toLocal();
    final String hour = local.hour.toString().padLeft(2, '0');
    final String minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
        height: 18,
        width: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
      );
}
