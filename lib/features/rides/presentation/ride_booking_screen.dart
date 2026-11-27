import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/tier_badge.dart';
import '../../safety/widgets/safety_settings_panel.dart';
import '../../wallet/presentation/widgets/payment_method_selector.dart';
import '../data/ride_repository.dart';
import '../domain/entities/ride_models.dart';
import '../domain/ride_pricing.dart';
import '../domain/ride_vehicles.dart';
import '../providers/ride_providers.dart';
import 'widgets/location_picker_sheet.dart';
import 'widgets/ride_map.dart';

/// `/ride` — the booking screen.
///
/// Gated by `ride_booking_enabled`: with the flag off the router keeps the
/// pre-Step-6 entry screen, so nothing changes for a user until the owner turns
/// it on.
class RideBookingScreen extends ConsumerStatefulWidget {
  const RideBookingScreen({super.key, this.referenceId = ''});

  static const String screenKey = 'ride-booking-screen';

  /// Route parameter, echoed for deep-link debugging (same convention as the
  /// Step 2 placeholders).
  final String referenceId;

  @override
  ConsumerState<RideBookingScreen> createState() => _RideBookingScreenState();
}

class _RideBookingScreenState extends ConsumerState<RideBookingScreen> {
  bool _submitting = false;

  @override
  Widget build(BuildContext context) {
    final RideBookingState draft = ref.watch(rideBookingProvider);
    final RideTier? tier = ref.watch(bookingTierProvider);
    final RideQuote? quote = ref.watch(bookingQuoteProvider);
    final RideVehicle? vehicle = ref.watch(bookingVehicleProvider);
    final bool canOrder = draft.hasRoute && draft.paymentMethod != null && vehicle != null;

    return Scaffold(
      key: const ValueKey<String>(RideBookingScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('اطلب رحلتك'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: AppSpacing.page,
                children: <Widget>[
                  RideMap(from: draft.from, to: draft.to, height: 180),
                  AppSpacing.h16,
                  _RouteCard(
                    from: draft.from,
                    to: draft.to,
                    onPickFrom: () => _pick(isFrom: true),
                    onPickTo: () => _pick(isFrom: false),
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
                  if (tier != null) _VehicleSelector(),
                  if (tier != null) AppSpacing.h16,
                  const SafetySettingsPanel(),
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
    if (!draft.hasRoute) return 'اختر الوجهة أولًا';
    if (draft.paymentMethod == null) return 'اختر طريقة الدفع';
    return null;
  }

  Future<void> _pick({required bool isFrom}) async {
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: isFrom ? 'من فين؟' : 'رايح فين؟',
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
    final RideQuote? quote = ref.read(bookingQuoteProvider);
    final RideVehicle? vehicle = ref.read(bookingVehicleProvider);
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
            ),
          );
      if (!mounted) return;
      ref.read(rideBookingProvider.notifier).reset();
      await context.pushRideTracking(ride.id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ride-booking-error'),
          content: Text('تعذّر إنشاء الطلب: $error'),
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
      semanticLabel: 'مسار الرحلة',
      child: Column(
        children: <Widget>[
          _PlaceRow(
            fieldKey: 'ride-from-field',
            icon: Icons.trip_origin_rounded,
            label: 'من',
            value: from.label,
            hint: 'حدّد نقطة الانطلاق',
            onTap: onPickFrom,
          ),
          const Divider(height: AppSpacing.s20),
          _PlaceRow(
            fieldKey: 'ride-to-field',
            icon: Icons.place_rounded,
            label: 'إلى',
            value: to.label,
            hint: 'حدّد الوجهة',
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

class _VehicleSelector extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<RideVehicle> vehicles = ref.watch(bookingVehiclesProvider);
    final RideVehicle? selected = ref.watch(bookingVehicleProvider);
    final RideTier? tier = ref.watch(bookingTierProvider);
    final RidePricingCalculator calculator = ref.watch(ridePricingCalculatorProvider);
    final double km = ref.watch(bookingDistanceProvider);
    final double surge = ref.watch(surgeRateProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('اختر المركبة', style: AppTextStyles.h4(AppColors.textPrimary)),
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
              color: selected ? Colors.white : AppColors.primary,
            ),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(vehicle.label, style: AppTextStyles.h4(AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text(
                  vehicle.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  'يصل خلال ~${vehicle.etaMinutes} د',
                  style: AppTextStyles.micro9(AppColors.textTertiary),
                ),
              ],
            ),
          ),
          AppSpacing.w12,
          Text(
            '${price.toStringAsFixed(0)} ج',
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
  static const List<PaymentMethodOption> _fallback = <PaymentMethodOption>[
    PaymentMethodOption('cash', 'كاش', Icons.payments_rounded),
    PaymentMethodOption('wallet', 'المحفظة', Icons.account_balance_wallet_rounded),
    PaymentMethodOption('visa', 'فيزا', Icons.credit_card_rounded),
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
        Text('طريقة الدفع', style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h8,
        Wrap(
          spacing: AppSpacing.s8,
          children: <Widget>[
            for (final PaymentMethodOption option in _fallback)
              ChoiceChip(
                key: ValueKey<String>('ride-payment-${option.code}'),
                avatar: Icon(
                  option.icon,
                  size: 16,
                  color: draft.paymentMethod == option.code ? Colors.white : AppColors.primary,
                ),
                label: Text(option.label),
                selected: draft.paymentMethod == option.code,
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
      semanticLabel: 'تفاصيل السعر',
      child: Column(
        key: const ValueKey<String>('ride-price-card'),
        children: <Widget>[
          _line('الأجرة الأساسية (${quote.distanceKm.toStringAsFixed(1)} كم)', quote.base),
          if (quote.hasSurge) _line('ذروة الوقت', quote.surgeAmount),
          _line('معامل الفئة ×${quote.tierMultiplier.toStringAsFixed(1)}', null),
          _line('رسوم الخدمة', quote.serviceFee),
          const Divider(height: AppSpacing.s20),
          Row(
            children: <Widget>[
              Expanded(
                child: Text('الإجمالي', style: AppTextStyles.h3(AppColors.textPrimary)),
              ),
              Text(
                '${quote.total.toStringAsFixed(0)} ج',
                key: const ValueKey<String>('ride-total'),
                style: AppTextStyles.h2(AppColors.primaryDeep),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(String label, double? amount) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(label, style: AppTextStyles.body13(AppColors.textSecondary)),
            ),
            Text(
              amount == null ? '' : '${amount.toStringAsFixed(0)} ج',
              style: AppTextStyles.body13(AppColors.textPrimary),
            ),
          ],
        ),
      );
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
        ? (hint ?? 'اطلب الرحلة')
        : 'اطلب ${quote!.total.toStringAsFixed(0)} ج';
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
            const SizedBox(height: 6),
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
