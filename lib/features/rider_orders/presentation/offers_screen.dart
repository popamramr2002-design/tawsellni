import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/page_bar.dart';
import '../domain/entities/offer_and_trip.dart';
import '../domain/entities/ride_request.dart';
import 'providers/order_providers.dart';
import '../../../core/format/numbers.dart';

/// Incoming captain bids, presented as the reference bottom sheet over a blue header.
class OffersScreen extends ConsumerStatefulWidget {
  const OffersScreen({super.key, required this.requestId});

  final String requestId;

  @override
  ConsumerState<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends ConsumerState<OffersScreen> {
  bool _busy = false;
  final Set<String> _rejected = <String>{};

  Future<void> _accept(DriverOffer offer) async {
    setState(() => _busy = true);
    try {
      await ref.read(ordersRepositoryProvider).acceptOffer(offer.id);
      ref.invalidate(myRequestsProvider);
      if (!mounted) return;
      context.pushReplacement(AppRoutes.track(widget.requestId));
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    final String? reason = await ReasonPickerSheet.show(
      context,
      title: 'سبب الإلغاء',
      note: 'الإلغاء المتكرر يؤثر على تقييمك ويؤدي لحظر مؤقت.',
      reasons: const <String>[
        'غيّرت رأيي',
        'انتظرت كثيرًا بدون عروض',
        'السعر أعلى من المتوقع',
        'اخترت وسيلة أخرى',
        'خطأ في تفاصيل الطلب',
      ],
    );
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(ordersRepositoryProvider).cancelRequest(widget.requestId, reason);
      ref.invalidate(myRequestsProvider);
      if (!mounted) return;
      context.go(AppRoutes.deliveries);
      showAppSnack(context, 'تم إلغاء الطلب');
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<DriverOffer>> offers = ref.watch(offersProvider(widget.requestId));
    final AsyncValue<RideRequest?> request = ref.watch(requestByIdProvider(widget.requestId));

    return Scaffold(
      appBar: const AppPageBar(title: 'العروض الواردة'),
      backgroundColor: AppColors.primarySoft,
      body: Column(
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s8, AppSpacing.md, AppSpacing.md),
            decoration: BoxDecoration(gradient: AppColors.headerGradient),
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'العروض المقدمة من الكباتن',
                          style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
                        ),
                      ),
                      IconButton(
                        onPressed: () => context.canPop() ? context.pop() : context.go(AppRoutes.deliveries),
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                      ),
                    ],
                  ),
                  Text(
                    'اختر أفضل عرض يناسبك — القبول يلغي باقي العروض',
                    style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.only(top: AppSpacing.s6),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: offers.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: SkeletonList(itemCount: 2, height: 160),
                ),
                error: (Object error, StackTrace stack) => StateViews.error(
                  error: error,
                  onRetry: () => ref.invalidate(offersProvider(widget.requestId)),
                ),
                data: (List<DriverOffer> list) {
                  final List<DriverOffer> visible = list
                      .where((DriverOffer o) =>
                          o.status == OfferStatus.pending && !_rejected.contains(o.id))
                      .toList();
                  return RefreshIndicator(
                    onRefresh: () async => ref.invalidate(offersProvider(widget.requestId)),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.s24),
                      children: <Widget>[
                        request.when(
                          loading: () => const SizedBox.shrink(),
                          error: (_, __) => const SizedBox.shrink(),
                          data: (RideRequest? r) => r == null
                              ? const SizedBox.shrink()
                              : _RequestBanner(request: r),
                        ),
                        AppSpacing.h12,
                        if (visible.isEmpty)
                          StateViews.empty(
                            title: 'جارٍ انتظار عروض الكباتن',
                            message: 'هيوصلك عرض هنا فور قبول كابتن قريب لطلبك. تقدر تستنى شوية أو تلغي الطلب.',
                            icon: Icons.hourglass_empty_rounded,
                            actionLabel: 'تحديث',
                            onAction: () => ref.invalidate(offersProvider(widget.requestId)),
                          )
                        else
                          ...visible.map(
                            (DriverOffer offer) => Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                              child: _OfferTile(
                                offer: offer,
                                dateLabel: request.valueOrNull?.scheduledAt == null
                                    ? null
                                    : Dates.dayTime(request.valueOrNull!.scheduledAt!),
                                busy: _busy,
                                onAccept: () => _accept(offer),
                                onReject: () => setState(() => _rejected.add(offer.id)),
                              ),
                            ),
                          ),
                        AppSpacing.h12,
                        TextButton.icon(
                          onPressed: _busy ? null : _cancel,
                          icon: Icon(Icons.close_rounded, size: 18, color: AppColors.danger),
                          label: Text('إلغاء الطلب', style: TextStyle(color: AppColors.danger)),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RequestBanner extends StatelessWidget {
  const _RequestBanner({required this.request});

  final RideRequest request;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              StatusBadge(label: request.serviceName.isEmpty ? 'توصيل' : request.serviceName),
              const Spacer(),
              Text(
                '${request.offeredPrice.fmt(0)} ج.م',
                style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
              ),
            ],
          ),
          AppSpacing.h8,
          EndpointText(
            icon: Icons.radio_button_checked_rounded,
            color: AppColors.accent,
            text: request.pickup.address,
            maxLines: 1,
            style: theme.textTheme.bodySmall,
          ),
          if (request.dropoff != null) ...<Widget>[
            AppSpacing.h4,
            EndpointText(
              icon: Icons.place_rounded,
              color: AppColors.danger,
              text: request.dropoff!.address,
              maxLines: 1,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({
    required this.offer,
    required this.onAccept,
    required this.onReject,
    this.dateLabel,
    this.busy = false,
  });

  final DriverOffer offer;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final String? dateLabel;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // A captain with no profile name gives null or blank text; guard both.
    final String captainName = (offer.captainName ?? '').trim();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 23,
                backgroundColor: AppColors.primarySoft,
                child: Text(
                  captainName.isEmpty ? 'ك' : captainName.characters.first,
                  style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(captainName.isEmpty ? 'كابتن' : captainName, style: theme.textTheme.titleSmall),
                    Row(
                      children: <Widget>[
                        Icon(Icons.star_rounded, size: 13, color: AppColors.warning),
                        AppSpacing.w2,
                        Text(
                          offer.captainRating.fmt(1),
                          style: theme.textTheme.labelSmall,
                        ),
                        AppSpacing.w8,
                        Icon(Icons.directions_car_rounded, size: 13, color: AppColors.textSecondary),
                        AppSpacing.w4,
                        Flexible(
                          child: Text(
                            offer.vehicleLabel ?? 'مركبة',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (dateLabel != null) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Icon(Icons.calendar_month_rounded, size: 14, color: AppColors.primary),
                AppSpacing.w8,
                Text(dateLabel!, style: theme.textTheme.labelSmall),
                AppSpacing.w8,
                Text('•  وصول ${offer.etaMinutes} د', style: theme.textTheme.labelSmall),
              ],
            ),
          ],
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: AppSpacing.s8),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadius.smAll,
                ),
                child: Text(
                  '${offer.price.fmt(0)} ج.م',
                  style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
                ),
              ),
              const Spacer(),
              OutlinedButton(
                onPressed: busy ? null : onReject,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: BorderSide(color: AppColors.danger),
                  minimumSize: const Size(64, 40),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
                ),
                child: const Text('رفض'),
              ),
              AppSpacing.w8,
              FilledButton(
                onPressed: busy ? null : onAccept,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(88, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: Text(busy ? '...' : 'قبول'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
