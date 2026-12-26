import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/map_canvas.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/tier_badge.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../../rider_orders/domain/entities/ride_request.dart' show GeoPoint;
import '../../rides/presentation/widgets/location_picker_sheet.dart';
import '../../../core/widgets/phonebook_picker.dart';
import '../../../core/services/phonebook_service.dart';
import '../../rides/providers/ride_providers.dart';
import '../../wallet/data/payment_settings_repository.dart';
import '../../wallet/presentation/widgets/payment_method_selector.dart';
import '../data/shipment_repository.dart';
import '../domain/entities/shipment_models.dart';
import '../domain/ship_pricing.dart';
import '../providers/shipment_providers.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/format/numbers.dart';

/// `/ship` — the freight booking form.
///
/// Gated by `ship_booking_enabled`: with the flag off the router keeps the
/// Step 2 placeholder, so nothing changes for a user until the owner turns it on.
class ShippingBookingScreen extends ConsumerStatefulWidget {
  const ShippingBookingScreen({
    super.key,
    this.referenceId = '',
    this.initialServiceMode = 'shipping',
    this.title,
  });

  /// Optional title override so the delivery-agent and shipping-parcels pages
  /// each carry their own name instead of the shared «شحن وتوصيل».
  final String? title;

  static const String screenKey = 'shipping-booking-screen';

  /// Route parameter, echoed for deep-link debugging.
  final String referenceId;

  /// Preselects the delivery or shipping tab when the screen opens.
  final String initialServiceMode;

  @override
  ConsumerState<ShippingBookingScreen> createState() => _ShippingBookingScreenState();
}

class _ShippingBookingScreenState extends ConsumerState<ShippingBookingScreen> {
  /// The three pickup windows offered for a scheduled shipment.
  static const List<({String label, int hour})> _slots = <({String label, int hour})>[
    (label: '٩ ص — ١٢ م', hour: 9),
    (label: '١٢ م — ٤ م', hour: 12),
    (label: '٤ م — ٨ م', hour: 16),
  ];

  bool _submitting = false;
  int? _slot;

  @override
  void initState() {
    super.initState();
    final String mode = widget.initialServiceMode;
    if (mode == 'delivery' || mode == 'shipping') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(shipServiceModeProvider.notifier).state = mode;
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final AppUser? user = ref.read(currentUserProvider);
      final controller = ref.read(shipBookingProvider.notifier);
      final draft = ref.read(shipBookingProvider);
      final String? userName = user?.name;
      if (draft.senderName.trim().isEmpty && userName != null && userName.trim().isNotEmpty) {
        controller.setSenderName(userName.trim());
      }
      final String userPhone = user?.phone ?? '';
      if (draft.senderPhone.trim().isEmpty && userPhone.trim().isNotEmpty) {
        controller.setSenderPhone(userPhone);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Governorate>> governorates = ref.watch(governoratesProvider);

    return ServiceScaffold(
      serviceId: 'ship',
      title: widget.title ?? context.l10n.t('shipBookingTitle'),
      screenKey: const ValueKey<String>(ShippingBookingScreen.screenKey),
      body: SafeArea(
        child: governorates.when(
          loading: () => const LoadingSkeleton(itemCount: 4, height: 72),
          error: (Object error, _) => ErrorState(
            message: 'تعذّر تحميل مناطق الشحن.',
            onRetry: () => ref.invalidate(governoratesProvider),
          ),
          data: (List<Governorate> list) {
            if (list.isEmpty) {
              return const EmptyState(
                title: 'لا توجد مناطق شحن مفعّلة',
                message: 'لم تُضف المحافظات بعد. تواصل مع الدعم أو جرّب لاحقًا.',
                icon: Icons.local_shipping_outlined,
              );
            }
            return _form(context);
          },
        ),
      ),
    );
  }

  Widget _form(BuildContext context) {
    final ShipmentBookingState draft = ref.watch(shipBookingProvider);
    final RideTier? tier = ref.watch(shipTierProvider);
    final ShipQuote? quote = ref.watch(shipQuoteProvider);
    final ShipVehicle? vehicle = ref.watch(shipVehicleProvider);
    final bool canOrder =
        draft.hasRoute && draft.paymentMethod != null && draft.hasSchedule && vehicle != null;

    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: AppSpacing.page,
            children: <Widget>[
              _SizePicker(
                selected: draft.size,
                onSelected: ref.read(shipBookingProvider.notifier).setSize,
              ),
              AppSpacing.h16,
              _RouteCard(
                from: draft.from,
                to: draft.to,
                stops: draft.stops,
                onPickFrom: () => _pick(isFrom: true),
                onPickTo: () => _pick(isFrom: false),
                onAddStop: _addStop,
                onEditStop: _editStop,
                onRemoveStop: _removeStop,
              ),
              AppSpacing.h12,
              MapCanvas(
                key: const ValueKey<String>('ship-route-map'),
                pickup: draft.from.isEmpty
                    ? null
                    : GeoPoint(lat: draft.from.lat, lng: draft.from.lng),
                dropoff: draft.to.isEmpty
                    ? null
                    : GeoPoint(lat: draft.to.lat, lng: draft.to.lng),
                stops: draft.stops
                    .map((RidePlace p) =>
                        GeoPoint(lat: p.lat, lng: p.lng, address: p.label))
                    .toList(),
                height: 160,
                interactive: false,
              ),
              AppSpacing.h16,
              const _ContactsSection(),
              AppSpacing.h12,
              const _DeclaredValueSection(),
              if (tier != null) ...<Widget>[
                AppSpacing.h12,
                Row(
                  children: <Widget>[
                    TierBadge.tier(tier),
                    AppSpacing.w12,
                    Expanded(
                      child: Text(
                        getEtaText(tier,
                            distanceKm: ref.watch(shipDistanceProvider)),
                        key: const ValueKey<String>('ship-eta'),
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ],
              if (tier != null) ...<Widget>[
                AppSpacing.h16,
                _VehicleSelector(tier: tier),
                AppSpacing.h16,
                const _AddOnsPicker(),
              ],
              AppSpacing.h16,
              _SchedulePicker(
                mode: draft.scheduleMode,
                scheduledAt: draft.scheduledAt,
                slot: _slot,
                onNow: () => setState(() {
                  _slot = null;
                  ref.read(shipBookingProvider.notifier).useNow();
                }),
                onScheduled: ref.read(shipBookingProvider.notifier).useScheduledMode,
                onPickDate: _pickDate,
                onSlot: _pickSlot,
              ),
              AppSpacing.h16,
              _PaymentSection(),
              AppSpacing.h16,
              const _SettlementSection(),
              if (quote != null) ...<Widget>[
                AppSpacing.h16,
                _PriceCard(quote: quote, vehicle: vehicle, declaredValue: draft.declaredValue),
              ],
              const SizedBox(height: 100),
            ],
          ),
        ),
        _StickyCta(
          quote: quote,
          enabled: canOrder,
          loading: _submitting,
          hint: _ctaHint(draft, vehicle),
          onPressed: canOrder ? _submit : null,
        ),
      ],
    );
  }

  String? _ctaHint(ShipmentBookingState draft, ShipVehicle? vehicle) {
    if (!draft.hasRoute) return 'اختر نقطة الانطلاق والوجهة أولًا';
    if (draft.scheduleMode == ShipScheduleMode.scheduled && draft.scheduledAt == null) {
      return 'اختر موعد الاستلام للشحنة المجدولة';
    }
    if (draft.paymentMethod == null) return 'اختر طريقة الدفع';
    // A parcel is booked for one vehicle, and the price beside each card is
    // that vehicle's price: the choice is the last thing between the draft and
    // a row with no vehicle at all.
    if (vehicle == null) return context.l10n.t('shipChooseVehicle');
    return null;
  }

  Future<void> _pick({required bool isFrom}) async {
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: isFrom ? 'الشحنة من فين؟' : 'الشحنة رايحة فين؟',
    );
    if (place == null || !mounted) return;
    final ShipmentBookingController controller = ref.read(shipBookingProvider.notifier);
    if (isFrom) {
      controller.setFrom(place);
    } else {
      controller.setTo(place);
    }
  }

  Future<void> _addStop() async {
    final ShipmentBookingState draft = ref.read(shipBookingProvider);
    final RidePlace origin = draft.stops.isEmpty ? draft.to : draft.stops.last;
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: 'إضافة وجهة',
      origin: origin.isEmpty ? null : origin,
    );
    if (place == null || !mounted) return;
    ref.read(shipBookingProvider.notifier).addStop(place);
  }

  Future<void> _editStop(int index) async {
    final ShipmentBookingState draft = ref.read(shipBookingProvider);
    if (index < 0 || index >= draft.stops.length) return;
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: 'تعديل الوجهة',
      origin: draft.stops[index],
    );
    if (place == null || !mounted) return;
    ref.read(shipBookingProvider.notifier).setStop(index, place);
  }

  void _removeStop(int index) {
    ref.read(shipBookingProvider.notifier).removeStop(index);
  }

  Future<void> _pickDate() async {
    final DateTime now = DateTime.now();
    final DateTime initial =
        ref.read(shipBookingProvider).scheduledAt ?? now.add(const Duration(days: 1));
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 14)),
      helpText: 'موعد استلام الشحنة',
    );
    if (date == null || !mounted) return;
    final int hour = _slot == null ? _slots.first.hour : _slots[_slot!].hour;
    ref.read(shipBookingProvider.notifier).useSchedule(
          DateTime(date.year, date.month, date.day, hour),
        );
  }

  void _pickSlot(int index) {
    setState(() => _slot = index);
    final DateTime base = ref.read(shipBookingProvider).scheduledAt ??
        DateTime.now().add(const Duration(days: 1));
    ref.read(shipBookingProvider.notifier).useSchedule(
          DateTime(base.year, base.month, base.day, _slots[index].hour),
        );
  }

  Future<void> _submit() async {
    final ShipmentBookingState draft = ref.read(shipBookingProvider);
    final ShipQuote? quote = ref.read(shipQuoteProvider);
    final ShipVehicle? vehicle = ref.read(shipVehicleProvider);
    final RideTier? tier = ref.read(shipTierProvider);
    if (vehicle == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ship-booking-needs-vehicle'),
          content: Text(context.l10n.t('shipChooseVehicleFirst')),
        ),
      );
      return;
    }
    if (quote == null || tier == null || !draft.hasRoute) return;

    setState(() => _submitting = true);
    try {
      final Shipment shipment = await ref.read(shipmentRepositoryProvider).createShipment(
            ShipmentBookingDraft(
              from: draft.from,
              to: draft.to,
              stops: draft.stops,
              tier: tier,
              size: draft.size,
              vehicleKey: vehicle.key,
              vehicleLabel: vehicle.label,
              paymentMethod: draft.paymentMethod ?? 'cash',
              quote: quote,
              addOnKeys: draft.addOnKeys,
              scheduledAt: draft.scheduledAt,
              senderName: draft.senderName,
              senderPhone: draft.senderPhone,
              recipientName: draft.recipientName,
              recipientPhone: draft.recipientPhone,
              building: draft.building,
              apartment: draft.apartment,
              floor: draft.floor,
              deliveryNotes: draft.deliveryNotes,
              packageDescription: draft.packageDescription,
              paymentChannel: draft.paymentChannel,
              declaredValue: draft.declaredValue,
            ),
          );
      if (!mounted) return;
      ref.read(shipBookingProvider.notifier).reset();
      setState(() => _slot = null);
      await context.pushShipTracking(shipment.id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ship-booking-error'),
          content: Text('تعذّر إنشاء الشحنة: $error'),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
}

class _SizePicker extends StatelessWidget {
  const _SizePicker({required this.selected, required this.onSelected});

  final ShipmentSize selected;
  final ValueChanged<ShipmentSize> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('حجم الشحنة', style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h8,
        DropdownButtonFormField<ShipmentSize>(
          key: const ValueKey<String>('ship-size-dropdown'),
          initialValue: selected,
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: AppRadius.mdAll),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
          items: <DropdownMenuItem<ShipmentSize>>[
            for (final ShipmentSize size in ShipmentSize.values)
              DropdownMenuItem<ShipmentSize>(
                key: ValueKey<String>('ship-size-${size.name}'),
                value: size,
                child: Row(
                  children: <Widget>[
                    Icon(size.icon, size: 18, color: AppColors.primary),
                    AppSpacing.w8,
                    Text('${size.label} · ${size.description}'),
                  ],
                ),
              ),
          ],
          onChanged: (ShipmentSize? value) {
            if (value != null) onSelected(value);
          },
        ),
      ],
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.from,
    required this.to,
    required this.stops,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onAddStop,
    required this.onEditStop,
    required this.onRemoveStop,
  });

  final RidePlace from;
  final RidePlace to;
  final List<RidePlace> stops;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final VoidCallback onAddStop;
  final ValueChanged<int> onEditStop;
  final ValueChanged<int> onRemoveStop;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      semanticLabel: 'مسار الشحنة',
      child: Column(
        children: <Widget>[
          _PlaceRow(
            fieldKey: 'ship-from-field',
            icon: Icons.trip_origin_rounded,
            label: 'من',
            value: from.label,
            hint: 'حدّد نقطة الاستلام',
            onTap: onPickFrom,
          ),
          for (int i = 0; i < stops.length; i++) ...<Widget>[
            const Divider(height: AppSpacing.s20),
            _PlaceRow(
              fieldKey: 'ship-stop-field-$i',
              icon: Icons.pin_drop_rounded,
              label: 'وجهة ${i + 2}',
              value: stops[i].label,
              hint: 'اختر وجهة',
              onTap: () => onEditStop(i),
              trailing: IconButton(
                key: ValueKey<String>('ship-remove-stop-$i'),
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: () => onRemoveStop(i),
              ),
            ),
          ],
          const Divider(height: AppSpacing.s20),
          _PlaceRow(
            fieldKey: 'ship-to-field',
            icon: Icons.place_rounded,
            label: 'إلى',
            value: to.label,
            hint: 'حدّد وجهة الشحنة',
            onTap: onPickTo,
          ),
          AppSpacing.h8,
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey<String>('ship-add-stop'),
              onPressed: to.isEmpty ? null : onAddStop,
              icon: const Icon(Icons.add_location_alt_outlined, size: 18),
              label: const Text('إضافة وجهة أخرى'),
            ),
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
    this.trailing,
  });

  final String fieldKey;
  final IconData icon;
  final String label;
  final String value;
  final String hint;
  final VoidCallback onTap;
  final Widget? trailing;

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
            if (trailing != null) trailing!,
            if (trailing == null)
              Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.textTertiary),
          ],
        ),
      ),
    );
  }
}

class _ContactsSection extends ConsumerStatefulWidget {
  const _ContactsSection();

  @override
  ConsumerState<_ContactsSection> createState() => _ContactsSectionState();
}

class _ContactsSectionState extends ConsumerState<_ContactsSection> {
  bool _toDoor = false;
  late final TextEditingController _senderName;
  late final TextEditingController _senderPhone;
  late final TextEditingController _recipientName;
  late final TextEditingController _recipientPhone;

  @override
  void initState() {
    super.initState();
    final ShipmentBookingState d = ref.read(shipBookingProvider);
    _senderName = TextEditingController(text: d.senderName);
    _senderPhone = TextEditingController(text: d.senderPhone);
    _recipientName = TextEditingController(text: d.recipientName);
    _recipientPhone = TextEditingController(text: d.recipientPhone);
  }

  @override
  void dispose() {
    _senderName.dispose();
    _senderPhone.dispose();
    _recipientName.dispose();
    _recipientPhone.dispose();
    super.dispose();
  }

  Future<void> _pickSender() async {
    final PhonebookContact? picked = await showPhonebookPicker(context);
    if (picked == null || !mounted) return;
    final String phone = PhonebookService.normalizeEgyptian(picked.phone);
    _senderName.text = picked.name;
    _senderPhone.text = phone;
    ref.read(shipBookingProvider.notifier).setSenderName(picked.name);
    ref.read(shipBookingProvider.notifier).setSenderPhone(phone);
  }

  Future<void> _pickRecipient() async {
    final PhonebookContact? picked = await showPhonebookPicker(context);
    if (picked == null || !mounted) return;
    final String phone = PhonebookService.normalizeEgyptian(picked.phone);
    _recipientName.text = picked.name;
    _recipientPhone.text = phone;
    ref.read(shipBookingProvider.notifier).setRecipientName(picked.name);
    ref.read(shipBookingProvider.notifier).setRecipientPhone(phone);
  }

  @override
  Widget build(BuildContext context) {
    final ShipmentBookingState draft = ref.watch(shipBookingProvider);
    final ShipmentBookingController c = ref.read(shipBookingProvider.notifier);
    return AppCard(
      semanticLabel: 'بيانات المرسل والمستلم',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('بيانات المرسل', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          AppTextField(
            fieldKey: const ValueKey<String>('ship-sender-name'),
            label: 'اسم المرسل',
            controller: _senderName,
            onChanged: c.setSenderName,
          ),
          AppSpacing.h8,
          AppTextField(
            fieldKey: const ValueKey<String>('ship-sender-phone'),
            label: 'جوال المرسل',
            controller: _senderPhone,
            keyboardType: TextInputType.phone,
            suffix: IconButton(
              key: const ValueKey<String>('ship-sender-phonebook'),
              icon: const Icon(Icons.contacts_rounded, size: 18),
              onPressed: _pickSender,
            ),
            onChanged: c.setSenderPhone,
          ),
          AppSpacing.h12,
          Text('بيانات المستلم', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          AppTextField(
            fieldKey: const ValueKey<String>('ship-recipient-name'),
            label: 'اسم المستلم',
            controller: _recipientName,
            onChanged: c.setRecipientName,
          ),
          AppSpacing.h8,
          AppTextField(
            fieldKey: const ValueKey<String>('ship-recipient-phone'),
            label: 'جوال المستلم',
            controller: _recipientPhone,
            keyboardType: TextInputType.phone,
            suffix: IconButton(
              key: const ValueKey<String>('ship-recipient-phonebook'),
              icon: const Icon(Icons.contacts_rounded, size: 18),
              onPressed: _pickRecipient,
            ),
            onChanged: c.setRecipientPhone,
          ),
          AppSpacing.h12,
          Text('تفاصيل عنوان التسليم', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: ChoiceChip(
                  key: const ValueKey<String>('ship-delivery-building'),
                  label: const Text('إلى المبنى'),
                  selected: !_toDoor,
                  onSelected: (_) => setState(() => _toDoor = false),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: ChoiceChip(
                  key: const ValueKey<String>('ship-delivery-door'),
                  label: const Text('إلى باب الشقة'),
                  selected: _toDoor,
                  onSelected: (_) => setState(() => _toDoor = true),
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          AppTextField(
            fieldKey: const ValueKey<String>('ship-building'),
            label: 'رقم المبنى/العمارة',
            initialValue: draft.building,
            onChanged: c.setBuilding,
          ),
          if (_toDoor) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Expanded(
                  child: AppTextField(
                    fieldKey: const ValueKey<String>('ship-floor'),
                    label: 'الدور',
                    initialValue: draft.floor,
                    onChanged: c.setFloor,
                  ),
                ),
                AppSpacing.w8,
                Expanded(
                  child: AppTextField(
                    fieldKey: const ValueKey<String>('ship-apartment'),
                    label: 'رقم الشقة',
                    initialValue: draft.apartment,
                    onChanged: c.setApartment,
                  ),
                ),
              ],
            ),
          ],
          AppSpacing.h8,
          AppTextField(
            fieldKey: const ValueKey<String>('ship-package-description'),
            label: 'وصف الشحنة',
            hint: 'شنطة ورق، أكل، هدية… الكابتن بيشوف الوصف ده قبل ما يقبل.',
            initialValue: draft.packageDescription,
            maxLines: 2,
            onChanged: c.setPackageDescription,
          ),
          AppSpacing.h8,
          AppTextField(
            fieldKey: const ValueKey<String>('ship-delivery-notes'),
            label: 'ملاحظات للمندوب',
            initialValue: draft.deliveryNotes,
            maxLines: 3,
            onChanged: c.setDeliveryNotes,
          ),
        ],
      ),
    );
  }
}

class _VehicleSelector extends ConsumerWidget {
  const _VehicleSelector({required this.tier});

  final RideTier tier;

  /// This card's own price, or null when it cannot be worked out — the tile
  /// says so instead of showing a blank or a zero that reads as free.
  static double? _priceOf(
    ShipPricingCalculator calculator,
    ShipVehicle vehicle,
    ShipmentBookingState draft,
    double km,
    RideTier tier,
  ) {
    if (!vehicle.priced) return null;
    try {
      return calculator
          .quote(
            vehicle: vehicle,
            size: draft.size,
            distanceKm: km,
            tier: tier,
            addOnKeys: draft.addOnKeys,
          )
          .total;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<ShipVehicle> vehicles = ref.watch(shipVehiclesProvider);
    final ShipVehicle? selected = ref.watch(shipVehicleProvider);
    final ShipPricingCalculator calculator = ref.watch(shipPricingProvider);
    final ShipmentBookingState draft = ref.watch(shipBookingProvider);
    final double km = ref.watch(shipDistanceProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(context.l10n.t('shipChooseVehicle'), style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h8,
        for (final ShipVehicle vehicle in vehicles) ...<Widget>[
          _VehicleTile(
            vehicle: vehicle,
            selected: selected?.key == vehicle.key,
            price: _priceOf(calculator, vehicle, draft, km, tier),
            onTap: () => ref.read(shipBookingProvider.notifier).selectVehicle(vehicle.key),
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

  final ShipVehicle vehicle;
  final bool selected;
  final double? price;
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
        key: ValueKey<String>('ship-vehicle-${vehicle.key}'),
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
              color: selected ? AppColors.onPrimary : AppColors.primary,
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
                  'حمولة حتى ${vehicle.maxWeightKg} كجم',
                  style: AppTextStyles.micro9(AppColors.textTertiary),
                ),
              ],
            ),
          ),
          AppSpacing.w12,
          price == null
              ? Text(
                  context.l10n.t('shipPriceUnavailable'),
                  key: ValueKey<String>('ship-vehicle-price-${vehicle.key}'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                )
              : Text(
                  context.l10n.t('shipVehiclePrice', <String, Object?>{
                    'price': price!.fmt(0),
                  }),
                  key: ValueKey<String>('ship-vehicle-price-${vehicle.key}'),
                  style: AppTextStyles.h4(AppColors.primaryDeep),
                ),
        ],
      ),
    );
  }
}

class _AddOnsPicker extends ConsumerWidget {
  const _AddOnsPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<ShipmentAddOn> addOns = ref.watch(shipAddOnsProvider);
    final Set<String> selected = ref.watch(shipBookingProvider).addOnKeys;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('خدمات إضافية', style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h8,
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s4),
          child: Column(
            children: <Widget>[
              for (final ShipmentAddOn addOn in addOns)
                Semantics(
                  label: '${addOn.label} — ${addOn.description}',
                  // The card paints its own DecoratedBox; without its own
                  // Material the ListTile asserts about invisible ink splashes.
                  child: Material(
                    type: MaterialType.transparency,
                    child: CheckboxListTile(
                      key: ValueKey<String>('ship-addon-${addOn.key}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: selected.contains(addOn.key),
                      onChanged: (_) => ref.read(shipBookingProvider.notifier).toggleAddOn(addOn.key),
                      secondary: Icon(addOn.icon, size: 20, color: AppColors.primary),
                      title: Text(addOn.label, style: AppTextStyles.body13()),
                      subtitle: Text(
                        addOn.description,
                        style: AppTextStyles.micro9(AppColors.textSecondary),
                      ),
                      controlAffinity: ListTileControlAffinity.trailing,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SchedulePicker extends StatelessWidget {
  const _SchedulePicker({
    required this.mode,
    required this.scheduledAt,
    required this.slot,
    required this.onNow,
    required this.onScheduled,
    required this.onPickDate,
    required this.onSlot,
  });

  final ShipScheduleMode mode;
  final DateTime? scheduledAt;
  final int? slot;
  final VoidCallback onNow;
  final VoidCallback onScheduled;
  final VoidCallback onPickDate;
  final ValueChanged<int> onSlot;

  static const List<String> _labels = <String>['٩ ص — ١٢ م', '١٢ م — ٤ م', '٤ م — ٨ م'];

  @override
  Widget build(BuildContext context) {
    final bool scheduled = mode == ShipScheduleMode.scheduled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('موعد الاستلام', style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h8,
        Row(
          children: <Widget>[
            Expanded(
              child: ChoiceChip(
                key: const ValueKey<String>('ship-schedule-now'),
                label: const Text('الآن'),
                selected: !scheduled,
                onSelected: (_) => onNow(),
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: ChoiceChip(
                key: const ValueKey<String>('ship-schedule-later'),
                label: const Text('مجدول'),
                selected: scheduled,
                onSelected: (_) => onScheduled(),
              ),
            ),
          ],
        ),
        if (scheduled) ...<Widget>[
          AppSpacing.h8,
          InkWell(
            key: const ValueKey<String>('ship-schedule-date'),
            onTap: onPickDate,
            borderRadius: AppRadius.mdAll,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
              child: Row(
                children: <Widget>[
                  Icon(Icons.event_rounded, size: 18, color: AppColors.primary),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      scheduledAt == null ? 'اختر التاريخ' : _dateLabel(scheduledAt!),
                      key: const ValueKey<String>('ship-schedule-date-label'),
                      style: AppTextStyles.body13(
                        scheduledAt == null ? AppColors.textTertiary : AppColors.textPrimary,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.textTertiary),
                ],
              ),
            ),
          ),
          Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s8,
            children: <Widget>[
              for (int i = 0; i < _labels.length; i++)
                ChoiceChip(
                  key: ValueKey<String>('ship-schedule-slot-$i'),
                  label: Text(_labels[i]),
                  selected: slot == i,
                  onSelected: (_) => onSlot(i),
                ),
            ],
          ),
        ],
      ],
    );
  }

  String _dateLabel(DateTime date) {
    final String day = date.day.toString().padLeft(2, '0');
    final String month = date.month.toString().padLeft(2, '0');
    final String hour = date.hour.toString().padLeft(2, '0');
    return '$day/$month/${date.year} — $hour:00';
  }
}

/// The Step 5 selector when `payment_selector_enabled` is on, otherwise three
/// built-in chips so a rider is never stuck with a disabled CTA.
class _PaymentSection extends ConsumerWidget {
  static const List<PaymentMethodOption> _fallback = <PaymentMethodOption>[
    PaymentMethodOption('cash', 'كاش', Icons.payments_rounded),
    PaymentMethodOption('wallet', 'المحفظة', Icons.account_balance_wallet_rounded),
    PaymentMethodOption('visa', 'فيزا', Icons.credit_card_rounded),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ShipmentBookingState draft = ref.watch(shipBookingProvider);
    final ShipmentBookingController controller = ref.read(shipBookingProvider.notifier);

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
                key: ValueKey<String>('ship-payment-${option.code}'),
                avatar: Icon(
                  option.icon,
                  size: 16,
                  color: draft.paymentMethod == option.code ? AppColors.onPrimary : AppColors.primary,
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

/// Who settles the freight value (0054).
///
/// This is deliberately separate from the method selector above: a rider may pay
/// the platform by InstaPay today, while the captain still settles the freight
/// from their wallet (or collects it in cash from the recipient).
class _SettlementSection extends ConsumerWidget {
  const _SettlementSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ShipmentBookingState draft = ref.watch(shipBookingProvider);
    final ShipQuote? quote = ref.watch(shipQuoteProvider);
    final ShipmentBookingController controller = ref.read(shipBookingProvider.notifier);
    final bool cod = draft.paymentChannel == ShipmentPaymentChannel.cod;
    // Cash on delivery is only real when the platform accepts cash. Until the
    // settings row answers (loading/offline) keep the option, so a slow request
    // never hides a method the admin did enable.
    final PaymentMethodsSnapshot? methods =
        ref.watch(paymentMethodsProvider).valueOrNull;
    final bool cashEnabled = methods?.isEnabled('cash') ?? true;

    if (!cashEnabled && cod) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        controller.setPaymentChannel(ShipmentPaymentChannel.wallet);
      });
    }

    return AppCard(
      semanticLabel: 'من يدفع قيمة الشحنة',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('من يدفع قيمة الشحنة؟', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          Material(
            type: MaterialType.transparency,
            child: RadioGroup<ShipmentPaymentChannel>(
              groupValue: draft.paymentChannel,
              onChanged: (ShipmentPaymentChannel? value) {
                if (value != null) controller.setPaymentChannel(value);
              },
              child: Column(
                children: <Widget>[
                  const RadioListTile<ShipmentPaymentChannel>(
                    key: ValueKey<String>('ship-settlement-wallet'),
                    value: ShipmentPaymentChannel.wallet,
                    title: Text('محفظة الكابتن'),
                    subtitle: Text('يدفع الكابتن قيمة الشحنة للمنصة عند القبول'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                  if (cashEnabled)
                    const RadioListTile<ShipmentPaymentChannel>(
                      key: ValueKey<String>('ship-settlement-cod'),
                      value: ShipmentPaymentChannel.cod,
                      title: Text('الدفع عند الاستلام (COD)'),
                      subtitle: Text('يدفع المستلم للمندوب نقدًا عند التسليم'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                ],
              ),
            ),
          ),
          if (cod && quote != null) ...<Widget>[
            AppSpacing.h8,
            Text(
              'سيدفع المستلم ${quote.total.fmt(0)} ج للمندوب عند التسليم',
              key: const ValueKey<String>('ship-settlement-note'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({required this.quote, required this.vehicle, this.declaredValue = 0});

  final ShipQuote quote;
  final ShipVehicle? vehicle;
  final double declaredValue;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      semanticLabel: 'تفاصيل سعر الشحن',
      child: Column(
        key: const ValueKey<String>('ship-price-card'),
        children: <Widget>[
          if (declaredValue > 0) _line('قيمة الشحنة (للتأمين)', declaredValue),
          _line('حجم الشحنة', quote.sizeFee),
          _line(
            'المسافة (${quote.distanceKm.fmt(1)} كم)${vehicle == null ? '' : ' — ${vehicle!.label}'}',
            quote.distanceFee,
          ),
          _line('معامل الفئة ×${quote.tierMultiplier.fmt(1)}', null),
          if (quote.minimumTopUp > 0)
            _line(context.l10n.t('shipMinimumFareTopUp'), quote.minimumTopUp),
          if (quote.hasAddOns) _line('خدمات إضافية', quote.addOnsFee),
          if (quote.codFee > 0) _line('رسوم التحصيل (1%)', quote.codFee),
          _line('رسوم الخدمة', quote.serviceFee),
          const Divider(height: AppSpacing.s20),
          Row(
            children: <Widget>[
              Expanded(child: Text('الإجمالي', style: AppTextStyles.h3(AppColors.textPrimary))),
              Text(
                '${quote.total.fmt(0)} ج',
                key: const ValueKey<String>('ship-total'),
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
              amount == null ? '' : '${amount.fmt(0)} ج',
              style: AppTextStyles.body13(),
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

  final ShipQuote? quote;
  final bool enabled;
  final bool loading;
  final String? hint;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final String label = quote == null
        ? 'اطلب الشحن'
        : 'اطلب الشحن ${quote!.total.fmt(0)} ج';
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
            key: const ValueKey<String>('ship-cta'),
            label: label,
            icon: Icons.local_shipping_rounded,
            enabled: enabled,
            loading: loading,
            onPressed: onPressed,
            semanticLabel: 'اطلب الشحن',
          ),
          if (!enabled && hint != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              hint!,
              key: const ValueKey<String>('ship-cta-hint'),
              style: AppTextStyles.micro9(AppColors.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}


class _DeclaredValueSection extends ConsumerStatefulWidget {
  const _DeclaredValueSection();

  @override
  ConsumerState<_DeclaredValueSection> createState() => _DeclaredValueSectionState();
}

class _DeclaredValueSectionState extends ConsumerState<_DeclaredValueSection> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final double v = ref.read(shipBookingProvider).declaredValue;
    _controller = TextEditingController(
      text: v > 0 ? v.fmt(0) : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ShipmentBookingController c = ref.read(shipBookingProvider.notifier);
    return AppCard(
      semanticLabel: 'قيمة الشحنة',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('قيمة الشحنة (للتأمين)', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          AppTextField(
            fieldKey: const ValueKey<String>('ship-declared-value'),
            label: 'قيمة البضاعة (ج)',
            controller: _controller,
            keyboardType: TextInputType.number,
            onChanged: (String v) {
              final double? parsed = double.tryParse(v.trim());
              c.setDeclaredValue(parsed ?? 0);
            },
          ),
          AppSpacing.h4,
          Text(
            'أدخل قيمة البضاعة لاحتساب التأمين (حتى 5000 ج تغطية مجانية).',
            style: AppTextStyles.micro9(AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Visual 3-step indicator for the booking form (map → shipment → payment).

