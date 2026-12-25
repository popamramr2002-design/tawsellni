import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/map_canvas.dart';
import '../../../core/services/location_service.dart' show distanceBetween;
import '../../rider_orders/data/negotiation_settings.dart';
import '../../../core/settings/app_settings.dart';
import '../../../features/rides/providers/ride_providers.dart' show appSettingsProvider;
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';
import '../data/captain_repository.dart';
import '../domain/entities/captain_models.dart';
import 'providers/captain_providers.dart';
import '../../../core/format/numbers.dart';

/// Full-screen route preview before accepting or bidding, matching the reference.
class RoutePreviewScreen extends ConsumerStatefulWidget {
  const RoutePreviewScreen({super.key, required this.requestId});

  final String requestId;

  @override
  ConsumerState<RoutePreviewScreen> createState() => _RoutePreviewScreenState();
}

class _RoutePreviewScreenState extends ConsumerState<RoutePreviewScreen> {
  bool _busy = false;

  Future<void> _bid(RideRequest request) async {
    // Bounds come from the catalogue fare, not from the rider's own price: the
    // admin's window is a percentage of what the trip costs (migration 0072).
    final double catalogue =
        request.suggestedPrice > 0 ? request.suggestedPrice : request.offeredPrice;
    final double? price = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) => _BidSheet(
        catalogue: catalogue,
        riderPrice: request.offeredPrice,
      ),
    );
    if (price == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(captainRepositoryProvider).submitOffer(
            requestId: request.id,
            price: price,
          );
      if (!mounted) return;
      showAppSnack(context, 'تم إرسال عرضك للراكب');
      context.pop();
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Hands the pickup point to the device's map app for turn-by-turn navigation.
  Future<void> _openPickupInMaps(RideRequest request) async {
    final Uri uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination='
      '${request.pickup.lat},${request.pickup.lng}',
    );
    try {
      final bool opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        showAppSnack(context, 'تعذّر فتح تطبيق الخرائط', error: true);
      }
    } catch (_) {
      if (mounted) showAppSnack(context, 'تعذّر فتح تطبيق الخرائط', error: true);
    }
  }

  Future<void> _accept(RideRequest request) async {
    final CaptainProfile? me = ref.read(captainProfileProvider).valueOrNull;
    final bool hasVerifiedVehicle = (me?.vehicle?.verified ?? false) ||
        (me?.vehicles.any((VehicleInfo v) => v.verified) ?? false);
    if (!hasVerifiedVehicle) {
      if (!mounted) return;
      showAppSnack(
        context,
        'أضف مركبة أولاً من «بيانات المركبة» ثم انتظر اعتمادها.',
        error: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final trip = await ref.read(captainRepositoryProvider).acceptRequest(request.id);
      ref.invalidate(activeTripProvider);
      ref.invalidate(nearbyRequestsProvider);
      if (!mounted) return;
      context.pushReplacement(AppRoutes.captainTrip(trip.id));
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<RideRequest?> request = ref.watch(requestByIdProvider(widget.requestId));
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: const AppPageBar(title: 'تفاصيل الطلب', fallbackLocation: AppRoutes.captainHome),
      backgroundColor: AppColors.background,
      body: request.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(requestByIdProvider(widget.requestId)),
        ),
        data: (RideRequest? r) {
          if (r == null) {
            return StateViews.empty(
              title: 'الطلب غير متاح',
              message: 'ربما تم قبوله أو إلغاؤه.',
              icon: Icons.info_outline_rounded,
              actionLabel: 'رجوع',
              onAction: () => context.pop(),
            );
          }
          return Column(
            children: <Widget>[
              SizedBox(
                height: MediaQuery.of(context).size.height * 0.42,
                child: Stack(
                  children: <Widget>[
                    MapCanvas(pickup: r.pickup, dropoff: r.dropoff, height: double.infinity),
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: Row(
                          children: <Widget>[
                            MapCircleButton(
                              icon: Icons.close_rounded,
                              tooltip: 'إغلاق',
                              onTap: () => context.canPop()
                                  ? context.pop()
                                  : context.go(AppRoutes.captainHome),
                            ),
                            const Spacer(),
                            MapCircleButton(
                              icon: Icons.my_location_rounded,
                              tooltip: 'الاتجاهات لنقطة الالتقاء',
                              onTap: () => _openPickupInMaps(r),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: -22),
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, 6, AppSpacing.md, AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const SheetHandle(),
                        Text('مسار الرحلة', style: theme.textTheme.titleMedium),
                        Text(
                          r.serviceName.isEmpty ? 'توصيله عامة' : 'توصيله ${r.serviceName}',
                          style: theme.textTheme.labelSmall,
                        ),
                        AppSpacing.h12,
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: <Widget>[
                            _chip(theme, Icons.near_me_rounded, 'يبعد عنك ${r.distanceKm.fmt(1)} كم'),
                            _chip(theme, Icons.route_rounded, 'طول الرحلة ${r.distanceKm.fmt(1)} كم'),
                            _chip(theme, Icons.schedule_rounded, Dates.relative(r.createdAt)),
                          ],
                        ),
                        AppSpacing.h12,
                        AppCard(
                          child: Column(
                            children: <Widget>[
                              EndpointText(color: AppColors.accent, text: r.pickup.address),
                              const Divider(height: 18),
                              EndpointText(
                                color: AppColors.danger,
                                text: r.dropoff?.address ?? 'بدون وجهة',
                              ),
                              if (r.notes != null && r.notes!.isNotEmpty) ...<Widget>[
                                const Divider(height: 18),
                                Row(
                                  children: <Widget>[
                                    Icon(Icons.sticky_note_2_outlined, size: 16, color: AppColors.textSecondary),
                                    AppSpacing.w8,
                                    Expanded(
                                      child: Text(
                                        'ملاحظات: ${r.notes!}',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (r.scheduledAt != null) ...<Widget>[
                                const Divider(height: 18),
                                Row(
                                  children: <Widget>[
                                    Icon(Icons.calendar_month_rounded, size: 16, color: AppColors.primary),
                                    AppSpacing.w8,
                                    Expanded(
                                      child: Text(
                                        'مجدولة: ${Dates.dayTime(r.scheduledAt!)}',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        AppSpacing.h12,
                        _OfferBreakdown(request: r),
                        AppSpacing.h12,
                        // Negotiation off → accept or leave; no bid action.
                        if (NegotiationSettings.enabled) ...<Widget>[
                          OutlinedButton.icon(
                            onPressed: _busy ? null : () => _bid(r),
                            icon: const Icon(Icons.gavel_rounded, size: 18),
                            label: const Text('قدّم تسعيرتك'),
                          ),
                          AppSpacing.h8,
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      // The cash is the one thing on this screen that can come
                      // back as a refusal after he taps: 20270209 raises
                      // CASH_GATE_REFUSED on the accept. Saying it here is the
                      // difference between a rule and a trap.
                      _CashLine(requestId: r.id),
                      Row(
                        children: <Widget>[
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '${r.offeredPrice.fmt(0)} ج.م',
                                style: theme.textTheme.headlineSmall
                                    ?.copyWith(color: AppColors.primaryDark),
                              ),
                              Text('سعر الراكب', style: theme.textTheme.labelSmall),
                            ],
                          ),
                          AppSpacing.w16,
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _busy ? null : () => _accept(r),
                              icon: const Icon(Icons.check_rounded),
                              label: Text(_busy ? 'جارٍ القبول…' : 'اقبل'),
                              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _chip(ThemeData theme, IconData icon, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 13, color: AppColors.primary),
            const SizedBox(width: 4),
            Text(label, style: theme.textTheme.labelSmall),
          ],
        ),
      );
}

class _BidSheet extends StatefulWidget {
  const _BidSheet({required this.catalogue, required this.riderPrice});

  /// The catalogue fare the admin's window is a percentage of.
  final double catalogue;

  /// What the rider asked for; the sheet opens there.
  final double riderPrice;

  @override
  State<_BidSheet> createState() => _BidSheetState();
}

class _BidSheetState extends State<_BidSheet> {
  late final double _min = NegotiationSettings.minPriceFor(widget.catalogue);
  late final double _max = NegotiationSettings.maxPriceFor(widget.catalogue);
  late double _price = NegotiationSettings.clamp(widget.riderPrice, widget.catalogue);

  /// A window of one value has nothing to slide; the server pins it anyway.
  bool get _slidable => _max > _min;

  void _set(double value) => setState(
        () => _price = value.clamp(_min, _max).toDouble(),
      );

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: AppSpacing.sheet,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('قدّم تسعيرتك', style: theme.textTheme.titleLarge),
              AppSpacing.h8,
                             Text(
                'سعر الراكب ${Money.format(widget.riderPrice)} — اقترح السعر اللي يناسبك.',
                style: theme.textTheme.bodySmall,
              ),
              AppSpacing.h4,
              Text(
                context.l10n.t('negotiationRange', <String, Object?>{
                  'min': Money.format(_min, withCurrency: false),
                  'max': Money.format(_max, withCurrency: false),
                }),
                style: theme.textTheme.labelSmall,
              ),
              AppSpacing.h16,
              Text(
                Money.format(_price),
                textAlign: TextAlign.center,
                style: theme.textTheme.displaySmall?.copyWith(color: AppColors.primaryDark),
              ),
              if (_slidable)
                Slider(
                  value: _price,
                  min: _min,
                  max: _max,
                  divisions: 20,
                  label: Money.format(_price, withCurrency: false),
                  onChanged: (double value) =>
                      _set(double.parse(value.toStringAsFixed(0))), // format-ok: rounding a slider value, not printing it
                ),
              Wrap(
                spacing: AppSpacing.xs,
                children: <double>[-5, 0, 5, 10]
                    .map(
                      (double delta) => ActionChip(
                        label: Text(
                          delta == 0 ? 'نفس السعر' : '${delta > 0 ? '+' : ''}${delta.fmt(0)} ج.م',
                        ),
                        onPressed: () => _set(widget.riderPrice + delta),
                      ),
                    )
                    .toList(),
              ),
              AppSpacing.h24,
              AppButton(
                label: 'إرسال العرض',
                icon: Icons.send_rounded,
                onPressed: () => Navigator.of(context).pop(double.parse(_price.toStringAsFixed(2))), // format-ok: rounding the returned value, not printing it
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OfferBreakdown extends ConsumerWidget {
  const _OfferBreakdown({required this.request});

  final RideRequest request;

  @override
  Widget build(BuildContext context, WidgetRef widgetRef) {
    final AppSettings settings =
        widgetRef.watch(appSettingsProvider).valueOrNull ?? AppSettings.defaults;
    final CaptainProfile? me = widgetRef.watch(captainProfileProvider).valueOrNull;
    final ThemeData theme = Theme.of(context);
    final double total = request.offeredPrice;
    final double rate = settings.commissionRides;
    final double commission = total * rate / 100.0;
    final double net = total - commission;
    final double pricePerKm = request.distanceKm > 0 ? total / request.distanceKm : 0;
    double? distanceToPickup;
    if (me?.lat != null && me?.lng != null) {
      distanceToPickup = distanceBetween(
        GeoPoint(lat: me!.lat!, lng: me.lng!, address: ''),
        request.pickup,
      );
    }
    final DateTime expiry = request.createdAt.add(const Duration(minutes: 30));
    final String payment = request.paymentMethod == 'cash'
        ? 'نقدًا'
        : request.paymentMethod == 'wallet'
            ? 'المحفظة'
            : request.paymentMethod == 'card'
                ? 'بطاقة'
                : request.paymentMethod;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('تفاصيل العرض', style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          _row(theme, 'الإجمالي', '${total.fmt(0)} ج.م'),
          _row(theme, 'نسبة العمولة', '${rate.fmt(1)} %'),
          _row(theme, 'مبلغ العمولة', '${commission.fmt(0)} ج.م'),
          _row(theme, 'صافي السائق', '${net.fmt(0)} ج.م'),
          _row(theme, 'سعر الكيلو', '${pricePerKm.fmt(0)} ج.م/كم'),
          _row(theme, 'مسافة الوصول للاستلام',
              distanceToPickup == null ? '—' : '${distanceToPickup.fmt(1)} كم'),
          _row(theme, 'مسافة الرحلة', '${request.distanceKm.fmt(1)} كم'),
          _row(theme, 'تقييم العميل', '${request.riderRating.fmt(1)} ★'),
          _row(theme, 'طريقة الدفع', payment),
          _row(theme, 'انتهاء العرض', '${expiry.hour.toString().padLeft(2, '0')}:${expiry.minute.toString().padLeft(2, '0')}'),
        ],
      ),
    );
  }

  Widget _row(ThemeData theme, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: <Widget>[
            Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
            Text(value, style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
      );
}


/// The cash this request puts in his hand, said before he accepts it.
///
/// Silent on every request that carries no kitchen cash, which is most of them:
/// a ride is not a cash order and a line of zeros on every ride would train him
/// to ignore the one that matters. When the gate would refuse, it says why in his
/// own words and the number he is already holding, because «مش مسموح» without a
/// reason is a sentence he cannot act on.
class _CashLine extends ConsumerWidget {
  const _CashLine({required this.requestId});

  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CaptainCashPreview? cash = ref.watch(captainCashPreviewProvider(requestId)).valueOrNull;
    if (cash == null || cash.dueAmount <= 0) return const SizedBox.shrink();

    final bool blocked = !cash.ok;
    final String amount = cash.dueAmount.fmt(0);
    final String held = cash.cashInHand.fmt(0);
    final String text = !blocked
        ? 'هتاخد $amount ج.م كاش من العميل — سلّمهم آخر اليوم.'
        : switch (cash.reason) {
            'settle_first' =>
              'معاك $held ج.م كاش. سلّم اللي في إيدك الأول، وبعدها تقدر تاخد طلب كاش.',
            'past_daily_deadline' =>
              'وقت تسليم الكاش اليومي عدّى. سلّم اللي في إيدك وبكرة تكمل.',
            'over_cap' =>
              'الطلب ده هيرفع الكاش اللي معاك فوق الحد المسموح (${(cash.cap ?? 0).fmt(0)} ج.م).',
            _ => 'مش قادرين نتأكد إنك تقدر تاخد طلب كاش دلوقتي.',
          };

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s8),
      child: Row(
        children: <Widget>[
          Icon(
            blocked ? Icons.info_outline_rounded : Icons.payments_rounded,
            size: 18,
            color: blocked ? AppColors.danger : AppColors.primaryDark,
          ),
          AppSpacing.w8,
          Expanded(
            child: Text(
              text,
              key: const ValueKey<String>('captain-cash-line'),
              style: AppTextStyles.caption11(blocked ? AppColors.danger : AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
