import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/locale_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../order_call/presentation/order_call_button.dart';
import '../../order_chat/domain/order_chat_models.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/map_canvas.dart';
import '../../rider_orders/domain/entities/offer_and_trip.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';
import '../../rider_orders/presentation/widgets/order_widgets.dart';
import '../../../core/format/numbers.dart';

/// Live tracking: route, status timeline, captain card, call/chat and receipt confirmation.
class TrackingScreen extends ConsumerWidget {
  const TrackingScreen({super.key, required this.requestId});

  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<Trip?> tripAsync = ref.watch(tripForRequestProvider(requestId));
    final AsyncValue<RideRequest?> requestAsync = ref.watch(requestByIdProvider(requestId));
    final AsyncValue<String?> outcomeAsync = ref.watch(orderModerationOutcomeProvider(requestId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('تتبع الطلب'),
        actions: <Widget>[
          IconButton(
            onPressed: () => context.push(AppRoutes.support),
            icon: const Icon(Icons.support_agent_rounded),
            tooltip: 'الدعم',
          ),
          IconButton(
            onPressed: () => context.go(AppRoutes.home),
            icon: const Icon(Icons.home_rounded),
            tooltip: 'الرئيسية',
          ),
        ],
      ),
      body: tripAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(tripForRequestProvider(requestId)),
        ),
        data: (Trip? trip) {
          if (trip == null) {
            return _SearchingState(
              request: requestAsync.valueOrNull,
              outcome: outcomeAsync.valueOrNull,
              onRefresh: () => ref.invalidate(tripForRequestProvider(requestId)),
              onResume: () async {
                await ref.read(ordersRepositoryProvider).resumeOrder(requestId);
                ref.invalidate(requestByIdProvider(requestId));
                ref.invalidate(tripForRequestProvider(requestId));
              },
            );
          }
          return _TrackingBody(trip: trip, request: requestAsync.valueOrNull);
        },
      ),
    );
  }
}

class _SearchingState extends StatelessWidget {
  const _SearchingState({this.request, this.outcome, required this.onRefresh, this.onResume});

  final RideRequest? request;

  /// 'reject' or 'cancel' from the record, so the word matches the move the
  /// admin actually took rather than the row state they share.
  final String? outcome;
  final VoidCallback onRefresh;
  final Future<void> Function()? onResume;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        children: <Widget>[
          if (request != null && request!.status == RequestStatus.cancelled) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    outcome == 'reject'
                        ? context.l10n.t('orderRejectedTitle')
                        : context.l10n.t('orderCancelledTitle'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  AppSpacing.h8,
                  Text(
                    (request!.cancelReason ?? '').trim().isEmpty
                        ? context.l10n.t('orderRejectedSupport')
                        : request!.cancelReason!.trim(),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            AppSpacing.h8,
          ],
          if (request != null && request!.status == RequestStatus.returned) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(context.l10n.t('orderReturnedTitle'), style: Theme.of(context).textTheme.titleSmall),
                  AppSpacing.h8,
                  Text(
                    (request!.cancelReason ?? '').trim().isEmpty
                        ? context.l10n.t('orderReturnedBody')
                        : request!.cancelReason!.trim(),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (onResume != null) ...<Widget>[
                    AppSpacing.h8,
                    AppButton(
                      label: context.l10n.t('orderReturnedDone'),
                      icon: Icons.play_arrow_rounded,
                      onPressed: onResume,
                    ),
                  ],
                ],
              ),
            ),
            AppSpacing.h8,
          ],
          if (request != null) RequestSummaryCard(request: request!),
          Expanded(
            child: StateViews.empty(
              title: 'جارٍ البحث عن كابتن',
              message: 'لسه مفيش عرض مقبول لهذا الطلب. تقدر تتابع العروض الواردة.',
              icon: Icons.search_rounded,
            ),
          ),
          if (request != null)
            AppButton(
              label: 'العروض الواردة',
              icon: Icons.local_offer_rounded,
              onPressed: () => context.pushReplacement(AppRoutes.offers(request!.id)),
            ),
          AppSpacing.h8,
          OutlinedButton(onPressed: onRefresh, child: const Text('تحديث الحالة')),
        ],
      ),
    );
  }
}

class _TrackingBody extends ConsumerWidget {
  const _TrackingBody({required this.trip, this.request});

  final Trip trip;
  final RideRequest? request;

  Future<void> _confirmReceipt(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(ordersRepositoryProvider).confirmReceipt(trip.id);
      ref.invalidate(tripForRequestProvider(trip.requestId));
      if (context.mounted) {
        showAppSnack(context, 'تم تأكيد الاستلام — لا تنسَ تقييم الكابتن');
      }
    } catch (error) {
      if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<Trip?> liveTrip = ref.watch(tripStreamProvider(trip.id));
    final Trip current = liveTrip.valueOrNull ?? trip;
    final AsyncValue<({double lat, double lng})> location =
        ref.watch(captainLocationProvider(trip.id));
    final GeoPoint? pickup = request?.pickup;
    final GeoPoint? dropoff = request?.dropoff;
    final bool finished =
        current.status == TripStatus.completed || current.status == TripStatus.delivered;
    // The demo/DB vehicle label often already carries the plate; never print it twice.
    final String? plate = current.captain.plate;
    final String vehicleLabel = current.captain.vehicleLabel ?? 'مركبة';
    final String vehicleLine = plate == null || plate.isEmpty || vehicleLabel.contains(plate)
        ? vehicleLabel
        : '$vehicleLabel • $plate';
    // Optional fields arrive as null or as blank text; both used to reach
    // `characters.first` and throw, so trim once and guard every use.
    final String captainName = (current.captain.name ?? '').trim();
    final String tripNotes = (current.notes ?? '').trim();

    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 32),
      children: <Widget>[
        MapCanvas(
          pickup: pickup,
          dropoff: dropoff,
          stops: request?.stops ?? const <GeoPoint>[],
          captain: location.valueOrNull,
          vehicleIcon: vehicleIconFor(current.captain.vehicleLabel),
          height: 240,
        ),
        if ((request?.stops ?? const <GeoPoint>[]).isNotEmpty) ...<Widget>[
          AppSpacing.h8,
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: request!.stops.length,
              separatorBuilder: (_, __) => AppSpacing.w8,
              itemBuilder: (BuildContext context, int index) => Center(
                child: StatusBadge(
                  label: 'توقف ${index + 1}: ${request!.stops[index].address}',
                  color: AppColors.primary,
                  icon: Icons.adjust_rounded,
                ),
              ),
            ),
          ),
        ],
        AppSpacing.h12,
        AppCard(
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.circle, size: 10, color: AppColors.accent),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      current.status.label,
                      style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
                    ),
                  ),
                  if (current.status == TripStatus.arriving)
                    StatusBadge(label: 'الكابتن في الطريق', color: AppColors.warning),
                ],
              ),
              AppSpacing.h12,
              TripTimeline(status: current.status),
            ],
          ),
        ),
        AppSpacing.h12,
        if (current.captain.id.isNotEmpty)
          AppCard(
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: AppColors.primarySoft,
                      child: Text(
                        captainName.isEmpty ? 'ك' : captainName.characters.first,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(current.captain.name ?? 'الكابتن', style: theme.textTheme.titleSmall),
                          Text(vehicleLine, style: theme.textTheme.bodySmall),
                          Row(
                            children: <Widget>[
                              Icon(Icons.star_rounded, size: 14, color: AppColors.warning),
                              const SizedBox(width: 3),
                              Text(
                                '${current.captain.rating.fmt(1)} • ${current.captain.trips} رحلة',
                                style: theme.textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // The call and the chat, both in the app: neither hands
                    // over his number, and the call works when the number is
                    // wrong or has changed.
                    OrderCallButton(
                      key: const ValueKey<String>('tracking-call'),
                      kind: OrderChatKind.ride,
                      orderId: trip.requestId,
                      peerRole: OrderChatRole.courier,
                      iconOnly: true,
                    ),
                    AppSpacing.w8,
                    IconButton.filledTonal(
                      key: const ValueKey<String>('tracking-chat'),
                      onPressed: () => context.push(AppRoutes.rideChat(trip.requestId)),
                      icon: const Icon(Icons.chat_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
        AppSpacing.h12,
        AppCard(
          child: Column(
            children: <Widget>[
              InfoRow(
                label: 'نقطة الالتقاء',
                value: pickup?.address ?? '—',
                icon: Icons.radio_button_checked_rounded,
              ),
              InfoRow(
                label: 'الوجهة',
                value: dropoff?.address ?? '—',
                icon: Icons.place_rounded,
              ),
              InfoRow(
                label: 'المسافة',
                value: '${current.distanceKm.fmt(1)} كم',
                icon: Icons.route_rounded,
              ),
              InfoRow(
                label: 'السعر',
                value: Money.format(current.finalPrice),
                icon: Icons.payments_rounded,
                valueColor: AppColors.primaryDark,
              ),
              if (tripNotes.isNotEmpty)
                InfoRow(label: 'ملاحظات', value: tripNotes, icon: Icons.sticky_note_2_outlined),
            ],
          ),
        ),
        if (current.status == TripStatus.started) ...<Widget>[
          AppSpacing.h16,
          AppButton(
            label: 'تأكيد الاستلام',
            icon: Icons.check_circle_outline_rounded,
            onPressed: () => _confirmReceipt(context, ref),
          ),
        ],
        if (finished) ...<Widget>[
          AppSpacing.h16,
          if (current.riderRating == null)
            AppButton(
              label: 'قيّم الرحلة',
              icon: Icons.star_rounded,
              tone: AppButtonTone.success,
              onPressed: () => context.pushReplacement(AppRoutes.rate(current.id)),
            )
          else
            StatusBadge(
              label: 'تم تقييم الرحلة — شكرًا لك',
              color: AppColors.accent,
              filled: true,
              icon: Icons.check_rounded,
            ),
        ],
        AppSpacing.h16,
        Text(
          'لو حصلت مشكلة، تقدر تفتح شكوى من شاشة الدعم وسيتم مراجعتها في نفس اليوم.',
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall,
        ),
      ],
    );
  }
}
