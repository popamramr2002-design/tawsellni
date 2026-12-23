import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/entities/kitchen_models.dart';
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

/// Everything the kitchen needs to cook and hand over one order.
///
/// The customer's phone number is deliberately absent, and it must stay absent:
/// the captain delivers, so the kitchen needs to know who and where, not how to
/// call. Do not "fix" this by adding a number to the model or to this sheet —
/// the order row does not carry one, `users` is readable only by its own owner,
/// and a kitchen that can ring a customer is a support problem the operator
/// never agreed to staff.
class CookOrderDetailSheet extends StatelessWidget {
  const CookOrderDetailSheet({super.key, required this.order});

  final KitchenOrder order;

  /// The same six characters the card shows, so the sheet and the card she
  /// tapped are recognisably the same order.
  String get _number => order.id.length > 6 ? order.id.substring(0, 6) : order.id;

  /// Who ordered, when the order knows.
  ///
  /// `customer_name` is nullable: it arrived after the table did, so an order
  /// placed before it has no name and none is invented for it. An absent name
  /// is a state, not an edge case: the block is simply not drawn, and the
  /// address below carries who and where on its own. No placeholder, no
  /// «غير معروف».
  String? get _customer {
    final String? name = order.customerName?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  @override
  Widget build(BuildContext context) {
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
                  _stage(context),
                  if (_customer != null) ...<Widget>[
                    AppSpacing.h16,
                    _customerBlock(context),
                  ],
                  AppSpacing.h16,
                  _items(context),
                  AppSpacing.h16,
                  _receipt(context),
                  AppSpacing.h16,
                  _delivery(context),
                  AppSpacing.h16,
                  _placedAt(context),
                  if ((order.notes ?? '').trim().isNotEmpty) ...<Widget>[
                    AppSpacing.h16,
                    _note(context),
                  ],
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

  Widget _customerBlock(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _sectionTitle(context, 'cookOrderCustomer'),
          AppSpacing.h8,
          Text(
            _customer!,
            key: const ValueKey<String>('cook-order-detail-customer'),
            style: AppTextStyles.body13(AppColors.textPrimary),
          ),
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
            padding: const EdgeInsets.only(bottom: AppSpacing.s8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        item.name,
                        style: AppTextStyles.body13(AppColors.textPrimary),
                      ),
                      AppSpacing.h2,
                      Text(
                        // Quantity and the price of one, so she can check the
                        // line against her own menu rather than trust a total.
                        '${item.qty} × ${kitchenMoney(item.unitPrice)}',
                        textDirection: TextDirection.ltr,
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                AppSpacing.w8,
                Text(
                  kitchenMoney(item.total),
                  style: AppTextStyles.h4(AppColors.textPrimary),
                ),
              ],
            ),
          ),
      ],
    );
  }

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
          Text(kitchenMoney(value), style: AppTextStyles.body13(AppColors.textSecondary)),
        ],
      );

  /// Where the food goes. The address is the one the customer chose at
  /// checkout, in their own words: the label if they named it («البيت») and the
  /// text they wrote under it.
  Widget _delivery(BuildContext context) {
    final String label = order.address.label.trim();
    final String details = order.address.details.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _sectionTitle(context, 'cookOrderDetailDelivery'),
        AppSpacing.h8,
        if (label.isEmpty && details.isEmpty)
          Text(
            context.l10n.t('cookOrderDetailNoAddress'),
            key: const ValueKey<String>('cook-order-detail-no-address'),
            style: AppTextStyles.body13(AppColors.textSecondary),
          )
        else ...<Widget>[
          if (label.isNotEmpty) ...<Widget>[
            Text(
              label,
              key: const ValueKey<String>('cook-order-detail-address-label'),
              style: AppTextStyles.h4(AppColors.textPrimary),
            ),
            if (details.isNotEmpty) AppSpacing.h2,
          ],
          if (details.isNotEmpty)
            Text(
              details,
              key: const ValueKey<String>('cook-order-detail-address'),
              style: AppTextStyles.body13(AppColors.textPrimary),
            ),
        ],
      ],
    );
  }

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
              style: AppTextStyles.body13(AppColors.textPrimary),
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
          style: AppTextStyles.body13(AppColors.textPrimary),
        ),
      );

  Widget _sectionTitle(BuildContext context, String key) => Text(
        context.l10n.t(key),
        style: AppTextStyles.h4(AppColors.textPrimary),
      );
}
