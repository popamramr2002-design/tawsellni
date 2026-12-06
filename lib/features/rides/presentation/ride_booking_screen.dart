import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/tier_badge.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../safety/data/safety_settings.dart';
import '../../safety/providers/safety_providers.dart';
import '../../safety/widgets/female_captain_banner.dart';
import '../../wallet/presentation/widgets/payment_method_selector.dart';
import '../data/ride_repository.dart';
import '../domain/entities/ride_models.dart';
import '../domain/ride_pricing.dart';
import '../domain/ride_vehicles.dart';
import '../providers/ride_providers.dart';
import 'widgets/location_picker_sheet.dart';
import 'widgets/ride_map.dart';
import '../../../core/services/location_service.dart';
import '../../rider_orders/domain/entities/ride_request.dart';

/// `/ride` — the booking screen.
///
/// Gated by `ride_booking_enabled`: with the flag off the router keeps the
/// pre-Step-6 entry screen, so nothing changes for a user until the owner turns
/// it on.
class RideBookingScreen extends ConsumerStatefulWidget {
  const RideBookingScreen({super.key, this.referenceId = '', this.mode = RideMode.any});

  static const String screenKey = 'ride-booking-screen';

  /// Route parameter, echoed for deep-link debugging (same convention as the
  /// Step 2 placeholders).
  final String referenceId;

  /// Part I: `intra` and `inter` open the same screen with a different offer —
  /// locations, vehicles and tier badge — instead of one crowded booking page.
  /// `any` is the pre-Part-I behaviour kept for old links and tests.
  final RideMode mode;

  @override
  ConsumerState<RideBookingScreen> createState() => _RideBookingScreenState();
}

class _RideBookingScreenState extends ConsumerState<RideBookingScreen> {
  bool _submitting = false;
  late RideMode _mode = widget.mode;
  final TextEditingController _notesController = TextEditingController();

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
  }

  void _setMode(RideMode mode) {
    if (mode == _mode) return;
    setState(() => _mode = mode);
    ref.read(rideBookingProvider.notifier).reset();
  }

  @override
  Widget build(BuildContext context) {
    final RideBookingState draft = ref.watch(rideBookingProvider);
    final RideTier? tier = ref.watch(bookingModeTierProvider(_mode));
    final RideQuote? quote = ref.watch(bookingModeQuoteProvider(_mode));
    final RideVehicle? vehicle = ref.watch(bookingModeVehicleProvider(_mode));
    final bool canOrder = draft.hasRoute && draft.paymentMethod != null && vehicle != null;
    // Route summary: distance + ETA + price (computed once, not inside the list).
    final double summaryKm = _calculateRouteDistance(draft.from, draft.to);
    final double summaryEta = _calculateRouteEta(draft.from, draft.to);
    const String title = 'توصيل';

    return ServiceScaffold(
      serviceId: 'ride_${_mode.name}',
      title: title,
      screenKey: const ValueKey<String>(RideBookingScreen.screenKey),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: AppSpacing.page,
                children: <Widget>[
                  RideMap(from: draft.from, to: draft.to, height: 180),
                  AppSpacing.h12,
                  // Segmented control: inside vs outside the city, in one tab.
                  _ModeToggle(
                    mode: _mode,
                    onChanged: _setMode,
                  ),
                  AppSpacing.h16,
                   _RouteCard(
                    from: draft.from,
                    to: draft.to,
                    onPickFrom: () => _pick(isFrom: true),
                    onPickTo: () => _pick(isFrom: false),
                  ),
                  AppSpacing.h12,
                  // Route summary: distance + ETA + price
                  _RouteSummaryCard(
                    from: draft.from,
                    to: draft.to,
                    distanceKm: summaryKm,
                    etaMinutes: summaryEta,
                    totalPrice: quote?.total,
                  ),
                  AppSpacing.h12,
                  TextField(
                    controller: _notesController,
                    maxLength: 200,
                    decoration: InputDecoration(
                      labelText: context.l10n.t('notesForCaptain'),
                      hintText: context.l10n.t('notesHint'),
                      prefixIcon: const Icon(Icons.note_outlined),
                    ),
                  ),
                  AppSpacing.h12,
                  // DEBT-033: with «سائقات فقط» on, say whether anyone can take
                  // the ride before the request starts searching (0043 still
                  // enforces it at accept time).
                  FemaleCaptainBanner(
                    from: draft.from,
                    enabled: ref.watch(safetyControllerProvider)
                        .isOn(SafetyToggle.femaleDriverOnly),
                  ),
                  if (tier != null) ...<Widget>[
                    AppSpacing.h12,
                    Row(
                      children: <Widget>[
                        TierBadge.tier(tier),
                        AppSpacing.w12,
                        Expanded(
                          child: Text(
                            getEtaText(tier),
                            key: const ValueKey<String>('ride-eta'),
                            style: AppTextStyles.caption11(AppColors.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ],
                  AppSpacing.h16,
                  if (tier != null) _VehicleSelector(mode: _mode),
                  if (tier != null) AppSpacing.h16,
                  // The eleven safety switches live on `/settings/safety` (and
                  // the captain/rider profile menus). Rendering them inline made
                  // the booking form three screens long, so the ride only keeps
                  // the switch that changes who may take it (the banner above)
                  // and this one-row shortcut.
                  const _SafetyLink(),
                  AppSpacing.h16,
                  _PaymentSection(),
                  if (quote != null) ...<Widget>[
                    AppSpacing.h16,
                    _PriceCard(quote: quote, vehicle: vehicle),
                  ],
                  const SizedBox(height: 100),
                ],
              ),
            ),
            _StickyCta(
              quote: quote,
              enabled: canOrder,
              loading: _submitting,
              hint: _ctaHint(draft),
              onPressed: canOrder ? _submit : null,
            ),
          ],
        ),
      ),
    );
  }

  String? _ctaHint(RideBookingState draft) {
    if (!draft.hasRoute) return context.l10n.t('ridePickDestination');
    if (draft.paymentMethod == null) return context.l10n.t('ridePickPayment');
    return null;
  }
  double _calculateRouteDistance(RidePlace from, RidePlace to) {
    return distanceBetween(
      GeoPoint(lat: from.lat, lng: from.lng),
      GeoPoint(lat: to.lat, lng: to.lng),
    );
  }

  /// Rough ETA: a 35 km/h city average plus a short pickup buffer.
  double _calculateRouteEta(RidePlace from, RidePlace to) {
    final double km = _calculateRouteDistance(from, to);
    return (km / 35 * 60 + 4).clamp(3, 600).toDouble();
  }

  Future<void> _pick({required bool isFrom}) async {
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: context.l10n.t(isFrom ? 'rideFrom' : 'rideTo'),
      mode: switch (_mode) {
        RideMode.any => LocationPickerMode.any,
        RideMode.intra => LocationPickerMode.intra,
        RideMode.inter => LocationPickerMode.inter,
      },
      origin: isFrom ? null : ref.read(rideBookingProvider).from,
    );
    if (place == null || !mounted) return;
    final RideBookingController controller = ref.read(rideBookingProvider.notifier);
    if (isFrom) {
      controller.setFrom(place);
    } else {
      controller.setTo(place);
    }
  }

  Future<void> _submit() async {
    final RideBookingState draft = ref.read(rideBookingProvider);
    final RideQuote? quote = ref.read(bookingModeQuoteProvider(_mode));
    final RideVehicle? vehicle = ref.read(bookingModeVehicleProvider(_mode));
    if (quote == null || vehicle == null || !draft.hasRoute) return;

    setState(() => _submitting = true);
    try {
      final Ride ride = await ref.read(rideRepositoryProvider).requestRide(
            RideBookingDraft(
              from: draft.from,
              to: draft.to,
              vehicleKey: vehicle.key,
              vehicleLabel: vehicle.label,
              paymentMethod: draft.paymentMethod ?? 'cash',
              quote: quote,
              notes: _notesController.text.trim().isEmpty
                  ? null
                  : _notesController.text.trim(),
            ),
          );
      if (!mounted) return;
      ref.read(rideBookingProvider.notifier).reset();
      _notesController.clear();
      await context.pushRideTracking(ride.id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ride-booking-error'),
          content: Text(
            context.l10n.t('rideCreateFailed', <String, Object?>{'error': '$error'}),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.from,
    required this.to,
    required this.onPickFrom,
    required this.onPickTo,
  });

  final RidePlace from;
  final RidePlace to;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      semanticLabel: context.l10n.t('rideRoute'),
      child: Column(
        children: <Widget>[
          _PlaceRow(
            fieldKey: 'ride-from-field',
            icon: Icons.trip_origin_rounded,
            label: context.l10n.t('rideFromLabel'),
            value: from.label,
            hint: context.l10n.t('rideSetPickup'),
            onTap: onPickFrom,
          ),
          const Divider(height: AppSpacing.s20),
          _PlaceRow(
            fieldKey: 'ride-to-field',
            icon: Icons.place_rounded,
            label: context.l10n.t('rideToLabel'),
            value: to.label,
            hint: context.l10n.t('rideSetDropoff'),
            onTap: onPickTo,
          ),
        ],
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.fieldKey,
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
    required this.onTap,
  });

  final String fieldKey;
  final IconData icon;
  final String label;
  final String value;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool empty = value.trim().isEmpty;
    return InkWell(
      key: ValueKey<String>(fieldKey),
      onTap: onTap,
      borderRadius: AppRadius.mdAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 18, color: empty ? AppColors.textTertiary : AppColors.primary),
            AppSpacing.w12,
            SizedBox(
              width: 28,
              child: Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
            ),
            Expanded(
              child: Text(
                empty ? hint : value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body13(
                  empty ? AppColors.textTertiary : AppColors.textPrimary,
                ),
              ),
            ),
            const Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.textTertiary),
          ],
        ),
      ),
    );
  }
}

/// One row that opens the safety settings instead of inlining all of them.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.mode, required this.onChanged});

  final RideMode mode;
  final ValueChanged<RideMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.s4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _ModeChip(
              key: const ValueKey<String>('ride-mode-intra'),
              label: 'داخل المدينة',
              icon: Icons.location_city_rounded,
              selected: mode != RideMode.inter,
              onTap: () => onChanged(RideMode.intra),
            ),
          ),
          AppSpacing.w8,
          Expanded(
            child: _ModeChip(
              key: const ValueKey<String>('ride-mode-inter'),
              label: 'خارج المدينة',
              icon: Icons.add_road_rounded,
              selected: mode == RideMode.inter,
              onTap: () => onChanged(RideMode.inter),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.mdAll,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: AppRadius.mdAll,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 18, color: selected ? AppColors.surface : AppColors.textSecondary),
            AppSpacing.w8,
            Text(
              label,
              style: AppTextStyles.body13(
                selected ? AppColors.surface : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SafetyLink extends StatelessWidget {
  const _SafetyLink();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey<String>('ride-open-safety'),
      onTap: () => context.pushSafetySettings(),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: AppSpacing.s10),
      child: Row(
        children: <Widget>[
          const Icon(Icons.shield_rounded, size: 18, color: AppColors.success),
          AppSpacing.w12,
          Expanded(
            child: Text(
              'إعدادات الأمان والخصوصية',
              style: AppTextStyles.body13(AppColors.textPrimary),
            ),
          ),
          const Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.textTertiary),
        ],
      ),
    );
  }
}

class _VehicleSelector extends ConsumerWidget {
  const _VehicleSelector({required this.mode});

  final RideMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<RideVehicle> vehicles = ref.watch(bookingModeVehiclesProvider(mode));
    final RideVehicle? selected = ref.watch(bookingModeVehicleProvider(mode));
    final RideTier? tier = ref.watch(bookingModeTierProvider(mode));
    final RidePricingCalculator calculator = ref.watch(ridePricingCalculatorProvider);
    final double km = ref.watch(bookingDistanceProvider);
    final double surge = ref.watch(surgeRateProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(context.l10n.t('rideChooseVehicle'), style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h8,
        for (final RideVehicle vehicle in vehicles) ...<Widget>[
          _VehicleTile(
            vehicle: vehicle,
            selected: selected?.key == vehicle.key,
            price: tier == null
                ? 0
                : calculator
                    .quote(vehicle: vehicle, distanceKm: km, tier: tier, surgeRate: surge)
                    .total,
            onTap: () => ref.read(rideBookingProvider.notifier).selectVehicle(vehicle.key),
          ),
          AppSpacing.h8,
        ],
      ],
    );
  }
}

class _VehicleTile extends StatelessWidget {
  const _VehicleTile({
    required this.vehicle,
    required this.selected,
    required this.price,
    required this.onTap,
  });

  final RideVehicle vehicle;
  final bool selected;
  final double price;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      semanticLabel: '${vehicle.label} — ${vehicle.description}',
      borderColor: selected ? AppColors.primary : null,
      color: selected ? AppColors.primarySoft : null,
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.s12),
      child: Row(
        key: ValueKey<String>('ride-vehicle-${vehicle.key}'),
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: selected ? AppColors.primary : AppColors.surface,
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(
              vehicle.icon,
              size: 21,
              color: selected ? AppColors.surface : AppColors.primary,
            ),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(vehicle.label, style: AppTextStyles.h4(AppColors.textPrimary)),
                const SizedBox(height: AppSpacing.s2),
                Text(
                  vehicle.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                const SizedBox(height: AppSpacing.s2),
                Text(
                  context.l10n.t('rideEta', <String, Object?>{
                    'minutes': vehicle.etaMinutes,
                  }),
                  style: AppTextStyles.micro9(AppColors.textTertiary),
                ),
              ],
            ),
          ),
          AppSpacing.w12,
          Text(
            context.l10n.t('ridePriceShort', <String, Object?>{
              'price': price.toStringAsFixed(0),
            }),
            style: AppTextStyles.h4(AppColors.primaryDeep),
          ),
        ],
      ),
    );
  }
}

/// The four enabled Step 5 methods when `payment_selector_enabled` is on;
/// otherwise three built-in chips, so a rider is never stuck with a disabled
/// CTA on a project whose payment rows are not seeded yet.
class _PaymentSection extends ConsumerWidget {
  List<PaymentMethodOption> _fallback(BuildContext context) => <PaymentMethodOption>[
    PaymentMethodOption('cash', context.l10n.t('rideCash'), Icons.payments_rounded),
    PaymentMethodOption('wallet', context.l10n.t('rideWallet'), Icons.account_balance_wallet_rounded),
    PaymentMethodOption('visa', context.l10n.t('rideVisa'), Icons.credit_card_rounded),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RideBookingState draft = ref.watch(rideBookingProvider);
    final RideBookingController controller = ref.read(rideBookingProvider.notifier);

    if (FeatureFlags.paymentSelectorEnabled) {
      return PaymentMethodSelector(
        selected: draft.paymentMethod,
        onSelected: controller.setPaymentMethod,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(context.l10n.t('ridePaymentMethod'), style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h8,
        Wrap(
          spacing: AppSpacing.s8,
          children: <Widget>[
            for (final PaymentMethodOption option in _fallback(context))
              ChoiceChip(
                key: ValueKey<String>('ride-payment-${option.code}'),
                avatar: Icon(
                  option.icon,
                  size: 16,
                  color: draft.paymentMethod == option.code ? AppColors.surface : AppColors.primary,
                ),
                label: Text(option.label),
                selected: draft.paymentMethod == option.code,
                selectedColor: AppColors.primary.withOpacity(0.1),
                backgroundColor: AppColors.surface,
                side: BorderSide(
                  color: draft.paymentMethod == option.code ? AppColors.primary : AppColors.border,
                  width: 1.5,
                ),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                onSelected: (_) => controller.setPaymentMethod(option.code),
              ),
          ],
        ),
      ],
    );
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({required this.quote, required this.vehicle});

  final RideQuote quote;
  final RideVehicle? vehicle;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      semanticLabel: context.l10n.t('rideFareDetails'),
      child: Column(
        key: const ValueKey<String>('ride-price-card'),
        children: <Widget>[
          _line(
            context,
            context.l10n.t('rideBaseFare', <String, Object?>{
              'km': quote.distanceKm.toStringAsFixed(1),
            }),
            quote.base,
          ),
          if (quote.hasSurge) _line(context, context.l10n.t('ridePeak'), quote.surgeAmount),
          _line(
            context,
            context.l10n.t('rideTierMultiplier', <String, Object?>{
              'multiplier': quote.tierMultiplier.toStringAsFixed(1),
            }),
            null,
          ),
          _line(context, context.l10n.t('rideServiceFee'), quote.serviceFee),
          const Divider(height: AppSpacing.s20),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(context.l10n.t('rideTotal'), style: AppTextStyles.h3(AppColors.textPrimary)),
              ),
              Text(
                context.l10n.t('ridePriceShort', <String, Object?>{
                  'price': quote.total.toStringAsFixed(0),
                }),
                key: const ValueKey<String>('ride-total'),
                style: AppTextStyles.h2(AppColors.primaryDeep),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, String label, double? amount) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(label, style: AppTextStyles.body13(AppColors.textSecondary)),
            ),
            Text(
              amount == null
                  ? ''
                  : context.l10n.t('ridePriceShort', <String, Object?>{
                      'price': amount.toStringAsFixed(0),
                    }),
              style: AppTextStyles.body13(AppColors.textPrimary),
            ),
          ],
        ),
      );
}

class _RouteSummaryCard extends StatelessWidget {
  const _RouteSummaryCard({
    required this.from,
    required this.to,
    required this.distanceKm,
    required this.etaMinutes,
    required this.totalPrice,
  });

  final RidePlace from;
  final RidePlace to;
  final double distanceKm;
  final double etaMinutes;
  final double? totalPrice;

  @override
  Widget build(BuildContext context) {
    final double? price = totalPrice;
    return AppCard(
      semanticLabel: context.l10n.t('rideRouteSummary'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(context.l10n.t('rideDistance'), style: AppTextStyles.body13(AppColors.textSecondary)),
          const SizedBox(height: AppSpacing.s4),
          Text(
            '$distanceKm km',
            style: AppTextStyles.body13(AppColors.textPrimary),
          ),
          const SizedBox(height: AppSpacing.s8),
          Text(context.l10n.t('rideEstimatedTime'), style: AppTextStyles.body13(AppColors.textSecondary)),
          const SizedBox(height: AppSpacing.s4),
          Text(
            '${etaMinutes.toStringAsFixed(0)} ${context.l10n.t('minutes')}',
            style: AppTextStyles.body13(AppColors.textPrimary),
          ),
          if (price != null) ...<Widget>[
            const SizedBox(height: AppSpacing.s8),
            Text(
              context.l10n.t('ridePriceShort', <String, Object?>{
                'price': price.toStringAsFixed(0),
              }),
              style: AppTextStyles.h4(AppColors.primaryDeep),
            ),
          ],
        ],
      ),
    );
  }

}
class _StickyCta extends StatelessWidget {
  const _StickyCta({
    required this.quote,
    required this.enabled,
    required this.loading,
    required this.hint,
    required this.onPressed,
  });

  final RideQuote? quote;
  final bool enabled;
  final bool loading;
  final String? hint;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final String label = quote == null
        ? (hint ?? context.l10n.t('rideRequest'))
        : context.l10n.t('rideRequestWithPrice', <String, Object?>{
            'price': quote!.total.toStringAsFixed(0),
          });
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.s16, AppSpacing.s12, AppSpacing.s16, AppSpacing.s16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PrimaryButton(
            key: const ValueKey<String>('ride-cta'),
            label: label,
            icon: Icons.local_taxi_rounded,
            enabled: enabled,
            loading: loading,
            onPressed: onPressed,
          ),
          if (!enabled && hint != null) ...<Widget>[
            const SizedBox(height: AppSpacing.s6),
            Text(
              hint!,
              key: const ValueKey<String>('ride-cta-hint'),
              style: AppTextStyles.micro9(AppColors.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}
