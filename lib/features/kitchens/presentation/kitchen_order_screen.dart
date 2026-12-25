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
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_widgets.dart';

/// `/kitchens/order/:id` — one live order.
///
/// The status is the kitchen's answer, streamed from `kitchen_orders` when
/// realtime is on and polled otherwise; the screen never invents a step.
class KitchenOrderScreen extends ConsumerWidget {
  const KitchenOrderScreen({super.key, required this.orderId});

  final String orderId;

  static const String screenKey = 'kitchen-order-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<KitchenOrder?> async = ref.watch(kitchenOrderProvider(orderId));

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
                      AppSpacing.h4,
                      Text(
                        context.l10n.t(
                          'kitchenOrderNumber',
                          <String, Object?>{'id': order.id.split('-').first},
                        ),
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                      // When she promised it. The customer is told a time and then
                      // told again if she moves it; this is the line he re-reads
                      // while he waits, so it sits with the status, not at the
                      // bottom of the receipt.
                      if (order.readyAt != null) ...<Widget>[
                        AppSpacing.h8,
                        Row(
                          children: <Widget>[
                            Icon(Icons.schedule_rounded,
                                size: 16, color: AppColors.textSecondary),
                            AppSpacing.w8,
                            Text(
                              context.l10n.t('kitchenOrderReadyAt', <String, Object?>{
                                'time': kitchenClockTime(order.readyAt!),
                              }),
                              key: const ValueKey<String>('kitchen-order-ready-at'),
                              style: AppTextStyles.body13(AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                AppSpacing.h12,
                AppCard(
                  child: Column(
                    children: <Widget>[
                      for (final KitchenOrderItem item in order.items)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  '${item.name} × ${item.qty}',
                                  style: AppTextStyles.body13(),
                                ),
                              ),
                              Text(
                                kitchenMoney(item.total),
                                style: AppTextStyles.body13(),
                              ),
                            ],
                          ),
                        ),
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
                      // The receipt's other two numbers. A total alone on a
                      // half-paid order tells him he owes nothing, which is the
                      // one thing a receipt must never say.
                      if (order.hasSplit) ...<Widget>[
                        GrocerySummaryRow(
                          label: context.l10n.t('kitchenPaidNow'),
                          value: kitchenMoney(order.paidAmount!),
                          valueKey: 'kitchen-order-paid',
                        ),
                        GrocerySummaryRow(
                          label: context.l10n.t('kitchenDueOnDelivery'),
                          value: kitchenMoney(order.dueAmount!),
                          valueKey: 'kitchen-order-due',
                          highlight: order.dueAmount! > 0,
                        ),
                      ],
                    ],
                  ),
                ),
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
