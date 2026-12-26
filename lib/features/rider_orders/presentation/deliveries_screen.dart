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
import '../domain/entities/offer_and_trip.dart';
import '../../receipts/presentation/trip_receipt_screen.dart';
import '../../receipts/presentation/grocery_receipt_screen.dart';
import 'providers/order_providers.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/format/numbers.dart';
import '../../shipping/domain/entities/shipment_models.dart';
import '../../shipping/providers/shipment_providers.dart';
import '../../../core/errors/app_exception.dart';

/// "توصيلاتي": current and scheduled deliveries with track/cancel actions.
class DeliveriesScreen extends ConsumerWidget {
  const DeliveriesScreen({super.key, this.openShipments = false});

  /// Opens on «شحناتى»: the drawer row for parcels is a door to this screen,
  /// not a second screen with its own list.
  final bool openShipments;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<RideRequest>> requests = ref.watch(myRequestsProvider);
    // The sender's parcels, not the courier's: the two are different lists and
    // only this one belongs to the person reading «طلباتي».
    final List<Shipment> sentShipments =
        ref.watch(mySentShipmentsProvider).valueOrNull ?? const <Shipment>[];
    // A parcel cancelled before any courier took it leaves nothing to look back
    // at: no captain, no money, no route. It stays in the database for the admin
    // and for a dispute, but it does not sit in his own list. Once a courier
    // carried it, it is a record and it stays.
    final List<Shipment> listedShipments = sentShipments
        .where((Shipment s) =>
            !(s.status == ShipmentStatus.cancelled && s.carrierId.isEmpty))
        .toList();

    return ServiceScaffold(
      serviceId: 'orders',
      title: context.l10n.t('drawer_orders'),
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
                  length: groceryTab ? 5 : 4,
                  initialIndex: openShipments ? (groceryTab ? 4 : 3) : 0,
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
                            Tab(text: context.l10n.t('ordersTabCurrent', <String, Object?>{'count': current.length})),
                            Tab(text: 'المجدولة (${scheduled.length})'),
                            Tab(text: context.l10n.t('ordersTabFinished', <String, Object?>{'count': finished.length})),
                            // Every tab in this row carries its count, and
                            // this one did not: the row read as four counts
                            // and a label. Same shape, same source as the list
                            // under it — the provider the tab body watches.
                            if (groceryTab)
                              Tab(
                                text:
                                    'محلك (${ref.watch(groceryOrdersProvider).valueOrNull?.length ?? 0})',
                              ),
                            // His own screen: «طلباتي» holds orders, «شحناتى»
                            // holds the parcels he sent, with their state.
                            Tab(
                                text: context.l10n.t('shipmentsTab',
                                    <String, Object?>{'count': listedShipments.length})),
                          ],
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: <Widget>[
                            _RequestList(
                              requests: current,
                              shipments: const <Shipment>[],
                              emptyTitle: 'لا توجد توصيلات حالية',
                              emptyMessage: 'اطلب مشوارك الأول من الرئيسية وابدأ التتبع اللحظي.',
                              onRefresh: () async => ref.invalidate(myRequestsProvider),
                            ),
                            _RequestList(
                              requests: scheduled,
                              shipments: const <Shipment>[],
                              emptyTitle: 'لا توجد طلبات مجدولة',
                              emptyMessage: 'اضغط «لاحقًا» عند الطلب لتحديد موعد مستقبلي.',
                              onRefresh: () async => ref.invalidate(myRequestsProvider),
                            ),
                            _RequestList(
                              requests: finished,
                              shipments: const <Shipment>[],
                              emptyTitle: 'لا توجد توصيلات منتهية',
                              emptyMessage: 'رحلاتك المكتملة والملغاة هتظهر هنا.',
                              onRefresh: () async => ref.invalidate(myRequestsProvider),
                            ),
                            if (groceryTab) const _GroceryOrdersList(),
                            _RequestList(
                              requests: const <RideRequest>[],
                              shipments: listedShipments,
                              emptyTitle: context.l10n.t('shipmentsEmptyTitle'),
                              emptyMessage: context.l10n.t('shipmentsEmptyMessage'),
                              onRefresh: () async =>
                                  ref.invalidate(mySentShipmentsProvider),
                            ),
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
    this.shipments = const <Shipment>[],
    required this.emptyTitle,
    required this.emptyMessage,
    required this.onRefresh,
  });

  final List<RideRequest> requests;

  /// The sender's parcels for this tab. They sit in the same list as the rides
  /// because a person thinks "my orders", not "my rides and my parcels", and
  /// each card writes its own kind on the first line.
  final List<Shipment> shipments;
  final String emptyTitle;
  final String emptyMessage;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (requests.isEmpty && shipments.isEmpty) {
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
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
        itemCount: requests.length + shipments.length,
        separatorBuilder: (_, __) => AppSpacing.h12,
        itemBuilder: (BuildContext context, int index) {
          if (index < shipments.length) {
            return _ShipmentCard(
              shipment: shipments[index],
              onRefresh: onRefresh,
            );
          }
          final RideRequest request = requests[index - shipments.length];
          return _DeliveryCard(
            key: ValueKey<String>('order-ride-card-${request.id}'),
            request: request,
            // A receipt is wanted a week later, so its door is here in «طلباتي»
            // and not only in the tracking screen that disappears.
            onReceipt: request.status.isClosed
                ? () async {
                    final Trip? trip = await ref
                        .read(ordersRepositoryProvider)
                        .tripForRequest(request.id);
                    if (trip == null || !context.mounted) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => TripReceiptScreen(trip: trip),
                      ),
                    );
                  }
                : null,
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
    super.key,
    required this.request,
    required this.onTrack,
    required this.onCancel,
    this.onReceipt,
  });

  final RideRequest request;
  final VoidCallback onTrack;
  final VoidCallback onCancel;

  /// Opens the trip's receipt. Null while the ride is still open: there is no
  /// receipt for a trip that has not happened.
  final VoidCallback? onReceipt;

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
                // Expired is stored as cancelled + cancel_reason = 'no_captain'.
                // «ملغي» would blame the rider for the system finding nobody.
                label: request.expiredWithoutCaptain
                    ? context.l10n.t('requestExpiredNoCaptain')
                    : request.status.label,
                color: request.expiredWithoutCaptain
                    ? AppColors.warning
                    : request.status.isClosed
                        ? AppColors.textSecondary
                        : AppColors.primary,
              ),
            ],
          ),
          AppSpacing.h12,
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s6),
            child: EndpointText(
              color: AppColors.accent,
              text: request.pickup.address,
              maxLines: 1,
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (request.dropoff != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.s6),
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
              // A flat-fee order has no measured distance. «0.0 كم» on its card
              // states a measurement nobody made, so the card says what the
              // price actually is instead of inventing a zero.
              Text(
                request.distanceKm > 0
                    ? '${request.distanceKm.fmt(1)} كم'
                    : 'أجرة ثابتة',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
          AppSpacing.h8,
          // Actions get their own row so long Arabic labels never overflow narrow phones.
          // The receipt, on a ride that is over: the tracking screen is gone by
          // the time he wants it, «طلباتي» is not.
          if (onReceipt != null) ...<Widget>[
            AppSpacing.h8,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: ValueKey<String>('order-ride-receipt-${request.id}'),
                onPressed: onReceipt,
                icon: const Icon(Icons.receipt_long_rounded, size: 18),
                label: Text(context.l10n.t('tripReceiptOpen')),
              ),
            ),
          ],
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
            message: 'تعذّر تحميل طلبات محلك.',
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
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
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
                          // No id on a customer's card. This row printed
                          // «طلب رقم 20a47a76-2eb2-4b1d-…»: an internal uuid,
                          // on the screen a customer reads. What identifies an
                          // order to the person who placed it is the day, the
                          // total and what was in it - all three are on the
                          // card already. A readable order number (K-0001) is
                          // a real item and does not exist yet; until it does,
                          // the card says what it is and nothing it is not.
                          Expanded(
                            child: Text(
                              'طلب رقم ${orderRef(order.id, order.reference)}',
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
                        // The receipt, on an order that is over.
                        if (order.status == GroceryOrderStatus.delivered ||
                            order.status == GroceryOrderStatus.cancelled)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              key: ValueKey<String>('grocery-order-receipt-${order.id}'),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => GroceryReceiptScreen(order: order),
                                ),
                              ),
                              icon: const Icon(Icons.receipt_long_rounded, size: 18),
                              label: Text(context.l10n.t('tripReceiptOpen')),
                            ),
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

/// One parcel the customer sent, in the same list as his rides.
///
/// The first line says «شحنة» and the state beside it, because the kind is
/// never inferred from the card's shape — and the state is the shipment's own
/// six-stage wording, so «بانتظار الناقل» here is the same sentence the
/// tracking screen shows.
class _ShipmentCard extends ConsumerWidget {
  const _ShipmentCard({required this.shipment, required this.onRefresh});

  final Shipment shipment;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool cancellable = shipment.status == ShipmentStatus.pending ||
        shipment.status == ShipmentStatus.assigned;
    return AppCard(
      onTap: () => context.push(AppRoutes.shipTracking(shipment.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _KindTag(text: context.l10n.t('shipmentKind')),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  shipment.status.label,
                  key: ValueKey<String>('order-shipment-status-${shipment.id}'),
                  style: AppTextStyles.body13(AppColors.textSecondary),
                ),
              ),
              Text(
                context.l10n.t('ridePriceShort', <String, Object?>{
                  'price': shipment.price.fmt(0),
                }),
                style: AppTextStyles.h4(AppColors.primaryDeep),
              ),
            ],
          ),
          AppSpacing.h8,
          Text(
            '${shipment.from.label} → ${shipment.to.label}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body13(),
          ),
          if (cancellable) ...<Widget>[
            AppSpacing.h8,
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: ValueKey<String>('order-shipment-cancel-${shipment.id}'),
                onPressed: () async {
                  final bool? confirmed = await showDialog<bool>(
                    context: context,
                    builder: (BuildContext context) => AlertDialog(
                      title: Text(context.l10n.t('shipmentCancelTitle')),
                      content: Text(context.l10n.t('shipmentCancelBody')),
                      actions: <Widget>[
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('رجوع'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(context).pop(true),
                          child: Text(context.l10n.t('shipmentCancelTitle')),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true) return;
                  try {
                    await ref.read(shipmentRepositoryProvider).cancelShipment(shipment.id);
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(AppErrors.message(error, context.l10n))),
                      );
                    }
                    return;
                  }
                  ref.invalidate(mySentShipmentsProvider);
                  await onRefresh();
                },
                child: Text(context.l10n.t('cancel')),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The word that names the kind of order, on the card itself.
class _KindTag extends StatelessWidget {
  const _KindTag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s2),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: AppRadius.smAll,
      ),
      child: Text(text, style: AppTextStyles.caption11(AppColors.primaryDeep)),
    );
  }
}
