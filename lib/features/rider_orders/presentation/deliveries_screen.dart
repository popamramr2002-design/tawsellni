import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../grocery/domain/entities/grocery_order_model.dart';
import '../../grocery/providers/grocery_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/entities/ride_request.dart';
import 'providers/order_providers.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/format/numbers.dart';

/// "توصيلاتي": current and scheduled deliveries with track/cancel actions.
class DeliveriesScreen extends ConsumerWidget {
  const DeliveriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<RideRequest>> requests = ref.watch(myRequestsProvider);

    return ServiceScaffold(
      serviceId: 'orders',
      title: context.l10n.t('drawer_orders'),
      appBarColor: AppColors.primary,
      appBarForeground: Colors.white,
      body: Column(
        children: <Widget>[
          Expanded(
            child: requests.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: SkeletonList(itemCount: 3, height: 140),
              ),
              error: (Object error, StackTrace stack) => StateViews.error(
                error: error,
                onRetry: () => ref.invalidate(myRequestsProvider),
              ),
              data: (List<RideRequest> all) {
                final List<RideRequest> scheduled = all
                    .where((RideRequest r) => r.isScheduled && r.status.isOpen)
                    .toList();
                final List<RideRequest> current = all
                    .where((RideRequest r) => !r.isScheduled && !r.status.isClosed)
                    .toList();
                final List<RideRequest> finished =
                    all.where((RideRequest r) => r.status.isClosed).toList();

                // The grocery tab only exists once `grocery_tracking_enabled`
                // is on, so the default screen keeps its three tabs exactly.
                final bool groceryTab = FeatureFlags.groceryTrackingEnabled;

                return DefaultTabController(
                  length: groceryTab ? 4 : 3,
                  child: Column(
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
                        child: TabBar(
                          labelColor: Colors.white,
                          unselectedLabelColor: AppColors.primaryDark,
                          indicator: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: AppRadius.smAll,
                          ),
                          indicatorSize: TabBarIndicatorSize.tab,
                          dividerColor: Colors.transparent,
                          labelStyle: const TextStyle(fontFamily: AppTextStyles.fontFamily, fontSize: 12, fontWeight: FontWeight.w700),
                          tabs: <Widget>[
                            Tab(text: 'الحالية (${current.length})'),
                            Tab(text: 'المجدولة (${scheduled.length})'),
                            Tab(text: 'المنتهية (${finished.length})'),
                            if (groceryTab) const Tab(text: 'البقالة'),
                          ],
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: <Widget>[
                            _RequestList(
                              requests: current,
                              emptyTitle: 'لا توجد توصيلات حالية',
                              emptyMessage: 'اطلب مشوارك الأول من الرئيسية وابدأ التتبع اللحظي.',
                              onRefresh: () async => ref.invalidate(myRequestsProvider),
                            ),
                            _RequestList(
                              requests: scheduled,
                              emptyTitle: 'لا توجد طلبات مجدولة',
                              emptyMessage: 'اضغط «لاحقًا» عند الطلب لتحديد موعد مستقبلي.',
                              onRefresh: () async => ref.invalidate(myRequestsProvider),
                            ),
                            _RequestList(
                              requests: finished,
                              emptyTitle: 'لا توجد توصيلات منتهية',
                              emptyMessage: 'رحلاتك المكتملة والملغاة هتظهر هنا.',
                              onRefresh: () async => ref.invalidate(myRequestsProvider),
                            ),
                            if (groceryTab) const _GroceryOrdersList(),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RequestList extends ConsumerWidget {
  const _RequestList({
    required this.requests,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.onRefresh,
  });

  final List<RideRequest> requests;
  final String emptyTitle;
  final String emptyMessage;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (requests.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          children: <Widget>[
            SizedBox(height: MediaQuery.of(context).size.height * 0.18),
            StateViews.empty(
              title: emptyTitle,
              message: emptyMessage,
              icon: Icons.receipt_long_outlined,
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 32),
        itemCount: requests.length,
        separatorBuilder: (_, __) => AppSpacing.h12,
        itemBuilder: (BuildContext context, int index) {
          final RideRequest request = requests[index];
          return _DeliveryCard(
            request: request,
            onTrack: () {
              if (request.status == RequestStatus.searching ||
                  request.status == RequestStatus.offered) {
                context.push(AppRoutes.offers(request.id));
              } else {
                context.push(AppRoutes.track(request.id));
              }
            },
            onCancel: () async {
              final bool? confirmed = await showDialog<bool>(
                context: context,
                builder: (BuildContext context) => AlertDialog(
                  title: const Text('إلغاء الطلب'),
                  content: const Text('الإلغاء المتكرر يؤثر على تقييمك. تأكيد الإلغاء؟'),
                  actions: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('رجوع'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('إلغاء الطلب'),
                    ),
                  ],
                ),
              );
              if (confirmed != true) return;
              await ref
                  .read(ordersRepositoryProvider)
                  .cancelRequest(request.id, 'ألغى الراكب من قائمة التوصيلات');
              ref.invalidate(myRequestsProvider);
            },
          );
        },
      ),
    );
  }
}

class _DeliveryCard extends StatelessWidget {
  const _DeliveryCard({
    required this.request,
    required this.onTrack,
    required this.onCancel,
  });

  final RideRequest request;
  final VoidCallback onTrack;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool open = !request.status.isClosed;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.calendar_month_rounded, size: 15, color: AppColors.primary),
              AppSpacing.w8,
              Text(
                request.isScheduled && request.scheduledAt != null
                    ? Dates.dayTime(request.scheduledAt!)
                    : Dates.full(request.createdAt),
                style: theme.textTheme.labelSmall,
              ),
              const Spacer(),
              StatusBadge(
                label: request.status.label,
                color: request.status.isClosed ? AppColors.textSecondary : AppColors.primary,
              ),
            ],
          ),
          AppSpacing.h12,
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: EndpointText(
              color: AppColors.accent,
              text: request.pickup.address,
              maxLines: 1,
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (request.dropoff != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: EndpointText(
                color: AppColors.danger,
                text: request.dropoff!.address,
                maxLines: 1,
                style: theme.textTheme.bodySmall,
              ),
            ),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Text(
                '${request.offeredPrice.fmt(0)} ج.م',
                style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
              ),
              AppSpacing.w12,
              Text(
                '${request.distanceKm.fmt(1)} كم',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
          AppSpacing.h8,
          // Actions get their own row so long Arabic labels never overflow narrow phones.
          Row(
            children: <Widget>[
              if (open) ...<Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: onCancel,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: BorderSide(color: AppColors.danger),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('إلغاء الطلب'),
                  ),
                ),
                AppSpacing.w8,
              ],
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: onTrack,
                  style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                  child: Text(
                    request.status == RequestStatus.searching ||
                            request.status == RequestStatus.offered
                        ? 'تتبع العرض'
                        : 'تتبع التوصيلة',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The «البقالة» tab: the rider's grocery orders, each opening its tracking
/// screen (`/grocery/order/:id`). Only mounted when `grocery_tracking_enabled`
/// is on, so the default `/deliveries` screen is unchanged.
class _GroceryOrdersList extends ConsumerWidget {
  const _GroceryOrdersList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<GroceryOrder>> orders = ref.watch(groceryOrdersProvider);

    return orders.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(AppSpacing.md),
        child: SkeletonList(itemCount: 2, height: 120),
      ),
      error: (Object error, StackTrace stack) => ListView(
        children: <Widget>[
          SizedBox(height: MediaQuery.of(context).size.height * 0.12),
          ErrorState(
            message: 'تعذّر تحميل طلبات البقالة.',
            onRetry: () => ref.invalidate(groceryOrdersProvider),
          ),
        ],
      ),
      data: (List<GroceryOrder> list) {
        if (list.isEmpty) {
          return ListView(
            children: <Widget>[
              SizedBox(height: MediaQuery.of(context).size.height * 0.18),
              const EmptyState(
                title: 'لا توجد طلبات بقالة',
                message: 'اطلب من «طازة» وستجد طلبك هنا مع حالة التوصيل.',
                icon: Icons.shopping_basket_outlined,
              ),
            ],
          );
        }
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(groceryOrdersProvider),
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 32),
            itemCount: list.length,
            separatorBuilder: (_, __) => AppSpacing.h12,
            itemBuilder: (BuildContext context, int index) {
              final GroceryOrder order = list[index];
              return AppCard(
                key: ValueKey<String>('grocery-order-${order.id}'),
                child: InkWell(
                  onTap: () => context.push(AppRoutes.groceryOrder(order.id)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'طلب رقم ${order.id}',
                              style: AppTextStyles.h4(AppColors.textPrimary),
                            ),
                          ),
                          StatusBadge(
                            label: order.status.label,
                            color: order.status == GroceryOrderStatus.cancelled
                                ? AppColors.textSecondary
                                : AppColors.primary,
                          ),
                        ],
                      ),
                      AppSpacing.h8,
                      Text(
                        '${order.items.length} منتجات · ${order.total.fmt(0)} ج.م',
                        style: AppTextStyles.body13(AppColors.textSecondary),
                      ),
                      if (order.createdAt != null) ...<Widget>[
                        AppSpacing.h4,
                        Text(
                          Dates.full(order.createdAt!),
                          style: AppTextStyles.caption11(AppColors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
