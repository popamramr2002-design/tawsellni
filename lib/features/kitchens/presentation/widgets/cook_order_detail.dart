import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/numbers.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/formatters.dart';
import '../../../order_call/presentation/order_call_button.dart';
import '../../../order_chat/domain/order_chat_models.dart';
import '../../../order_chat/presentation/order_chat_screen.dart';
import '../../../support/presentation/support_chat_screen.dart';
import '../../domain/entities/kitchen_models.dart';
import '../../providers/kitchen_providers.dart';
import '../../domain/entities/kitchen_order_roles.dart';
import '../../providers/kitchen_order_roles_providers.dart';
import 'kitchen_widgets.dart';
import '../kitchen_receipt_screen.dart';

/// Opens one order as a sheet over her list.
///
/// A sheet, not a route: the order is already in the list's hand, so the detail
/// is the same row she just tapped and cannot disagree with it, and going back
/// is the same gesture as closing a drawer. A route would have to fetch the
/// order again to be sure it is hers.
Future<void> showCookOrderDetail(BuildContext context, KitchenOrder order) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => CookOrderDetailSheet(order: order),
  );
}

/// Everything the kitchen needs to cook one order and hand it over.
///
/// The customer's half is deliberately absent, and it must stay absent: the
/// captain delivers, so the kitchen needs to know what to cook and who is coming
/// to take it — not who ordered it, where they live or how to ring them. Do not
/// "fix" this by adding a name, an address or a number back: a kitchen that can
/// read a customer's address is a privacy leak with a screen on top, and a
/// kitchen that can ring a customer is a support problem the operator never
/// agreed to staff.
///
/// The captain's half is the other way round. She has to recognise the man at her
/// door, so his name and number are here, with a call button. That read goes
/// through `kitchen_order_handover`, which answers only a member of this kitchen
/// (migration 20270161); until it answers — no connection, no function yet — the
/// block says it cannot see the captain's state rather than showing a state it
/// invented.
class CookOrderDetailSheet extends ConsumerStatefulWidget {
  const CookOrderDetailSheet({super.key, required this.order});

  final KitchenOrder order;

  /// How often the handover is re-read while the sheet is open. The same 25
  /// seconds the order list polls on: she keeps the sheet open exactly while she
  /// is waiting for the captain, and «جاي يستلك» has to become «وصل» under her
  /// eyes, not after she closes and reopens the order.
  static const Duration pollInterval = Duration(seconds: 25);

  @override
  ConsumerState<CookOrderDetailSheet> createState() =>
      _CookOrderDetailSheetState();
}

class _CookOrderDetailSheetState extends ConsumerState<CookOrderDetailSheet> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(CookOrderDetailSheet.pollInterval, (_) {
      if (!mounted) return;
      ref.invalidate(kitchenHandoverProvider(widget.order.id));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  KitchenOrder get order => widget.order;

  /// The same six characters the card shows, so the sheet and the card she
  /// tapped are recognisably the same order.
  /// The order's reference — `K-0008` — or nothing. Never a slice of an id.
  String? get _number => order.reference?.trim();

  @override
  Widget build(BuildContext context) {
    final AsyncValue<KitchenHandover?> handover =
        ref.watch(kitchenHandoverProvider(order.id));

    return Container(
      key: const ValueKey<String>('cook-order-detail'),
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.92),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AppSpacing.h8,
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: AppRadius.pillAll,
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppSpacing.s16,
              AppSpacing.s12,
              AppSpacing.s8,
              0,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        context.l10n.t('cookOrderDetailTitle'),
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                      Text(
                        _number == null || _number!.isEmpty
                            ? context.l10n.t('cookOrderNoNumber')
                            : context.l10n.t('cookOrderNumber',
                                <String, Object?>{'number': _number}),
                        key: const ValueKey<String>('cook-order-detail-title'),
                        style: AppTextStyles.h2(AppColors.textPrimary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('cook-order-detail-close'),
                  tooltip: context.l10n.t('close'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon:
                      Icon(Icons.close_rounded, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppSpacing.s16,
                0,
                AppSpacing.s16,
                AppSpacing.s24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  AppSpacing.h8,
                  _stage(context),
                  AppSpacing.h16,
                  _items(context),
                  if ((order.notes ?? '').trim().isNotEmpty) ...<Widget>[
                    AppSpacing.h16,
                    _note(context),
                  ],
                  AppSpacing.h16,
                  _handover(context, handover.value),
                  AppSpacing.h16,
                  _talk(context),
                  AppSpacing.h16,
                  _receipt(context),
                  AppSpacing.h8,
                  // The receipt as a page she can send or print, not just the
                  // four sums on this card.
                  OutlinedButton.icon(
                    key: const ValueKey<String>('cook-order-receipt-open'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        // The sheet does not carry the kitchen's name; the
                        // receipt prints the order's reference instead of an
                        // empty line.
                        builder: (_) => KitchenReceiptScreen(order: order),
                      ),
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, size: 18),
                    label: Text(context.l10n.t('receiptTitle')),
                  ),
                  AppSpacing.h16,
                  _placedAt(context),
                  _prepTime(context),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The stage is the order's own `status` column, read through the same enum
  /// the card uses, so a state the database grows shows up here without a second
  /// list to keep in step.
  /// A Wrap, not a Row: at 320 wide the label and «في انتظار المطبخ» are three
  /// pixels too wide together, and a chip that clips its own state is worse than
  /// one that drops to the next line.
  Widget _stage(BuildContext context) => Wrap(
        spacing: AppSpacing.s8,
        runSpacing: AppSpacing.s4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            context.l10n.t('cookOrderDetailStage'),
            style: AppTextStyles.body13(AppColors.textSecondary),
          ),
          KitchenOrderStatusChip(status: order.status),
        ],
      );

  Widget _items(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _sectionTitle(context, 'cookOrderDetailItems'),
        AppSpacing.h8,
        for (final KitchenOrderItem item in order.items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s12),
            // The line total sits on the dish's own line, level with its name,
            // and never on the line above it: a number drawn beside «الأصناف»
            // reads as the section's total, which is what it was mistaken for.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // Baselines, not tops. The name is 13 and the total is 18, so
                // aligning their tops lifts the number clear of the line it
                // belongs to — which is exactly how it was read: a price
                // floating between the heading and the dish.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        item.displayName,
                        style: AppTextStyles.body13(),
                      ),
                    ),
                    // From two up. At one it is the number already printed
                    // under the name, and a receipt that says the same price
                    // twice reads as a bug — the rule the cart settled in
                    // `docs/2026-12-24-cart-price-once.md`.
                    if (item.qty > 1) ...<Widget>[
                      AppSpacing.w8,
                      Text(
                        kitchenMoney(item.total),
                        key: ValueKey<String>('cook-order-line-${item.dishId}'),
                        style: AppTextStyles.h4(AppColors.textPrimary),
                      ),
                    ],
                  ],
                ),
                AppSpacing.h2,
                Text(
                  // Quantity and the price of one, so she can check the line
                  // against her own menu rather than trust a total.
                  '${item.qty} × ${kitchenMoney(item.unitPrice)}',
                  textDirection: TextDirection.ltr,
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Who is coming for the food, and when.
  ///
  /// Three different unknowns, three different sentences: the order may not have
  /// been sent to a captain yet, it may be in the auction with nobody on it, or
  /// the server may not have answered at all. Collapsing them into one «مفيش
  /// كابتن» would tell her to keep cooking for an order that is already on its
  /// way, which is the one mistake this block exists to prevent.
  Widget _handover(BuildContext context, KitchenHandover? handover) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _sectionTitle(context, 'cookOrderHandoverTitle'),
        AppSpacing.h8,
        if (handover == null)
          Text(
            context.l10n.t('cookOrderHandoverUnknown'),
            key: const ValueKey<String>('cook-order-handover-unknown'),
            style: AppTextStyles.body13(AppColors.textSecondary),
          )
        else ...<Widget>[
          Text(
            _handoverSentence(context, handover),
            key: const ValueKey<String>('cook-order-handover-state'),
            style: AppTextStyles.body13Strong(AppColors.textPrimary),
          ),
          if ((order.slotLabel ?? '').trim().isNotEmpty) ...<Widget>[
            AppSpacing.h4,
            Text(
              context.l10n.t('cookOrderHandoverSlot',
                  <String, Object?>{'slot': order.slotLabel!.trim()}),
              key: const ValueKey<String>('cook-order-handover-slot'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
          if (handover.stage == KitchenHandoverStage.coming &&
              handover.etaMinutes != null &&
              handover.etaMinutes! > 0) ...<Widget>[
            AppSpacing.h4,
            Text(
              context.l10n.t('cookOrderHandoverEta',
                  <String, Object?>{'minutes': handover.etaMinutes}),
              key: const ValueKey<String>('cook-order-handover-eta'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
          if (handover.stage.hasCaptain) ...<Widget>[
            AppSpacing.h8,
            // The call does not need his number, so a captain with no number
            // recorded is still somebody she can ring. Before this, the missing
            // number took the call button away with it.
            _captainContact(context),
          ],
        ],
      ],
    );
  }

  String _handoverSentence(BuildContext context, KitchenHandover handover) {
    final String? name = handover.name;
    return switch (handover.stage) {
      KitchenHandoverStage.notDispatched =>
        context.l10n.t('kitchenHandover_not_dispatched'),
      KitchenHandoverStage.searching =>
        context.l10n.t('kitchenHandover_searching'),
      KitchenHandoverStage.coming => name == null
          ? context.l10n.t('kitchenHandover_comingNoName')
          : context.l10n
              .t('kitchenHandover_coming', <String, Object?>{'name': name}),
      KitchenHandoverStage.atTheKitchen => name == null
          ? context.l10n.t('kitchenHandover_at_the_kitchenNoName')
          : context.l10n.t('kitchenHandover_at_the_kitchen',
              <String, Object?>{'name': name}),
      KitchenHandoverStage.onTheWay =>
        context.l10n.t('kitchenHandover_on_the_way'),
      KitchenHandoverStage.delivered =>
        context.l10n.t('kitchenHandover_delivered'),
      KitchenHandoverStage.cancelled =>
        context.l10n.t('kitchenHandover_cancelled'),
    };
  }

  /// The two things she needs when something goes wrong with an order: the
  /// conversation on the order itself, and the operator.
  ///
  /// Until now this sheet had neither. A cook whose order went wrong had one
  /// button, and it dialled the captain's real number; the customer had no way
  /// to reach her at all, and the operator was unreachable from the one screen
  /// where the trouble shows up first.
  ///
  /// Pushed as routes over the sheet rather than replacing it: closing the
  /// conversation puts her back on the order she was reading.
  Widget _talk(BuildContext context) => Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey<String>('cook-order-chat'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OrderChatScreen(
                    kind: OrderChatKind.kitchen,
                    orderId: order.id,
                    reference: order.reference,
                  ),
                ),
              ),
              icon: const Icon(Icons.forum_rounded, size: 18),
              label: Text(context.l10n.t('orderChatOpen')),
            ),
          ),
          AppSpacing.w8,
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey<String>('cook-order-support'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SupportChatScreen()),
              ),
              icon: const Icon(Icons.support_agent_rounded, size: 18),
              label: Text(context.l10n.t('orderChatSupport')),
            ),
          ),
        ],
      );

  /// Who is coming for the food, and the one action she needs.
  ///
  /// The call resolves him through the order's parties, not through a number on
  /// this sheet: a number on a screen is handed to everyone who can see the
  /// screen, and he asked for a way to reach the other side without either
  /// number travelling.
  ///
  /// It used to print his number here. A number on a screen is handed to
  /// everyone who can see the screen: screenshotted into a group, read over a
  /// shoulder, copied out by hand. He asked for a way to reach the other side
  /// without either number travelling, so the number is gone and the call is
  /// the only thing left on this row.
  Widget _captainContact(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.s12,
          AppSpacing.s8,
          AppSpacing.s8,
          AppSpacing.s8,
        ),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: AppRadius.mdAll,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                context.l10n.t('contactWithoutNumber'),
                key: const ValueKey<String>('cook-order-handover-phone'),
                style: AppTextStyles.body13Strong(AppColors.textPrimary),
              ),
            ),
            OrderCallButton(
              key: const ValueKey<String>('cook-order-handover-call'),
              kind: OrderChatKind.kitchen,
              orderId: order.id,
              peerRole: OrderChatRole.courier,
              reference: order.reference,
              filled: false,
            ),
          ],
        ),
      );

  /// The server's receipt, line by line, with its total last. Nothing is added
  /// up here: these four numbers are what `place_kitchen_order` wrote.
  Widget _receipt(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: AppRadius.mdAll,
      ),
      child: Column(
        children: <Widget>[
          _moneyRow(context, 'kitchenSubtotal', order.subtotal),
          if (order.deliveryFee > 0) ...<Widget>[
            AppSpacing.h4,
            _moneyRow(context, 'kitchenDeliveryFee', order.deliveryFee),
          ],
          if (order.serviceFee > 0) ...<Widget>[
            AppSpacing.h4,
            _moneyRow(context, 'kitchenServiceFee', order.serviceFee),
          ],
          if (order.discount > 0) ...<Widget>[
            AppSpacing.h4,
            _moneyRow(context, 'kitchenDiscount', order.discount),
          ],
          AppSpacing.h8,
          Divider(height: 1, color: AppColors.border),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  context.l10n.t('kitchenTotal'),
                  style: AppTextStyles.h4(AppColors.textPrimary),
                ),
              ),
              Text(
                kitchenMoney(order.total),
                key: const ValueKey<String>('cook-order-detail-total'),
                style: AppTextStyles.h2(AppColors.primaryDark),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _moneyRow(BuildContext context, String key, double value) => Row(
        children: <Widget>[
          Expanded(
            child: Text(
              context.l10n.t(key),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ),
          Text(kitchenMoney(value),
              style: AppTextStyles.body13(AppColors.textSecondary)),
        ],
      );

  Widget _placedAt(BuildContext context) => Row(
        children: <Widget>[
          Text(
            context.l10n.t('cookOrderDetailPlacedAt'),
            style: AppTextStyles.body13(AppColors.textSecondary),
          ),
          AppSpacing.w8,
          Expanded(
            child: Text(
              order.createdAt == null ? '—' : Dates.full(order.createdAt!),
              key: const ValueKey<String>('cook-order-detail-placed-at'),
              style: AppTextStyles.body13(),
            ),
          ),
        ],
      );

  /// How long the order takes: the longest dish in it, never the sum.
  ///
  /// Computed here from the kitchen's dishes every time it is read, so a cook who
  /// changes one dish's time moves every open order's estimate and there is no
  /// second editable copy of the same duration to fall out of step. When a dish
  /// has no time, the estimate is «غير معروف» rather than a number nobody set.
  Widget _prepTime(BuildContext context) {
    final List<KitchenDish>? dishes =
        ref.watch(kitchenDishesProvider(order.kitchenId)).valueOrNull;
    if (dishes == null) return const SizedBox.shrink();
    final Map<String, int?> minutesById = <String, int?>{
      for (final KitchenDish dish in dishes) dish.id: dish.prepMinutes,
    };
    final int? minutes = orderPrepMinutes(
      order.items.map((KitchenOrderItem item) => minutesById[item.dishId]),
    );
    return Row(
      children: <Widget>[
        Text(
          context.l10n.t('cookOrderPrepTime'),
          style: AppTextStyles.body13(AppColors.textSecondary),
        ),
        AppSpacing.w8,
        Expanded(
          child: Text(
            minutes == null
                ? context.l10n.t('cookOrderPrepUnknown')
                : context.l10n.t('cookOrderPrepMinutes',
                    <String, Object?>{'minutes': Numbers.count(minutes)}),
            key: const ValueKey<String>('cook-order-prep-time'),
            style: AppTextStyles.body13(),
          ),
        ),
      ],
    );
  }

  Widget _note(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.s12),
        decoration: BoxDecoration(
          color: AppColors.warningBg,
          borderRadius: AppRadius.mdAll,
        ),
        child: Text(
          context.l10n.t('cookOrderNotes',
              <String, Object?>{'notes': order.notes!.trim()}),
          key: const ValueKey<String>('cook-order-detail-note'),
          style: AppTextStyles.body13(),
        ),
      );

  Widget _sectionTitle(BuildContext context, String key) => Text(
        context.l10n.t(key),
        style: AppTextStyles.h4(AppColors.textPrimary),
      );
}
