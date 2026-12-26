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
import '../domain/entities/grocery_order_model.dart';
import '../providers/grocery_providers.dart';
import '../../../core/format/numbers.dart';
import '../../../core/utils/formatters.dart';

/// `/grocery/order/:id` — the missing half of the grocery checkout (DEBT-015):
/// status timeline, estimated arrival, the receipt lines and a support entry.
///
/// Live through [groceryOrderProvider]: the `grocery_orders` stream when
/// `realtime_enabled` is on, a 3-second poll otherwise or after the channel
/// fails.
class GroceryOrderTrackingScreen extends ConsumerWidget {
  const GroceryOrderTrackingScreen({super.key, required this.orderId});

  static const String screenKey = 'grocery-order-tracking-screen';

  final String orderId;

  /// Step index of [status] in the three-step timeline; `-1` for a cancelled
  /// order, which shows its own notice instead of a progress bar.
  static int stepFor(GroceryOrderStatus status) => switch (status) {
        GroceryOrderStatus.pending || GroceryOrderStatus.confirmed => 0,
        GroceryOrderStatus.preparing || GroceryOrderStatus.onTheWay => 1,
        GroceryOrderStatus.delivered => 2,
        GroceryOrderStatus.cancelled => -1,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<GroceryOrder?> async = ref.watch(groceryOrderProvider(orderId));

    return Scaffold(
      key: const ValueKey<String>(GroceryOrderTrackingScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('تتبع الطلب'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 96),
          error: (Object error, StackTrace stack) => ErrorState(
            message: context.l10n.t('orderLoadFailed'),
            onRetry: () => ref.invalidate(groceryOrderProvider(orderId)),
          ),
          data: (GroceryOrder? order) {
            if (order == null) {
              return EmptyState(
                title: context.l10n.t('orderNotFound'),
                message: context.l10n.t('orderNotFoundBody'),
                icon: Icons.shopping_basket_outlined,
              );
            }
            return _Body(order: order);
          },
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.order});

  final GroceryOrder order;

  @override
  Widget build(BuildContext context) {
    final int step = GroceryOrderTrackingScreen.stepFor(order.status);
    final bool cancelled = order.status == GroceryOrderStatus.cancelled;

    return ListView(
      padding: AppSpacing.page,
      children: <Widget>[
        AppCard(
          semanticLabel: 'حالة الطلب',
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'طلب رقم ${orderRef(order.id, order.reference)}',
                      key: const ValueKey<String>('grocery-tracking-id'),
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                    AppSpacing.h4,
                    Text(
                      order.status.label,
                      key: const ValueKey<String>('grocery-tracking-status'),
                      style: AppTextStyles.h3(AppColors.primaryDeep),
                    ),
                  ],
                ),
              ),
              Text(
                '${order.total.fmt(0)} ج.م',
                key: const ValueKey<String>('grocery-tracking-total'),
                style: AppTextStyles.h2(AppColors.primary),
              ),
            ],
          ),
        ),
        AppSpacing.h16,
        if (cancelled)
          AppCard(
            key: const ValueKey<String>('grocery-tracking-cancelled'),
            semanticLabel: 'الطلب ملغي',
            child: Row(
              children: <Widget>[
                Icon(Icons.cancel_outlined, color: AppColors.danger),
                AppSpacing.w12,
                const Expanded(
                  child: Text('تم إلغاء هذا الطلب. تواصل مع الدعم إن كنت دفعت مبلغًا.'),
                ),
              ],
            ),
          )
        else ...<Widget>[
          AppCard(
            key: const ValueKey<String>('grocery-tracking-eta'),
            semanticLabel: 'الوقت المتوقع للتوصيل',
            child: Row(
              children: <Widget>[
                Icon(Icons.schedule_rounded, color: AppColors.primary, size: 20),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('الوصول المتوقع', style: AppTextStyles.caption11(AppColors.textSecondary)),
                      AppSpacing.h4,
                      Text(
                        step == 2 ? 'تم التوصيل' : '٣٠–٤٥ دقيقة',
                        style: AppTextStyles.h3(AppColors.textPrimary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.h16,
          AppCard(
            semanticLabel: 'مراحل الطلب',
            child: Column(
              children: <Widget>[
                for (int i = 0; i < _steps.length; i++) ...<Widget>[
                  _StepRow(
                    index: i,
                    title: _steps[i],
                    done: i < step || step == 2 && i == 2,
                    current: i == step,
                  ),
                  if (i != _steps.length - 1)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 11),
                      child: Divider(
                        height: 12,
                        color: i < step ? AppColors.success : AppColors.lightBorder,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
        AppSpacing.h16,
        AppCard(
          key: const ValueKey<String>('grocery-tracking-items'),
          semanticLabel: 'ملخص الطلب',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('ملخص الطلب', style: AppTextStyles.h4(AppColors.textPrimary)),
              AppSpacing.h12,
              for (final GroceryOrderItem item in order.items)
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
                        '${item.total.fmt(0)} ج.م',
                        style: AppTextStyles.body13(AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              const Divider(height: AppSpacing.lg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('العنوان', style: AppTextStyles.caption11(AppColors.textSecondary)),
                  ),
                  Expanded(
                    child: Text(
                      order.address.details,
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body13(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        AppSpacing.h20,
        SecondaryButton(
          key: const ValueKey<String>('grocery-tracking-support'),
          label: 'تواصل مع الدعم',
          icon: Icons.support_agent_rounded,
          onPressed: () => context.push(AppRoutes.support),
        ),
        AppSpacing.h32,
      ],
    );
  }

  static const List<String> _steps = <String>[
    'تم الاستلام',
    'جاري التجهيز',
    'تم التوصيل',
  ];
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.index,
    required this.title,
    required this.done,
    required this.current,
  });

  final int index;
  final String title;
  final bool done;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final Color color = done || current ? AppColors.success : AppColors.textTertiary;
    return Row(
      key: ValueKey<String>('grocery-step-$index'),
      children: <Widget>[
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done
                ? AppColors.success
                : current
                    ? AppColors.primary
                    : Colors.transparent,
            border: Border.all(color: color, width: 2),
          ),
          child: done
              ? const Icon(Icons.check, size: 14, color: Colors.white)
              : null,
        ),
        AppSpacing.w12,
        Expanded(
          child: Text(
            title,
            style: AppTextStyles.body13(
              current ? AppColors.textPrimary : AppColors.textSecondary,
            ).copyWith(fontWeight: current ? FontWeight.w700 : FontWeight.w500),
          ),
        ),
        if (current)
          Text('الآن', style: AppTextStyles.caption11(AppColors.primary)),
      ],
    );
  }
}
