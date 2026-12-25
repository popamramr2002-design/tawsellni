import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/state_views.dart';
import '../../grocery/presentation/widgets/grocery_widgets.dart';
import '../../../core/utils/formatters.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_receipt.dart';
import 'widgets/kitchen_widgets.dart';

/// `/kitchens/order/:id` — one live order.
///
/// The status is the kitchen's answer, streamed from `kitchen_orders` when
/// realtime is on and polled otherwise; the screen never invents a step.
Widget _headerLine(BuildContext context, String labelKey, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t(labelKey),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.w8,
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppTextStyles.body13(),
            ),
          ),
        ],
      ),
    );

class KitchenOrderScreen extends ConsumerWidget {
  const KitchenOrderScreen({super.key, required this.orderId});

  final String orderId;

  static const String screenKey = 'kitchen-order-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<KitchenOrder?> async = ref.watch(kitchenOrderProvider(orderId));
    // The order carries the kitchen's id, not its name: the name lives on the
    // kitchen row and can change after the order, which is right — the receipt
    // names the kitchen the customer actually ordered from.
    final String kitchenName = ref
            .watch(kitchenProvider(async.valueOrNull?.kitchenId ?? ''))
            .valueOrNull
            ?.name ??
        '';

    return Scaffold(
      key: const ValueKey<String>(KitchenOrderScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.l10n.t('kitchenOrderTitle')),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 90),
          error: (Object error, _) => Padding(
            padding: AppSpacing.page,
            child: ErrorState(
              message: kitchenErrorText(
                context,
                error is KitchenException ? error.code : 'generic',
              ),
              onRetry: () => ref.invalidate(kitchenOrderProvider(orderId)),
            ),
          ),
          data: (KitchenOrder? order) {
            if (order == null) {
              return Padding(
                padding: AppSpacing.page,
                child: EmptyState(
                  title: context.l10n.t('kitchenOrderNotFound'),
                  message: context.l10n.t('kitchenListEmptyHint'),
                  icon: Icons.receipt_long_outlined,
                  actionLabel: context.l10n.t('kitchenBackToKitchens'),
                  onAction: () => GoRouter.of(context).go(AppRoutes.kitchens),
                ),
              );
            }
            return ListView(
              padding: AppSpacing.page,
              children: <Widget>[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        context.l10n.t(order.status.labelKey),
                        key: const ValueKey<String>('kitchen-order-status'),
                        style: AppTextStyles.h2(AppColors.primary),
                      ),
                    ],
                  ),
                ),
                AppSpacing.h12,
                // The conversation with the cook and the courier, on the order
                // the customer is already looking at. The button is always
                // here, not only while the order is live: a delivered order
                // keeps its conversation, and the chat screen says it is
                // read-only rather than the entry point disappearing.
                SecondaryButton(
                  key: const ValueKey<String>('kitchen-order-chat'),
                  label: context.l10n.t('orderChatOpen'),
                  icon: Icons.forum_rounded,
                  onPressed: () => context.push(AppRoutes.orderChat('kitchen', order.id)),
                ),
                AppSpacing.h12,
                // A receipt has to say which kitchen, when, and where. Without
                // those three it cannot settle an argument, which is the only
                // thing a receipt is for.
                //
                // The order number is deliberately absent: `kitchen_orders.id`
                // is a UUID and there is no readable `reference` in this
                // database yet. Printing the UUID's first segment looked like a
                // number and was not one; the slot stays empty until the column
                // is live.
                AppCard(
                  key: const ValueKey<String>('kitchen-receipt-header'),
                  child: Column(
                    children: <Widget>[
                      _headerLine(
                        context,
                        'kitchenReceiptWhen',
                        order.createdAt == null ? '—' : Dates.full(order.createdAt!),
                      ),
                      _headerLine(
                        context,
                        'kitchenReceiptKitchen',
                        kitchenName,
                      ),
                      _headerLine(
                        context,
                        'kitchenReceiptAddress',
                        order.address.details.trim().isEmpty
                            ? order.address.label
                            : '${order.address.label} — ${order.address.details}',
                      ),
                    ],
                  ),
                ),
                AppSpacing.h12,
                AppCard(
                  child: Column(
                    children: <Widget>[
                      // The receipt table replaces the name × qty rows: the
                      // unit and the price per line are on the order, frozen
                      // when it was placed, so the receipt can print what the
                      // kitchen said then rather than what the dish says now.
                      KitchenReceiptTable.fromOrder(order.items),
                      AppSpacing.h12,
                      const Divider(height: AppSpacing.s24),
                      GrocerySummaryRow(
                        label: context.l10n.t('kitchenSubtotal'),
                        value: kitchenMoney(order.subtotal),
                        valueKey: 'kitchen-order-subtotal',
                      ),
                      GrocerySummaryRow(
                        label: context.l10n.t('kitchenDeliveryFee'),
                        value: kitchenMoney(order.deliveryFee),
                        valueKey: 'kitchen-order-delivery',
                      ),
                      if (order.serviceFee > 0)
                        GrocerySummaryRow(
                          label: context.l10n.t('kitchenServiceFee'),
                          value: kitchenMoney(order.serviceFee),
                          valueKey: 'kitchen-order-service',
                        ),
                      if (order.discount > 0)
                        GrocerySummaryRow(
                          label: context.l10n.t('kitchenDiscount'),
                          value: '- ${kitchenMoney(order.discount)}',
                          valueKey: 'kitchen-order-discount',
                          negative: true,
                        ),
                      GrocerySummaryRow(
                        label: context.l10n.t('kitchenTotal'),
                        value: kitchenMoney(order.total),
                        valueKey: 'kitchen-order-total',
                        highlight: true,
                      ),
                    ],
                  ),
                ),
                AppSpacing.h12,
                // طريقة الدفع always; المدفوع and المتبقي when the order carries
                // them. A database without the partial-payment columns shows the
                // method alone rather than an invented paid amount.
                KitchenPaymentBlock(method: order.paymentMethod),
                AppSpacing.h24,
                PrimaryButton(
                  key: const ValueKey<String>('kitchen-order-back'),
                  label: context.l10n.t('kitchenBackToKitchens'),
                  icon: Icons.restaurant_menu_rounded,
                  onPressed: () => GoRouter.of(context).go(AppRoutes.kitchens),
                ),
                AppSpacing.h32,
              ],
            );
          },
        ),
      ),
    );
  }
}
