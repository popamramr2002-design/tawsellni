import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/entities/kitchen_models.dart';
import '../../domain/entities/kitchen_order_roles.dart';
import '../../providers/kitchen_order_roles_providers.dart';
import 'kitchen_widgets.dart';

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
  ConsumerState<CookOrderDetailSheet> createState() => _CookOrderDetailSheetState();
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
  String get _number => order.id.length > 6 ? order.id.substring(0, 6) : order.id;

  @override
  Widget build(BuildContext context) {
    final AsyncValue<KitchenHandover?> handover =
        ref.watch(kitchenHandoverProvider(order.id));

    return Container(
      key: const ValueKey<String>('cook-order-detail'),
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.92),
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
                        context.l10n.t('cookOrderNumber', <String, Object?>{'number': _number}),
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
                  icon: Icon(Icons.close_rounded, color: AppColors.textSecondary),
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
                  // No receipt block: the delivery fee, the service fee and the
                  // order total are the customer's numbers and the platform's,
                  // not hers. The one number she is owed is at the foot of the
                  // items list, and it is the sum of the dishes she is cooking.
                  _placedAt(context),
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
    // A receipt line-item table, not a list: a header row that names the four
    // columns, fixed widths so the columns do not move between rows, a divider
    // under the header, and every figure on the same baseline as its dish name.
    //
    // Four, in the order a person checks an order in: what it is, how many, what
    // one costs, what the line comes to. The line total is not arithmetic done
    // on the screen — it is the same number the customer is charged for that
    // dish, and it is the number she is paid on.
    const double qtyWidth = 40;
    const double priceWidth = 78;
    const double totalWidth = 88;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(context, 'cookOrderDetailItems'),
        AppSpacing.h8,
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                context.l10n.t('cookOrderColumnItem'),
                key: const ValueKey<String>('cook-order-column-item'),
                style: AppTextStyles.caption11Strong(),
              ),
            ),
            SizedBox(
              width: qtyWidth,
              child: Text(
                context.l10n.t('cookOrderColumnQty'),
                key: const ValueKey<String>('cook-order-column-qty'),
                textAlign: TextAlign.center,
                style: AppTextStyles.caption11Strong(),
              ),
            ),
            SizedBox(
              width: priceWidth,
              child: Text(
                context.l10n.t('cookOrderColumnPrice'),
                key: const ValueKey<String>('cook-order-column-price'),
                textAlign: TextAlign.end,
                style: AppTextStyles.caption11Strong(),
              ),
            ),
            SizedBox(
              width: totalWidth,
              child: Text(
                context.l10n.t('cookOrderColumnTotal'),
                key: const ValueKey<String>('cook-order-column-total'),
                textAlign: TextAlign.end,
                style: AppTextStyles.caption11Strong(),
              ),
            ),
          ],
        ),
        const Divider(height: AppSpacing.s16),
        for (final KitchenOrderItem item in order.items) ...<Widget>[
          Row(
            key: ValueKey<String>('cook-order-line-${item.dishId}'),
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body13(),
                ),
              ),
              SizedBox(
                width: qtyWidth,
                child: Text(
                  '${item.qty}',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body13(AppColors.textPrimary),
                ),
              ),
              SizedBox(
                width: priceWidth,
                child: Text(
                  // No forced LTR: the currency is Arabic and belongs on the
                  // side the rest of the app puts it, or one column reads
                  // backwards against every other number on the screen.
                  kitchenMoney(item.unitPrice),
                  key: ValueKey<String>('cook-order-line-price-${item.dishId}'),
                  textAlign: TextAlign.end,
                  style: AppTextStyles.body13(AppColors.textPrimary),
                ),
              ),
              SizedBox(
                width: totalWidth,
                child: Text(
                  kitchenMoney(item.total),
                  key: ValueKey<String>('cook-order-line-total-${item.dishId}'),
                  textAlign: TextAlign.end,
                  style: AppTextStyles.body13Strong(AppColors.textPrimary),
                ),
              ),
            ],
          ),
          const Divider(height: AppSpacing.s12),
        ],
        // The one number she is entitled to: what the food is worth to her.
        // No delivery, no service fee, no order total — those are not hers.
        const Divider(height: AppSpacing.s16),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                context.l10n.t('cookOrderFoodTotal'),
                style: AppTextStyles.body13Strong(),
              ),
            ),
            Text(
              kitchenMoney(
                order.items.fold<double>(0, (double sum, KitchenOrderItem i) => sum + i.total),
              ),
              key: const ValueKey<String>('cook-order-food-total'),
              style: AppTextStyles.h3(AppColors.primaryDark),
            ),
          ],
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
            if (handover.phone == null)
              Text(
                context.l10n.t('cookOrderHandoverNoPhone'),
                key: const ValueKey<String>('cook-order-handover-no-phone'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              )
            else
              _captainNumber(context, handover.phone!),
          ],
        ],
      ],
    );
  }

  String _handoverSentence(BuildContext context, KitchenHandover handover) {
    final String? name = handover.name;
    return switch (handover.stage) {
      KitchenHandoverStage.notDispatched => context.l10n.t('kitchenHandover_not_dispatched'),
      KitchenHandoverStage.searching => context.l10n.t('kitchenHandover_searching'),
      KitchenHandoverStage.coming => name == null
          ? context.l10n.t('kitchenHandover_comingNoName')
          : context.l10n.t('kitchenHandover_coming', <String, Object?>{'name': name}),
      KitchenHandoverStage.atTheKitchen => name == null
          ? context.l10n.t('kitchenHandover_at_the_kitchenNoName')
          : context.l10n.t('kitchenHandover_at_the_kitchen', <String, Object?>{'name': name}),
      KitchenHandoverStage.onTheWay => context.l10n.t('kitchenHandover_on_the_way'),
      KitchenHandoverStage.delivered => context.l10n.t('kitchenHandover_delivered'),
      KitchenHandoverStage.cancelled => context.l10n.t('kitchenHandover_cancelled'),
    };
  }

  /// His number, in Latin digits, with the one action it exists for.
  ///
  /// A number she cannot tap is a number she has to retype with wet hands, so the
  /// call button sits beside it and the number itself stays selectable text.
  Widget _captainNumber(BuildContext context, String phone) => Container(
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
                phone,
                key: const ValueKey<String>('cook-order-handover-phone'),
                textDirection: TextDirection.ltr,
                style: AppTextStyles.body13Strong(AppColors.textPrimary),
              ),
            ),
            TextButton.icon(
              key: const ValueKey<String>('cook-order-handover-call'),
              onPressed: () => _call(phone),
              icon: const Icon(Icons.call_rounded, size: 18),
              label: Text(context.l10n.t('cookOrderHandoverCall')),
            ),
          ],
        ),
      );

  Future<void> _call(String phone) async {
    final Uri uri = Uri(scheme: 'tel', path: phone);
    try {
      await launchUrl(uri);
    } catch (_) {
      // No dialler, or the platform refused. Nothing on this sheet changes: the
      // number is still on screen and still readable.
    }
  }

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
          Text(kitchenMoney(value), style: AppTextStyles.body13(AppColors.textSecondary)),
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

  Widget _note(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.s12),
        decoration: BoxDecoration(
          color: AppColors.warningBg,
          borderRadius: AppRadius.mdAll,
        ),
        child: Text(
          context.l10n.t('cookOrderNotes', <String, Object?>{'notes': order.notes!.trim()}),
          key: const ValueKey<String>('cook-order-detail-note'),
          style: AppTextStyles.body13(),
        ),
      );

  Widget _sectionTitle(BuildContext context, String key) => Text(
        context.l10n.t(key),
        style: AppTextStyles.h4(AppColors.textPrimary),
      );
}
