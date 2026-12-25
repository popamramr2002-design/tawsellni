import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/cook_orders_channel.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/cook_order_detail.dart';
import 'widgets/kitchen_order_lines.dart';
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
    final AsyncValue<List<CookKitchen>> kitchens = ref.watch(myKitchensProvider);

    // The cook side gets the same navigation the customer side has: the shared
    // ServiceScaffold and its drawer. It never had one, which read as a missing
    // menu rather than a gap we shipped.
    return ServiceScaffold(
      serviceId: 'kitchens',
      title: context.l10n.t('cookOrdersTitle'),
      actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('cook-open-hours'),
            tooltip: context.l10n.t('cookHoursTitle'),
            icon: const Icon(Icons.schedule_rounded),
            onPressed: () => context.push(
              '${AppRoutes.cookHours}?kitchen=${kitchens.valueOrNull?.firstOrNull?.id ?? ''}',
            ),
          ),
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
                _WalletDoor(),
                Expanded(child: _orders(kitchen)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _orders(CookKitchen kitchen) {
    final AsyncValue<List<KitchenOrder>> orders = ref.watch(cookOrdersProvider(kitchen.id));
    return orders.when(
      loading: () => const LoadingSkeleton(itemCount: 3, height: 132),
      error: (Object error, StackTrace _) => ErrorState(
        message: kitchenErrorText(context, error is KitchenException ? error.code : 'generic'),
        onRetry: () => ref.invalidate(cookOrdersProvider(kitchen.id)),
      ),
      data: (List<KitchenOrder> list) {
        if (list.isEmpty) {
          return EmptyState(
            title: context.l10n.t('cookOrdersEmpty'),
            message: context.l10n.t('cookOrdersEmptyHint'),
            icon: Icons.receipt_long_rounded,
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
            itemBuilder: (BuildContext context, KitchenOrder order) => _CookOrderCard(
              order: order,
              busy: _busyOrderId == order.id,
              onStatus: (String status) => _setStatus(kitchen, order, status),
              onDispatch: () => _dispatch(kitchen, order),
              onRevise: () => _revise(kitchen, order),
              onOpen: () => showCookOrderDetail(context, order),
            ),
          ),
        );
      },
    );
  }

  Future<void> _setStatus(CookKitchen kitchen, KitchenOrder order, String status) async {
    if (_busyOrderId != null) return;
    setState(() => _busyOrderId = order.id);
    final ProviderContainer refresh = refreshScope(context);
    try {
      await ref.read(kitchenRepositoryProvider).setOrderStatus(order.id, status);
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

  /// «تعديل الوقت» — she moves the promise for one order.
  ///
  /// The dish is untouched: a house full of guests changes tonight, not her menu.
  /// The dialog asks for minutes from now, and when it answers she is told the
  /// clock time the customer was told, so the two of them are never holding
  /// different numbers.
  Future<void> _revise(CookKitchen kitchen, KitchenOrder order) async {
    if (_busyOrderId != null) return;
    final int? minutes = await showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) => _ReadyTimeDialog(
        current: order.readyAt,
      ),
    );
    if (minutes == null || !mounted) return;

    setState(() => _busyOrderId = order.id);
    final ProviderContainer refresh = refreshScope(context);
    try {
      final DateTime? readyAt =
          await ref.read(kitchenRepositoryProvider).reviseReadyTime(order.id, minutes);
      refresh.invalidate(cookOrdersProvider(kitchen.id));
      if (mounted && readyAt != null) {
        _say(context.l10n.t('cookOrderTimeChanged', <String, Object?>{
          'time': kitchenClockTime(readyAt),
        }));
      }
    } on KitchenException catch (error) {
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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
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
    final CookChannelState state = ref.watch(cookOrdersChannelProvider(kitchenId));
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

/// Her kitchen's name, and whether she is taking orders right now.
///
/// Two different closed states, and telling them apart is the whole point: her
/// switch off («مقفول النهارده», she closed early) and her own week saying not
/// yet («مقفول دلوقتي — يفتح بكرة 6:00 م»). Before 20270171 this strip could only
/// see the switch, so a kitchen that was outside its hours looked open to the
/// one person who could have opened it, and no order arrived.
class _KitchenStrip extends StatelessWidget {
  const _KitchenStrip({required this.kitchen});

  final CookKitchen kitchen;

  @override
  Widget build(BuildContext context) {
    // No clock column means the switch alone decides, exactly as before.
    final bool open = kitchen.isOpenNow ?? kitchen.isOpen;
    final DateTime? opensAt = open ? null : kitchen.opensNextAt;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16, vertical: AppSpacing.s12),
      color: AppColors.primarySoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.soup_kitchen_rounded, color: AppColors.primaryDark, size: 20),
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
                context.l10n.t(open ? 'cookKitchenOpenToday' : 'cookKitchenClosedToday'),
                key: const ValueKey<String>('cook-kitchen-state'),
                style: AppTextStyles.caption11(
                  open ? AppColors.success : AppColors.danger,
                ),
              ),
            ],
          ),
          // The time goes on its own line: it is the sentence she acts on, and
          // squeezed beside her kitchen's name it would truncate to a day.
          if (opensAt != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 28, top: 6),
              child: Text(
                '${context.l10n.t('kitchenClosedNow')} — '
                '${kitchenOpeningLabel(opensAt, DateTime.now())}',
                key: const ValueKey<String>('cook-kitchen-opens-next'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ),
          // The other half, in the same place and the same words the customer
          // reads: an open kitchen with no closing time told her nothing about
          // how long she was on the clock.
          if (open && kitchen.closesNextAt != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 28, top: 6),
              child: Text(
                context.l10n.t('kitchenOpenUntil', <String, Object?>{
                  'time': kitchenClosingTime(kitchen.closesNextAt!),
                }),
                key: const ValueKey<String>('cook-kitchen-closes-at'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// The gate: she has an account and a cook role, but no kitchen is linked to it
/// yet. It says what is happening and offers the one way out.
class _ActivationGate extends ConsumerWidget {
  const _ActivationGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
              title: context.l10n.t(ref.watch(kitchenOwnerStatusProvider).valueOrNull?.state ==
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
            TextButton(
              key: const ValueKey<String>('cook-gate-logout'),
              onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
              child: Text(context.l10n.t('cookLogout')),
            ),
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
    this.onRevise,
    required this.onOpen,
  });

  final KitchenOrder order;
  final bool busy;
  final ValueChanged<String> onStatus;
  final VoidCallback onDispatch;

  /// Null when this order cannot be revised: the promise belongs to the kitchen
  /// only until a captain is carrying the food.
  final VoidCallback? onRevise;

  /// Tapping the card opens the order. It did nothing before, which read as a
  /// card that had more to say and no way to say it.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final String number = order.id.length > 6 ? order.id.substring(0, 6) : order.id;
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
                  context.l10n.t('cookOrderNumber', <String, Object?>{'number': number}),
                  style: AppTextStyles.h4(AppColors.textPrimary),
                ),
              ),
              KitchenOrderStatusChip(status: order.status),
              // A chevron, because a card that opens something should look like
              // it does. It points the way the reader's eye travels.
              Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.textSecondary),
            ],
          ),
          if (order.createdAt != null) ...<Widget>[
            AppSpacing.h4,
            Text(
              _time(order.createdAt!),
              textDirection: TextDirection.ltr,
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
          // When she promised it, on the card she scans: the one number that
          // tells her which order is due next, without opening anything.
          if (order.readyAt != null) ...<Widget>[
            AppSpacing.h4,
            Row(
              children: <Widget>[
                Icon(Icons.schedule_rounded, size: 14, color: AppColors.textSecondary),
                AppSpacing.w4,
                Expanded(
                  child: Text(
                    context.l10n.t('kitchenOrderReadyAt', <String, Object?>{
                      'time': kitchenClockTime(order.readyAt!),
                    }),
                    key: ValueKey<String>('cook-order-ready-at-${order.id}'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
                // The one place she can move it, and only where the server allows
                // it: accepted or preparing, before a captain is carrying it.
                if (onRevise != null &&
                    (order.status == KitchenOrderStatus.accepted ||
                        order.status == KitchenOrderStatus.preparing))
                  InkWell(
                    key: ValueKey<String>('cook-order-revise-${order.id}'),
                    onTap: busy ? null : onRevise,
                    borderRadius: AppRadius.smAll,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s4,
                        vertical: AppSpacing.s2,
                      ),
                      child: Text(
                        context.l10n.t('cookOrderEditTime'),
                        style: AppTextStyles.caption11Strong(AppColors.primary),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          AppSpacing.h12,
          // The same table the detail sheet draws, dense: three columns instead
          // of four, because at 320 wide four columns leave fifty points for
          // the dish name. The unit price is one tap away on the sheet.
          KitchenOrderLines(
            items: order.items,
            dense: true,
            prefix: 'cook-order-card',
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
                context.l10n.t('cookOrderNotes', <String, Object?>{'notes': order.notes!.trim()}),
                style: AppTextStyles.caption11(),
              ),
            ),
          ],
          AppSpacing.h12,
          // The food, and only the food. This row used to print `order.total`,
          // which carries the delivery fee and the platform's service fee — two
          // numbers she is not entitled to and is not paid on. The same rule the
          // detail sheet follows, on the card that is read first.
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  context.l10n.t('cookOrderFoodTotal'),
                  style: AppTextStyles.body13(AppColors.textSecondary),
                ),
              ),
              Text(
                kitchenMoney(
                  order.items.fold<double>(
                      0, (double sum, KitchenOrderItem i) => sum + i.total),
                ),
                key: ValueKey<String>('cook-order-card-food-total-${order.id}'),
                style: AppTextStyles.h4(AppColors.primaryDark),
              ),
            ],
          ),
          // What he paid and what is still coming at the door. She is exposed to
          // the difference: settlement credits her on collection, so a half-paid
          // order is a different risk from one paid in full, and she reads it
          // before she cooks rather than after.
          if (order.hasSplit && order.dueAmount! > 0) ...<Widget>[
            AppSpacing.h4,
            Text(
              context.l10n.t('cookOrderPaidPart', <String, Object?>{
                'percent': order.paidPercent,
                'due': kitchenMoney(order.dueAmount!),
              }),
              key: ValueKey<String>('cook-order-card-split-${order.id}'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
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
        buttons.add(_button(context, 'cookOrderAccept', () => onStatus('accepted')));
        buttons.add(_button(context, 'cookOrderReject', () => onStatus('rejected'), primary: false));
      case KitchenOrderStatus.accepted:
        buttons.add(_button(context, 'cookOrderStartCooking', () => onStatus('preparing')));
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
        break;
    }
    if (buttons.isEmpty) return const <Widget>[];
    return <Widget>[AppSpacing.h12, Wrap(spacing: AppSpacing.s8, runSpacing: AppSpacing.s8, children: buttons)];
  }

  Widget _button(BuildContext context, String key, VoidCallback onPressed, {bool primary = true}) {
    final String label = context.l10n.t(key);
    return SizedBox(
      height: 44,
      child: primary
          ? FilledButton(
              onPressed: busy ? null : onPressed,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.secondary,
                foregroundColor: Colors.white,
                shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
              ),
              child: busy ? const _Spinner() : Text(label, style: AppTextStyles.h4(Colors.white)),
            )
          : OutlinedButton(
              onPressed: busy ? null : onPressed,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
                side: BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
                shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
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

/// Her money, one tap from her orders.
///
/// By the collection model the food money reaches her wallet and she withdraws
/// it herself, but her panel had no door to it at all: she could see the orders
/// she was owed for and had nowhere to go and look at what she had earned. The
/// door is deliberately a card and not a figure — the balance belongs on the
/// wallet screen, which reads it once, and a number copied onto this screen
/// would be a second place for it to be wrong.
class _WalletDoor extends StatelessWidget {
  const _WalletDoor();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.s16,
        0,
        AppSpacing.s16,
        AppSpacing.s8,
      ),
      child: AppCard(
        key: const ValueKey<String>('cook-wallet-door'),
        onTap: () => context.push(AppRoutes.wallet),
        child: Row(
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: AppRadius.smAll,
              ),
              child: Icon(
                Icons.account_balance_wallet_rounded,
                size: 18,
                color: AppColors.primary,
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    context.l10n.t('cookWalletDoor'),
                    style: AppTextStyles.body13Strong(AppColors.textPrimary),
                  ),
                  AppSpacing.h2,
                  Text(
                    context.l10n.t('cookWalletDoorHint'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_left_rounded,
              size: 20,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// «تعديل الوقت» — how long the order needs from now.
///
/// Minutes from now, not a clock time: she knows the food, not the arithmetic,
/// and the server turns it into the instant. The field starts at what is left of
/// the current promise so a small correction is one tap.
class _ReadyTimeDialog extends StatefulWidget {
  const _ReadyTimeDialog({this.current});

  final DateTime? current;

  @override
  State<_ReadyTimeDialog> createState() => _ReadyTimeDialogState();
}

class _ReadyTimeDialogState extends State<_ReadyTimeDialog> {
  late final TextEditingController _minutes;
  String? _error;

  @override
  void initState() {
    super.initState();
    final int left = widget.current == null
        ? 30
        : widget.current!.difference(DateTime.now()).inMinutes;
    _minutes = TextEditingController(text: '${left < 1 ? 1 : left}');
  }

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  void _save() {
    final int? value = int.tryParse(_minutes.text.trim());
    if (value == null || value < 1 || value > 240) {
      setState(() => _error = context.l10n.t('kitchenError_invalid_prep_minutes'));
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.t('cookOrderEditTimeTitle')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppTextField(
            fieldKey: const ValueKey<String>('cook-order-edit-time-field'),
            controller: _minutes,
            label: context.l10n.t('cookOrderEditTimeLabel'),
            keyboardType: TextInputType.number,
          ),
          if (_error != null) ...<Widget>[
            AppSpacing.h8,
            Text(_error!, style: AppTextStyles.caption11(AppColors.danger)),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.t('cancel')),
        ),
        TextButton(
          key: const ValueKey<String>('cook-order-edit-time-save'),
          onPressed: _save,
          child: Text(context.l10n.t('save')),
        ),
      ],
    );
  }
}
