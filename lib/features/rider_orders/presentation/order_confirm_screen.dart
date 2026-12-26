import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/services/directions_service.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/map_canvas.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../wallet/domain/entities/wallet_models.dart';
import '../../wallet/domain/payment_gateway.dart';
import '../data/negotiation_settings.dart';
import '../data/order_submission.dart';
import '../data/vehicle_details.dart';
import '../domain/entities/ride_request.dart';
import '../domain/entities/service_type.dart';
import '../domain/pricing_engine.dart';
import 'providers/order_providers.dart';
import 'widgets/fare_breakdown_card.dart';
import 'widgets/order_widgets.dart';
import '../../../core/format/numbers.dart';

/// Order confirmation: route map, distance/time, editable fare and scheduling.
class OrderConfirmScreen extends ConsumerStatefulWidget {
  const OrderConfirmScreen({super.key});

  @override
  ConsumerState<OrderConfirmScreen> createState() => _OrderConfirmScreenState();
}

class _OrderConfirmScreenState extends ConsumerState<OrderConfirmScreen> {
  bool _submitting = false;
  RouteResult? _route;
  bool _resolving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _resolveRoute());
  }

  /// Refines distance/duration with Google Directions. Falls back silently to the
  /// local estimate when no Maps key is configured (demo / offline builds).
  Future<void> _resolveRoute() async {
    final OrderDraft draft = ref.read(orderDraftProvider);
    final ServiceType? service = draft.service;
    final GeoPoint? dropoff = draft.dropoff;
    if (service == null || dropoff == null) return;

    final FareEstimate local = draft.estimateFor(service) ??
        const PricingEngine().estimate(
          service: service,
          distanceKm: draft.distanceKm,
          durationMin: draft.durationMin,
        );
    setState(() => _resolving = true);
    final RouteResult? result = await DirectionsService().drivingRoute(
      origin: draft.pickup,
      destination: dropoff,
      waypoints: draft.stops,
    );
    if (!mounted) return;
    setState(() {
      _route = result;
      _resolving = false;
    });
    if (result != null && result.distanceKm > 0) {
      final double current = draft.riderPrice ?? local.suggested;
      // Keep a rider's manual price; refresh the default when it was still the estimate.
      if ((current - local.suggested).abs() < 0.51) {
        final FareEstimate refined = draft.estimateFor(
              service,
              distanceKm: result.distanceKm,
              durationMin: result.durationMin,
            ) ??
            local;
        ref.read(orderDraftProvider.notifier).setPrice(refined.suggested);
      }
    }
  }

  Future<void> _submit(OrderDraft draft) async {
    setState(() => _submitting = true);
    try {
      // Same shared path as the home summary: charge, validate, create.
      final RideRequest request = await const OrderSubmission().submit(
        ref,
        draft,
        distanceKm: _route?.distanceKm ?? draft.distanceKm,
        durationMin: _route?.durationMin ?? draft.durationMin,
      );
      if (!mounted) return;
      context.pushReplacement(AppRoutes.offers(request.id));
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Addresses are edited on the home screen (same draft), so this just returns there.
  void _editRoute() {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go(AppRoutes.home);
  }

  Future<void> _pickSchedule(OrderDraft draft) async {
    final DateTime initial = draft.scheduledAt ?? DateTime.now().add(const Duration(hours: 1));
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 14)),
      locale: const Locale('ar', 'EG'),
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null) return;
    ref.read(orderDraftProvider.notifier).setSchedule(
          DateTime(date.year, date.month, date.day, time.hour, time.minute),
        );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final OrderDraft draft = ref.watch(orderDraftProvider);
    // Unknown reads as allowed: a customer whose profile has not arrived yet
    // keeps every option they had, rather than losing cash to a slow read.
    final bool cashAllowed =
        ref.watch(authControllerProvider).valueOrNull?.cashAllowed ?? true;
    final ServiceType? service = draft.service;
    final GeoPoint? dropoff = draft.dropoff;

    if (service == null || dropoff == null || !dropoff.isValid) {
      return Scaffold(
        appBar: AppBar(title: const Text('تأكيد الطلب')),
        body: StateViews.empty(
          title: 'لا يوجد طلب قيد الإنشاء',
          message: 'اختر الخدمة والوجهة من الرئيسية أولًا.',
          icon: Icons.map_outlined,
          actionLabel: 'الرجوع للرئيسية',
          onAction: () => context.go(AppRoutes.home),
        ),
      );
    }

    final double distanceKm = _route?.distanceKm ?? draft.distanceKm;
    final double durationMin = _route?.durationMin ?? draft.durationMin;
    final FareEstimate fare =
        draft.estimateFor(service, distanceKm: distanceKm, durationMin: durationMin) ??
            const PricingEngine().estimate(
              service: service,
              distanceKm: distanceKm,
              durationMin: durationMin,
            );
    final double price = draft.riderPrice ?? fare.suggested;
    final List<double> quickPicks = ref.read(pricingEngineProvider).quickPicks(price);
    // 0075-stage5: the balance is a remote read. Until it answers, `?? 0` would
    // make the screen tell a funded rider her wallet is empty — a claim, not a
    // state. `walletKnown` gates the sentence, not the payment method.
    final AsyncValue<WalletSummary> walletAsync = ref.watch(walletSummaryProvider);
    final bool walletKnown = walletAsync.hasValue;
    final double walletBalance = walletAsync.valueOrNull?.balance ?? 0;
    final PaymentMethod method = PaymentMethodX.fromName(draft.paymentMethod);

    return Scaffold(
      appBar: AppBar(
        title: const Text('تأكيد الطلب'),
        actions: <Widget>[
          IconButton(
            tooltip: 'الرئيسية',
            onPressed: () => context.go(AppRoutes.home),
            icon: const Icon(Icons.home_rounded),
          ),
        ],
      ),
      bottomNavigationBar: _ConfirmBar(
        total: price,
        label: draft.scheduledAt == null ? 'ابحث عن كابتن' : 'جدولة الطلب',
        loading: _submitting,
        onPressed: price < service.minFare ? null : () => _submit(draft),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.s24),
        children: <Widget>[
          MapCanvas(
            pickup: draft.pickup,
            dropoff: dropoff,
            stops: draft.stops,
            route: _route?.polyline ?? const <GeoPoint>[],
            height: 200,
          ),
          if (_resolving)
            const Padding(
              padding: EdgeInsets.only(top: AppSpacing.s6),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          AppSpacing.h12,
          AppCard(
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    StatusBadge(label: service.name, icon: service.iconData),
                    if (draft.variant != null) ...<Widget>[
                      AppSpacing.w8,
                      StatusBadge(label: draft.variant!, color: AppColors.info),
                    ],
                    if (draft.mode != TripMode.oneWay) ...<Widget>[
                      AppSpacing.w8,
                      StatusBadge(label: draft.mode.label, color: AppColors.accent),
                    ],
                    const Spacer(),
                    Text('${fare.suggested.fmt(0)} ج.م', style: theme.textTheme.titleMedium),
                  ],
                ),
                Divider(height: 20, color: theme.dividerColor),
                LocationField(
                  label: 'من',
                  value: draft.pickup.address,
                  icon: Icons.radio_button_checked_rounded,
                  onTap: _editRoute,
                ),
                LocationField(
                  label: 'إلى',
                  value: dropoff.address,
                  icon: Icons.place_rounded,
                  color: AppColors.danger,
                  onTap: _editRoute,
                ),
                Divider(height: 20, color: theme.dividerColor),
                Row(
                  children: <Widget>[
                    _Metric(icon: Icons.route_rounded, label: 'المسافة', value: '${distanceKm.fmt(1)} كم'),
                    _Metric(
                      icon: Icons.timer_outlined,
                      label: 'الزمن',
                      value: '${durationMin.fmt(0)} د',
                    ),
                    _Metric(
                      icon: Icons.speed_rounded,
                      label: 'الحد الأدنى',
                      value: '${service.minFare.fmt(0)} ج.م',
                    ),
                  ],
                ),
                if (VehicleDetailsSettings.resolve(
                  key: draft.vehicleKey ?? service.code,
                  label: draft.variant ?? service.name,
                ).hasWeight) ...<Widget>[
                  Divider(height: 20, color: theme.dividerColor),
                  InfoRow(
                    label: 'سعة الحمولة',
                    value: VehicleDetailsSettings.resolve(
                      key: draft.vehicleKey ?? service.code,
                      label: draft.variant ?? service.name,
                    ).weightLabel,
                    icon: Icons.scale_rounded,
                  ),
                ],
                if (draft.notes.trim().isNotEmpty) ...<Widget>[
                  Divider(height: 20, color: theme.dividerColor),
                  InfoRow(
                    label: draft.requiresShipmentDetails ? 'تفاصيل الشحنة' : 'ملاحظات',
                    value: draft.notes.trim(),
                    icon: Icons.sticky_note_2_outlined,
                  ),
                ],
              ],
            ),
          ),
          AppSpacing.h12,
          FareBreakdownCard(
            fare: fare,
            price: price,
            priceLabel: NegotiationSettings.enabled && draft.riderPrice != null
                ? context.l10n.t('fareYourPrice')
                : context.l10n.t('fareSuggested'),
          ),
          if (fare.isHourly) ...<Widget>[
            AppSpacing.h8,
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: AppRadius.mdAll,
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.schedule_rounded, size: 18, color: AppColors.primaryDark),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      'أكثر من وجهة — الأجرة بالساعة: '
                      '${fare.hourlyRate.fmt(0)} ج.م/ساعة × '
                      '${fare.billableHours.fmt(0)} ساعة',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          AppSpacing.h16,
          // With negotiation off the rider cannot name a price at all: the
          // field is replaced by the fare itself (migration 0072 forces the
          // same value on the server).
          if (NegotiationSettings.enabled)
            AppCard(
              child: PriceEditor(
                suggested: fare.suggested,
                value: price,
                minFare: service.minFare,
                minPrice: NegotiationSettings.minPriceFor(fare.suggested),
                maxPrice: NegotiationSettings.maxPriceFor(fare.suggested),
                quickPicks: quickPicks,
                onChanged: (double value) {
                  ref.read(orderDraftProvider.notifier).setPrice(value);
                },
              ),
            )
          else
            AppCard(
              child: Row(
                children: <Widget>[
                  Icon(Icons.receipt_long_rounded, size: 18, color: AppColors.primary),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      context.l10n.t('negotiationOffNote'),
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                  Text(
                    Money.format(fare.suggested),
                    style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
                  ),
                ],
              ),
            ),
          if (price < service.minFare) ...<Widget>[
            AppSpacing.h8,
            Text(
              'السعر أقل من الحد الأدنى لهذه الخدمة (${service.minFare.fmt(0)} ج.م)',
              style: theme.textTheme.labelSmall?.copyWith(color: AppColors.danger),
            ),
          ],
          AppSpacing.h16,
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('موعد الرحلة', style: theme.textTheme.titleSmall),
                AppSpacing.h8,
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('الآن'),
                        selected: draft.scheduledAt == null,
                        onSelected: (_) => ref.read(orderDraftProvider.notifier).setSchedule(null),
                        labelStyle: theme.textTheme.labelMedium?.copyWith(
                          color: draft.scheduledAt == null ? Colors.white : null,
                        ),
                      ),
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: ChoiceChip(
                        label: Text(
                          draft.scheduledAt == null ? 'لاحقًا' : Dates.full(draft.scheduledAt!),
                        ),
                        selected: draft.scheduledAt != null,
                        onSelected: (_) => _pickSchedule(draft),
                        labelStyle: theme.textTheme.labelMedium?.copyWith(
                          color: draft.scheduledAt != null ? Colors.white : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          AppSpacing.h16,
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('طريقة الدفع', style: theme.textTheme.titleSmall),
                AppSpacing.h8,
                Row(
                  children: <Widget>[
                    // Cash is a per-person permission (`users.cash_allowed`,
                    // item 85). The admin takes it away from one customer
                    // without touching anyone else, and the chip simply is not
                    // there for them.
                    if (cashAllowed) ...<Widget>[
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('كاش'),
                          selected: draft.paymentMethod == 'cash',
                          onSelected: (_) =>
                              ref.read(orderDraftProvider.notifier).setPaymentMethod('cash'),
                          labelStyle: theme.textTheme.labelMedium?.copyWith(
                            color: draft.paymentMethod == 'cash' ? Colors.white : null,
                          ),
                        ),
                      ),
                      AppSpacing.w12,
                    ],
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('المحفظة'),
                        selected: draft.paymentMethod == 'wallet',
                        onSelected: (_) =>
                            ref.read(orderDraftProvider.notifier).setPaymentMethod('wallet'),
                        labelStyle: theme.textTheme.labelMedium?.copyWith(
                          color: draft.paymentMethod == 'wallet' ? Colors.white : null,
                        ),
                      ),
                    ),
                  ],
                ),
                // Hidden while the balance is unknown: saying «رصيدك لا يكفي»
                // before the wallet has answered is a wrong claim about money.
                if (method == PaymentMethod.cash || walletKnown) ...<Widget>[
                  AppSpacing.h8,
                  Text(
                    method == PaymentMethod.cash
                        ? 'ادفع نقدًا للكابتن، والعمولة تُخصم من محفظته تلقائيًا.'
                        : method == PaymentMethod.wallet
                            ? walletBalance >= price
                                ? 'يُخصم المبلغ من رصيد محفظتك (${walletBalance.fmt(2)} ج.م) بعد تأكيد التسليم.'
                                : 'رصيد محفظتك ${walletBalance.fmt(2)} ج.م لا يكفي — اشحن المحفظة أو ادفع كاش.'
                            : 'الدفع بالبطاقة يحتاج بوابة مفعّلة؛ استخدم كاش أو المحفظة.',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: method == PaymentMethod.wallet && walletBalance < price
                          ? AppColors.danger
                          : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
          AppSpacing.h24,
          AppSpacing.h8,
          Center(
            child: Text(
              _route == null
                  ? 'المسافة تقديرية — يمكنك تعديل السعر أو إلغاء الطلب قبل قبول أحد العروض.'
                  : 'المسافة والزمن محسوبان عبر Google Directions — السعر قابل للتعديل.',
              style: theme.textTheme.labelSmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: <Widget>[
          Icon(icon, size: 18, color: AppColors.primary),
          AppSpacing.h4,
          Text(value, style: theme.textTheme.titleSmall),
          Text(label, style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}

/// The total and the one action that commits to it, pinned where the thumb is.
///
/// It used to sit at the end of a scrolling list, under the payment card, so the
/// number she was agreeing to had scrolled away by the time she reached it.
class _ConfirmBar extends StatelessWidget {
  const _ConfirmBar({
    required this.total,
    required this.label,
    required this.loading,
    required this.onPressed,
  });

  final double total;
  final String label;
  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.s16, AppSpacing.s12, AppSpacing.s16, AppSpacing.s16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    context.l10n.t('fareTotal'),
                    style: AppTextStyles.body13(AppColors.textSecondary),
                  ),
                ),
                Text(
                  Money.format(total),
                  key: const ValueKey<String>('order-confirm-total'),
                  style: AppTextStyles.h3(AppColors.primaryDeep),
                ),
              ],
            ),
            AppSpacing.h8,
            AppButton(
              key: const ValueKey<String>('order-confirm-cta'),
              label: label,
              icon: Icons.search_rounded,
              loading: loading,
              onPressed: onPressed,
            ),
          ],
        ),
      ),
    );
  }
}
