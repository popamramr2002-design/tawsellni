import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/router/routes.dart';
import '../../../core/services/phonebook_service.dart';
import '../../../core/services/saved_places_service.dart';
import '../../../core/utils/bidi.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/location_permission_dialog.dart';
import '../../../core/widgets/phonebook_picker.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/tier_badge.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../safety/data/safety_settings.dart';
import '../../safety/providers/safety_providers.dart';
import '../../safety/widgets/female_captain_banner.dart';
import '../../wallet/presentation/widgets/payment_method_selector.dart';
import '../../rider_orders/data/vehicle_options.dart';
import '../../rider_orders/presentation/providers/order_providers.dart'
    show catalogRefreshTickProvider;
import '../data/ride_repository.dart';
import '../data/ride_zone_settings.dart';
import '../domain/entities/ride_models.dart';
import '../domain/ride_pricing.dart';
import '../domain/ride_vehicles.dart';
import '../providers/ride_providers.dart';
import '../../vehicles/domain/entities/vehicle_type.dart';
import '../../vehicles/presentation/providers/vehicle_type_providers.dart';
import 'widgets/location_picker_sheet.dart';
import 'widgets/ride_map.dart';
import '../../../core/services/location_service.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../auth/presentation/providers/auth_controller.dart' show guestModeProvider, guestInfoProvider, GuestInfo;
import '../../../core/format/numbers.dart';
import '../../../core/utils/phone_input.dart';
import 'package:flutter/services.dart';

/// `/ride` — the booking screen.
class RideBookingScreen extends ConsumerStatefulWidget {
  const RideBookingScreen({
    super.key,
    this.referenceId = '',
    this.mode = RideMode.any,
    this.forSomeoneElse = false,
  });

  final bool forSomeoneElse;

  static const String screenKey = 'ride-booking-screen';

  final String referenceId;
  final RideMode mode;

  @override
  ConsumerState<RideBookingScreen> createState() => _RideBookingScreenState();
}

class _RideBookingScreenState extends ConsumerState<RideBookingScreen> {
  /// The note field's limit, quoted in its hint as well as enforced here.
  static const int _notesMaxLength = 200;

  bool _submitting = false;

  /// The booking is three steps instead of one long scroll: the trip, the
  /// vehicle, then a summary she can read before she pays for anything.
  /// 0 = الرحلة، 1 = العربية، 2 = التأكيد.
  int _step = 0;

  static const int _lastStep = 2;

  /// «الحجز لشخص آخر» — off by default, so a normal booking is unchanged.
  bool _forSomeoneElse = false;

  @override
  void initState() {
    super.initState();
    _forSomeoneElse = widget.forSomeoneElse;
    unawaited(_refreshVisibility());
  }

  /// The booking screen can stay in the navigation stack while the admin hides
  /// a service, scope or vehicle. Read the decision when it opens again.
  Future<void> _refreshVisibility() async {
    await VehicleOptionsSettings.applyRemote();
    if (!mounted) return;
    ref.read(catalogRefreshTickProvider.notifier).state++;
  }

  /// «موعد الرحلة» — optional; a set time stores `requests.scheduled_at`.
  DateTime? _scheduledAt;

  late RideMode _mode = widget.mode;
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _guestNameController = TextEditingController();
  final TextEditingController _guestPhoneController = TextEditingController();

  @override
  void dispose() {
    _notesController.dispose();
    _guestNameController.dispose();
    _guestPhoneController.dispose();
    super.dispose();
  }

  void _setMode(RideMode mode) {
    if (mode == _mode) return;
    // Changing the mode resets the draft, so the trip step is where she has to
    // be afterwards — never a summary of a route that no longer exists.
    setState(() {
      _mode = mode;
      _step = 0;
    });
    ref.read(rideBookingProvider.notifier).reset();
  }

  @override
  Widget build(BuildContext context) {
    final RideBookingState draft = ref.watch(rideBookingProvider);
    final bool isGuest = ref.watch(guestModeProvider);
    final GuestInfo? guestInfo = ref.watch(guestInfoProvider);
    if (isGuest && guestInfo != null) {
      if (_guestNameController.text.trim().isEmpty) {
        _guestNameController.text = guestInfo.name;
      }
      if (_guestPhoneController.text.trim().isEmpty) {
        _guestPhoneController.text = guestInfo.phone;
      }
      if (!_forSomeoneElse) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _forSomeoneElse = true);
        });
      }
    }
    final RideTier? tier = ref.watch(bookingModeTierProvider(_mode));
    final RideQuote? quote = ref.watch(bookingModeQuoteProvider(_mode));
    final Object? pricingError = ref.watch(pricingRulesProvider).error;
    final RideVehicle? vehicle = ref.watch(bookingModeVehicleProvider(_mode));
    final List<RideVehicle> modeVehicles = ref.watch(bookingModeVehiclesProvider(_mode));
    // One number for the ride: the server's fare is what the summary and the
    // button commit to as well as what the price card shows, so the rider is
    // never quoted 64 on one step and 73 on the next.
    final double? serverFare = ref.watch(serverFareProvider(_mode)).valueOrNull;
    // «خارج المدينة» appears only when its fleet exists, so a switch that
    // hides it cannot claim it. «داخل المدينة» is always shown first.
    // The switch is a product choice, not a claim about the data: it stays while
    // the panel's rows are still loading, and disappears only when the panel
    // genuinely offers nothing for that zone. Reading the cards instead would
    // hide the switch on every cold start, which is what the golden caught.
    final AsyncValue<List<ServiceVehicleType>> interOffers =
        ref.watch(serviceVehicleTypesProvider('intercity'));
    final AsyncValue<List<ServiceVehicleType>> intraOffers =
        ref.watch(serviceVehicleTypesProvider('inside_city'));
    final bool hasInterVehicles =
        !interOffers.hasValue || (interOffers.valueOrNull ?? const <ServiceVehicleType>[]).isNotEmpty;
    final bool hasIntraVehicles =
        !intraOffers.hasValue || (intraOffers.valueOrNull ?? const <ServiceVehicleType>[]).isNotEmpty;

    final bool forSomeoneElse = _forSomeoneElse || isGuest;
    final String guestName = _guestNameController.text.trim();
    final String guestPhone = _guestPhoneController.text.trim();
    final bool guestReady = !forSomeoneElse ||
        (guestName.isNotEmpty && egyptianPhoneError(guestPhone) == null);
    // A class with no fare of its own cannot be booked: the number the rider
    // would commit to would belong to a different class.
    final bool vehiclePriced = vehicle?.fareKnown ?? false;
    final bool canOrder = draft.hasRoute &&
        draft.paymentMethod != null &&
        vehicle != null &&
        vehiclePriced &&
        guestReady;
    final double routeKm = ref.watch(bookingDistanceProvider);
    final RideTier? zoneTier =
        draft.hasRoute ? ref.watch(bookingModeTierProvider(_mode)) : null;
    const String title = 'توصيل';

    final bool onLastStep = _step == _lastStep;
    final bool routeReady = draft.hasRoute;
    final bool vehicleReady = vehicle != null && draft.paymentMethod != null;
    final bool ctaEnabled =
        onLastStep ? canOrder : (_step == 0 ? routeReady : vehicleReady);
    final String? ctaHint = onLastStep
        ? (vehiclePriced
            ? _ctaHint(draft)
            : context.l10n.t('priceNotSet'))
        : (_step == 0
            ? _routeHint(draft)
            : (vehicleReady ? null : context.l10n.t('ridePickVehicle')));

    return ServiceScaffold(
      serviceId: 'ride_${_mode.name}',
      title: title,
      screenKey: const ValueKey<String>(RideBookingScreen.screenKey),
      actions: <Widget>[
        IconButton(
          key: const Key('ride-guest-btn'),
          icon: Badge(
            isLabelVisible: forSomeoneElse,
            backgroundColor: AppColors.accent,
            child: Icon(Icons.person_add_alt_1_rounded, color: AppColors.primary),
          ),
          tooltip: context.l10n.t('guestSectionTitle'),
          onPressed: _openGuestSheet,
        ),
        IconButton(
          icon: Icon(Icons.shield_outlined, color: AppColors.primary),
          tooltip: context.l10n.t('safetyAndPrivacy'),
          onPressed: () => context.pushSafetySettings(),
          key: const Key('ride-safety-btn'),
        ),
      ],
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: AppSpacing.page,
                children: <Widget>[
                  if (_step == 0) ...<Widget>[
                    Stack(
                      children: <Widget>[
                        RideMap(from: draft.from, to: draft.to, height: 220, interactive: true),
                        Positioned(
                          bottom: AppSpacing.s12,
                          right: AppSpacing.s12,
                          child: FloatingActionButton.small(
                            onPressed: () => _centerOnMyLocation(context, ref),
                            backgroundColor: AppColors.surface,
                            elevation: 2,
                            child: Icon(Icons.my_location, color: AppColors.primary),
                            key: const Key('ride-my-location-fab'),
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.h12,
                    _ModeToggle(
                      mode: _mode,
                      showIntra: hasIntraVehicles,
                      showInter: hasInterVehicles,
                      onChanged: _setMode,
                    ),
                    AppSpacing.h16,
                  ],
                  _StepBar(
                    step: _step,
                    onBack: _step == 0 ? null : () => setState(() => _step -= 1),
                  ),
                  AppSpacing.h16,
                  if (_step == 0) ...<Widget>[
                    _RouteCard(
                      from: draft.from,
                      to: draft.to,
                      stops: draft.stops,
                      distanceKm: routeKm,
                      zoneTier: zoneTier,
                      onPickFrom: () => _pick(isFrom: true),
                      onPickTo: () => _pick(isFrom: false),
                      onSwap: _swapRoute,
                      onAddStop: _addStop,
                      onEditStop: _editStop,
                      onRemoveStop: _removeStop,
                    ),
                    _QuickPlacesRow(onSelected: _applySavedPlace),
                    AppSpacing.h12,
                    _ScheduleButton(
                      scheduledAt: _scheduledAt,
                      onPick: _pickSchedule,
                      onClear: () => setState(() => _scheduledAt = null),
                    ),
                    if (forSomeoneElse && guestName.isNotEmpty) ...<Widget>[
                      AppSpacing.h8,
                      Row(
                        key: const ValueKey<String>('ride-guest-summary'),
                        children: <Widget>[
                          Icon(Icons.person_add_alt_1_rounded,
                              size: 16, color: AppColors.primary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              context.l10n.t('rideGuestBookingName', <String, Object?>{
                                'name': guestName,
                              }),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                          ),
                          TextButton(
                            onPressed: _openGuestSheet,
                            child: Text(context.l10n.t('editShort')),
                          ),
                        ],
                      ),
                    ],
                    AppSpacing.h12,
                    TextField(
                      controller: _notesController,
                      maxLines: 2,
                      maxLength: _notesMaxLength,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: context.l10n.t('notesForCaptain'),
                        hintText: context.l10n.t('notesHint',
                            <String, Object?>{'n': Numbers.number(_notesMaxLength)}),
                        prefixIcon: const Icon(Icons.note_outlined),
                        suffixIcon: _notesController.text.trim().isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _notesController.clear();
                                  setState(() {});
                                },
                              ),
                      ),
                    ),
                    AppSpacing.h12,
                    FemaleCaptainBanner(
                      from: draft.from,
                      enabled: ref.watch(safetyControllerProvider)
                          .isOn(SafetyToggle.femaleDriverOnly),
                    ),
                  ],
                  if (_step == 1) ...<Widget>[
                    if (tier != null) ...<Widget>[
                      Row(
                        children: <Widget>[
                          TierBadge.tier(tier),
                          AppSpacing.w12,
                          Expanded(
                            child: Text(
                              getEtaText(tier,
                                  distanceKm: ref.watch(bookingDistanceProvider)),
                              key: const ValueKey<String>('ride-eta'),
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.h16,
                    ],
                    if (tier != null && modeVehicles.isEmpty)
                      AppCard(
                        key: const ValueKey<String>('ride-no-vehicles'),
                        color: AppColors.primarySoft,
                        borderColor: AppColors.primarySoft,
                        child: Text(
                          context.l10n.t('rideNoVehicles'),
                          style: AppTextStyles.body13(),
                        ),
                      ),
                    if (tier != null && modeVehicles.isNotEmpty)
                      _VehicleSelectorHorizontal(mode: _mode),
                    if (tier != null) AppSpacing.h16,
                    _CompactPaymentRow(),
                    if (quote != null) ...<Widget>[
                      AppSpacing.h16,
                      // The number the server will charge, not the device's
                      // estimate: the card and the charge must be one number.
                      _PriceCard(
                        quote: quote,
                        vehicle: vehicle,
                        serverTotal: serverFare,
                      ),
                    ] else if (pricingError != null) ...<Widget>[
                      AppSpacing.h16,
                      // A fare is a number about money. When the panel's rules
                      // did not load there is no price to show, and a built-in
                      // one would be a promise the app cannot keep, so the card
                      // names the failure and offers the retry.
                      ErrorState(
                        message: AppErrors.message(pricingError, context.l10n),
                        onRetry: () => ref.invalidate(pricingRulesProvider),
                      ),
                    ],
                  ],
                  if (_step == 2) ...<Widget>[
                    _SummaryCard(
                      from: draft.from,
                      to: draft.to,
                      stopCount: draft.stops.length,
                      vehicle: vehicle,
                      quote: quote,
                      serverTotal: serverFare,
                      scheduledAt: _scheduledAt,
                      guestName: forSomeoneElse && guestName.isNotEmpty ? guestName : null,
                    ),
                  ],
                  const SizedBox(height: 100),
                ],
              ),
            ),
            _StickyCta(
              quote: quote,
              serverTotal: serverFare,
              label: onLastStep ? null : context.l10n.t('rideNext'),
              enabled: ctaEnabled,
              loading: _submitting,
              scheduled: _scheduledAt != null && onLastStep,
              hint: ctaHint,
              onPressed: !ctaEnabled
                  ? null
                  : (onLastStep ? _submit : () => setState(() => _step += 1)),
            ),
          ],
        ),
      ),
    );
  }

  /// Names the first field the form still needs, in the order it reads them.
  ///
  /// A reason that names a field the rider has already filled sends them back
  /// to it, which is worse than saying nothing: with the destination set and the
  /// pickup empty, «اختر الوجهة أولًا» pointed at the one line that was done.
  String? _routeHint(RideBookingState draft) {
    if (draft.from.isEmpty) return context.l10n.t('ridePickPickup');
    if (draft.to.isEmpty) return context.l10n.t('ridePickDestination');
    return null;
  }

  String? _ctaHint(RideBookingState draft) {
    final String? routeHint = _routeHint(draft);
    if (routeHint != null) return routeHint;
    if (draft.paymentMethod == null) return context.l10n.t('ridePickPayment');
    return null;
  }

  void _swapRoute() {
    final RideBookingState draft = ref.read(rideBookingProvider);
    final RideBookingController controller = ref.read(rideBookingProvider.notifier);
    controller.setFrom(draft.to);
    controller.setTo(draft.from);
  }

  Future<void> _addStop() async {
    final RideBookingState draft = ref.read(rideBookingProvider);
    final RidePlace origin = draft.stops.isEmpty ? draft.to : draft.stops.last;
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: 'إضافة وجهة',
      mode: switch (_mode) {
        RideMode.any => LocationPickerMode.any,
        RideMode.intra => LocationPickerMode.intra,
        RideMode.inter => LocationPickerMode.inter,
      },
      origin: origin.isEmpty ? null : origin,
    );
    if (place == null || !mounted) return;
    ref.read(rideBookingProvider.notifier).addStop(place);
  }

  Future<void> _editStop(int index) async {
    final RideBookingState draft = ref.read(rideBookingProvider);
    if (index < 0 || index >= draft.stops.length) return;
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: 'تعديل الوجهة',
      mode: switch (_mode) {
        RideMode.any => LocationPickerMode.any,
        RideMode.intra => LocationPickerMode.intra,
        RideMode.inter => LocationPickerMode.inter,
      },
      origin: draft.stops[index],
    );
    if (place == null || !mounted) return;
    ref.read(rideBookingProvider.notifier).setStop(index, place);
  }

  void _removeStop(int index) {
    ref.read(rideBookingProvider.notifier).removeStop(index);
  }

  void _applySavedPlace(SavedPlace place) {
    ref.read(rideBookingProvider.notifier).setTo(
          RidePlace(
            label: place.address.trim().isEmpty ? place.label : place.address,
            lat: place.lat,
            lng: place.lng,
          ),
        );
  }

  /// «موعد الرحلة»: date + time pickers, at least 10 minutes ahead.
  Future<void> _pickSchedule() async {
    final DateTime now = DateTime.now();
    final int leadMinutes = RideZoneSettings.minScheduleMinutes;
    final int maxDays = RideZoneSettings.maxScheduleDays;
    final DateTime initial = _scheduledAt ?? now.add(Duration(minutes: leadMinutes + 20));
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(Duration(days: maxDays)),
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final DateTime chosen =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (chosen.isBefore(now.add(Duration(minutes: leadMinutes)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ride-schedule-error'),
          content: Text(context.l10n.t('rideScheduleInvalid',
                  <String, Object?>{
                    'n': Numbers.number(RideZoneSettings.minScheduleMinutes),
                  })),
        ),
      );
      return;
    }
    setState(() => _scheduledAt = chosen);
  }

  Future<void> _centerOnMyLocation(BuildContext context, WidgetRef ref) async {
    final LocationService service = ref.read(locationServiceProvider);
    try {
      if (!await ensureLocationAccess(context, service)) return;
      final GeoPoint pos = await service.currentPosition();
      ref.read(rideBookingProvider.notifier).setFrom(
            RidePlace(label: pos.address, lat: pos.lat, lng: pos.lng),
          );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ride-location-error'),
          content: Text(context.l10n.t('picker_location_failed')),
        ),
      );
    }
  }

  /// «الحجز لشخص آخر» moved off the form: one toolbar button opens this sheet,
  /// so the booking screen keeps the route, the schedule and the fare only.
  Future<void> _openGuestSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext inner, void Function(void Function()) setSheetState) {
          void refresh() {
            if (mounted) setState(() {});
            if (sheetContext.mounted) setSheetState(() {});
          }

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(inner).bottom),
            child: Container(
              key: const ValueKey<String>('ride-guest-sheet'),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(AppSpacing.s24)),
              ),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s12,
                AppSpacing.s16,
                AppSpacing.s16,
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: _GuestSection(
                    enabled: _forSomeoneElse,
                    nameController: _guestNameController,
                    phoneController: _guestPhoneController,
                    onToggle: (bool enabled) {
                      setState(() => _forSomeoneElse = enabled);
                      setSheetState(() {});
                    },
                    onPickContact: () async {
                      await _pickGuestContact();
                      refresh();
                    },
                    onChanged: refresh,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  /// Reads the phonebook once and prefills the guest rider: name + number.
  /// A refused permission is handled by the picker itself (retry / settings).
  Future<void> _pickGuestContact() async {
    final PhonebookContact? picked = await showPhonebookPicker(context);
    if (picked == null || !mounted) return;
    setState(() {
      _forSomeoneElse = true;
      _guestNameController.text = picked.name;
      _guestPhoneController.text = PhonebookService.normalizeEgyptian(picked.phone);
    });
  }

  void _showGuestError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        key: const ValueKey<String>('ride-guest-error'),
        content: Text(message),
      ),
    );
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
    if (quote == null || vehicle == null || !draft.hasRoute) {
      // Without a quote the tap used to do nothing at all. When the reason is a
      // pricing read that failed, the rider is told which failure it was.
      final Object? pricingError = ref.read(pricingRulesProvider).error;
      if (pricingError != null) {
        showAppSnack(context, AppErrors.message(pricingError, context.l10n), error: true);
      }
      return;
    }

    final bool isGuest = ref.read(guestModeProvider);
    final GuestInfo? guestInfo = ref.read(guestInfoProvider);
    final bool forSomeoneElse = _forSomeoneElse || isGuest;
    String guestName = _guestNameController.text.trim();
    String guestPhone = _guestPhoneController.text.trim();
    if (isGuest && guestInfo != null) {
      if (guestName.isEmpty) guestName = guestInfo.name;
      if (guestPhone.isEmpty) guestPhone = guestInfo.phone;
    }
    if (forSomeoneElse) {
      if (guestName.isEmpty) {
        _showGuestError(context.l10n.t('guestNameRequired'));
        return;
      }
      final String? phoneError = egyptianPhoneError(guestPhone);
      if (phoneError != null) {
        _showGuestError(phoneError);
        return;
      }
    }

    setState(() => _submitting = true);
    try {
      final Ride ride = await ref.read(rideRepositoryProvider).requestRide(
            RideBookingDraft(
              from: draft.from,
              to: draft.to,
              stops: draft.stops,
              vehicleKey: vehicle.key,
              vehicleLabel: vehicle.label,
              paymentMethod: draft.paymentMethod ?? 'cash',
              quote: quote,
              notes: _notesController.text.trim().isEmpty
                  ? null
                  : _notesController.text.trim(),
              guestName: forSomeoneElse ? guestName : null,
              guestPhone: forSomeoneElse ? guestPhone : null,
              scheduledAt: _scheduledAt,
            ),
          );
      if (!mounted) return;
      ref.read(rideBookingProvider.notifier).reset();
      _notesController.clear();
      _guestNameController.clear();
      _guestPhoneController.clear();
      setState(() {
        _forSomeoneElse = false;
        _scheduledAt = null;
      });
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

/// «الحجز لشخص آخر» — one switch, a phonebook shortcut and the two fields the
/// captain actually needs. Off by default: the booking is for the account holder.
class _GuestSection extends StatelessWidget {
  const _GuestSection({
    required this.enabled,
    required this.nameController,
    required this.phoneController,
    required this.onToggle,
    required this.onPickContact,
    this.onChanged,
  });

  final bool enabled;
  final TextEditingController nameController;
  final TextEditingController phoneController;
  final ValueChanged<bool> onToggle;
  final VoidCallback onPickContact;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      semanticLabel: context.l10n.t('guestSectionTitle'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              key: const ValueKey<String>('ride-guest-toggle'),
              contentPadding: EdgeInsets.zero,
              value: enabled,
              onChanged: onToggle,
              title: Text(
                context.l10n.t('guestSectionTitle'),
                style: AppTextStyles.body13(),
              ),
              subtitle: Text(
                context.l10n.t('guestSectionSubtitle'),
                style: AppTextStyles.micro9(AppColors.textSecondary),
              ),
            ),
          ),
          if (enabled) ...<Widget>[
            AppSpacing.h8,
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey<String>('ride-guest-pick-contact'),
                onPressed: onPickContact,
                icon: const Icon(Icons.contacts_rounded, size: 18),
                label: Text(context.l10n.t('guestPickContact')),
              ),
            ),
            AppSpacing.h8,
            TextField(
              key: const ValueKey<String>('ride-guest-name'),
              controller: nameController,
              textInputAction: TextInputAction.next,
              onChanged: (_) => onChanged?.call(),
              decoration: InputDecoration(labelText: context.l10n.t('guestNameLabel')),
            ),
            AppSpacing.h8,
            TextField(
              key: const ValueKey<String>('ride-guest-phone'),
              controller: phoneController,
              keyboardType: TextInputType.phone,
              inputFormatters: <TextInputFormatter>[const PhoneDigitsFormatter()],
              textDirection: TextDirection.ltr,
              onChanged: (_) => onChanged?.call(),
              decoration: InputDecoration(
                labelText: context.l10n.t('guestPhoneLabel'),
                hintText: '01xxxxxxxxx',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.from,
    required this.to,
    required this.stops,
    required this.distanceKm,
    required this.zoneTier,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onSwap,
    required this.onAddStop,
    required this.onEditStop,
    required this.onRemoveStop,
  });

  final RidePlace from;
  final RidePlace to;
  final List<RidePlace> stops;
  final double distanceKm;
  final RideTier? zoneTier;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final VoidCallback onSwap;
  final VoidCallback onAddStop;
  final ValueChanged<int> onEditStop;
  final ValueChanged<int> onRemoveStop;

  @override
  Widget build(BuildContext context) {
    final bool canSwap = !from.isEmpty || !to.isEmpty;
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
          for (int i = 0; i < stops.length; i++) ...<Widget>[
            const Divider(height: AppSpacing.s20),
            _PlaceRow(
              fieldKey: 'ride-stop-field-$i',
              icon: Icons.pin_drop_rounded,
              label: 'وجهة ${i + 2}',
              value: stops[i].label,
              hint: 'اختر وجهة',
              onTap: () => onEditStop(i),
              trailing: IconButton(
                key: ValueKey<String>('ride-remove-stop-$i'),
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: () => onRemoveStop(i),
              ),
            ),
          ],
          Row(
            children: <Widget>[
              const Expanded(child: Divider(height: AppSpacing.s20)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const ValueKey<String>('ride-swap-route'),
                    borderRadius: BorderRadius.circular(18),
                    onTap: canSwap ? onSwap : null,
                    child: Tooltip(
                      message: context.l10n.t('rideSwapRoute'),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.swap_vert_rounded,
                          size: 20,
                          color: canSwap ? AppColors.primary : AppColors.textTertiary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const Expanded(child: Divider(height: AppSpacing.s20)),
            ],
          ),
          _PlaceRow(
            fieldKey: 'ride-to-field',
            icon: Icons.place_rounded,
            label: context.l10n.t('rideToLabel'),
            value: to.label,
            hint: context.l10n.t('rideSetDropoff'),
            onTap: onPickTo,
          ),
          if (zoneTier != null && distanceKm > 0) ...<Widget>[
            AppSpacing.h8,
            Container(
              key: const ValueKey<String>('ride-route-summary'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: AppRadius.mdAll,
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.straighten_rounded, size: 16, color: AppColors.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      context.l10n.t('rideDistanceEta', <String, Object?>{
                        'km': distanceKm.fmt(1),
                        'minutes': GeoMath.estimateMinutes(distanceKm).fmt(0),
                      }),
                      key: const ValueKey<String>('ride-distance'),
                      style: AppTextStyles.caption11(AppColors.primaryDeep),
                    ),
                  ),
                  TierBadge.tier(
                    zoneTier!,
                    key: const ValueKey<String>('ride-zone-badge'),
                    label: RideZoneSettings.labelFor(zoneTier!),
                    compact: true,
                    animate: false,
                  ),
                ],
              ),
            ),
          ],
          AppSpacing.h8,
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey<String>('ride-add-stop'),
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

/// «الأماكن المحفوظة» — one tap sets the destination (المنزل، العمل…).
class _QuickPlacesRow extends ConsumerWidget {
  const _QuickPlacesRow({required this.onSelected});

  final ValueChanged<SavedPlace> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<SavedPlace> places =
        ref.watch(savedPlacesProvider).valueOrNull ?? const <SavedPlace>[];
    if (places.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t('rideSavedPlaces'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.s8),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: places.length,
              separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.s8),
              itemBuilder: (BuildContext context, int index) {
                final SavedPlace place = places[index];
                final IconData icon = place.label == SavedPlacesService.homeLabel
                    ? Icons.home_rounded
                    : place.label == SavedPlacesService.workLabel
                        ? Icons.work_rounded
                        : Icons.bookmark_rounded;
                return Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: ValueKey<String>('ride-saved-place-$index'),
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => onSelected(place),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.18),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(icon, size: 16, color: AppColors.primary),
                          const SizedBox(width: 6),
                          Text(
                            place.label,
                            style: AppTextStyles.caption11(AppColors.primaryDeep)
                                .copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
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

/// «جدولة الرحلة» — one compact button instead of a whole card, so the form
/// stays short. Tapping it opens the date/time pickers; once set, the label
/// shows the chosen time and a small clear button cancels it.
class _ScheduleButton extends StatelessWidget {
  const _ScheduleButton({
    required this.scheduledAt,
    required this.onPick,
    required this.onClear,
  });

  final DateTime? scheduledAt;
  final VoidCallback onPick;
  final VoidCallback onClear;

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String formatWhen(DateTime value) =>
      '${value.year}/${_two(value.month)}/${_two(value.day)} - '
      '${_two(value.hour)}:${_two(value.minute)}';

  @override
  Widget build(BuildContext context) {
    final DateTime? at = scheduledAt;
    final bool scheduled = at != null;
    return Row(
      children: <Widget>[
        Expanded(
          child: OutlinedButton.icon(
            key: const ValueKey<String>('ride-schedule-btn'),
            onPressed: onPick,
            icon: Icon(
              scheduled ? Icons.event_available_rounded : Icons.schedule_rounded,
              size: 18,
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: scheduled ? AppColors.primary : AppColors.textPrimary,
              backgroundColor: scheduled ? AppColors.primarySoft : AppColors.surface,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
            label: Text(
              scheduled
                  ? context.l10n.t('rideScheduleLabel', <String, Object?>{
                      'when': formatWhen(at),
                    })
                  : context.l10n.t('rideScheduleTitle'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (scheduled) ...<Widget>[
          const SizedBox(width: AppSpacing.s8),
          IconButton(
            key: const ValueKey<String>('ride-schedule-clear'),
            tooltip: context.l10n.t('cancel'),
            onPressed: onClear,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ],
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
                empty ? hint : ltrIsolate(value),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body13(
                  empty ? AppColors.textTertiary : AppColors.textPrimary,
                ),
              ),
            ),
            if (trailing != null) trailing!,
            Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.textTertiary),
          ],
        ),
      ),
    );
  }
}

/// The «داخل المدينة» / «خارج المدينة» switch.
///
/// A chip is only shown when its fleet exists, so a fleet the admin switched
/// off cannot be selected.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.mode,
    required this.onChanged,
    this.showIntra = true,
    this.showInter = true,
  });

  final RideMode mode;
  final ValueChanged<RideMode> onChanged;
  final bool showIntra;
  final bool showInter;

  @override
  Widget build(BuildContext context) {
    // A chip is added only when its fleet exists, so the rider cannot open
    // a mode with no vehicles.
    final List<Widget> chips = <Widget>[];
    if (showIntra) {
      chips.add(
        Expanded(
          child: _ModeChip(
            key: const ValueKey<String>('ride-mode-intra'),
            label: 'داخل المدينة',
            icon: Icons.location_city_rounded,
            selected: mode != RideMode.inter || !showInter,
            onTap: () => onChanged(RideMode.intra),
          ),
        ),
      );
    }
    if (showInter) {
      if (chips.isNotEmpty) chips.add(AppSpacing.w8);
      chips.add(
        Expanded(
          child: _ModeChip(
            key: const ValueKey<String>('ride-mode-inter'),
            label: 'خارج المدينة',
            icon: Icons.add_road_rounded,
            selected: mode == RideMode.inter,
            onTap: () => onChanged(RideMode.inter),
          ),
        ),
      );
    }
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.s4),
      child: Row(children: chips),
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
            Icon(icon, size: 18, color: selected ? AppColors.onPrimary : AppColors.textSecondary),
            AppSpacing.w8,
            Text(
              label,
              style: AppTextStyles.body13(
                selected ? AppColors.onPrimary : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VehicleSelectorHorizontal extends ConsumerWidget {
  const _VehicleSelectorHorizontal({required this.mode});

  final RideMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<RideVehicle> vehicles = ref.watch(bookingModeVehiclesProvider(mode));
    if (vehicles.isEmpty) return const SizedBox.shrink();
    final RideVehicle? selected = ref.watch(bookingModeVehicleProvider(mode));
    final RideTier? tier = ref.watch(bookingModeTierProvider(mode));
    final RidePricingCalculator calculator = ref.watch(ridePricingCalculatorProvider);
    final double km = ref.watch(bookingDistanceProvider);
    final double surge = ref.watch(surgeRateProvider);
    // A price per vehicle is still a fare. Until the panel's rules are in hand
    // the chips show the vehicle and no number, instead of a default one.
    final bool pricingReady = ref.watch(pricingRulesProvider).hasValue;
    // The number under each class is the one the server will charge, from the
    // same call the total uses. It used to be the device's own arithmetic, so a
    // chip could say 64 while the total under it said 73 for the same ride.
    final Map<String, double?> serverFares =
        ref.watch(serverFaresProvider(mode)).valueOrNull ?? const <String, double?>{};

    // A row whose last card ends exactly at the screen edge reads as "that is
    // all of them": the intra fleet is five classes and three of them filled the
    // width, so «تروسيكل» and «ملاكي» were reachable only by a swipe nobody had
    // a reason to try. Sizing the cards so the next one is partly visible is the
    // affordance, and it keeps the step compact instead of stacking two rows.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double usable = constraints.maxWidth - AppSpacing.s16 * 2;
        final double cardWidth =
            ((usable - AppSpacing.s12 * 2) / 2.4).clamp(96.0, 168.0);
        return SizedBox(
          height: 130,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.s16),
            itemCount: vehicles.length,
            separatorBuilder: (_, __) => SizedBox(width: AppSpacing.s12),
            itemBuilder: (context, index) {
              final RideVehicle v = vehicles[index];
              final bool isSelected = selected?.key == v.key;
              final double price = serverFares[v.key] ??
                  (tier == null || !pricingReady
                      ? 0
                      : calculator.quote(vehicle: v, distanceKm: km, tier: tier, surgeRate: surge).total);
              return GestureDetector(
                key: ValueKey<String>('ride-vehicle-${v.key}'),
                onTap: () => ref.read(rideBookingProvider.notifier).selectVehicle(v.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: cardWidth,
                  padding: EdgeInsets.all(AppSpacing.s12),
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.primary.withValues(alpha: 0.08) : AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected ? AppColors.primary : AppColors.border,
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(v.icon, size: 32, color: isSelected ? AppColors.primary : AppColors.textSecondary),
                      SizedBox(height: AppSpacing.s4),
                      Text(
                        v.label,
                        style: AppTextStyles.caption11(AppColors.primary).copyWith(fontWeight: FontWeight.w700),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (!v.fareKnown) ...<Widget>[
                        SizedBox(height: AppSpacing.s4),
                        Text(
                          context.l10n.t('priceNotSet'),
                          key: ValueKey<String>('ride-vehicle-unpriced-${v.key}'),
                          style: AppTextStyles.micro9(AppColors.textSecondary),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ] else if (pricingReady) ...<Widget>[
                        SizedBox(height: AppSpacing.s4),
                        Text(
                          '${price.fmt(0)} ${context.l10n.t('egp')}',
                          style: AppTextStyles.h4(isSelected ? AppColors.primary : AppColors.textSecondary).copyWith(fontWeight: FontWeight.w800),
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

class _CompactPaymentRow extends ConsumerWidget {
  const _CompactPaymentRow();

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

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.s16),
      child: Column(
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
                    color: draft.paymentMethod == option.code ? AppColors.onPrimary : AppColors.primary,
                  ),
                  label: Text(option.label),
                  selected: draft.paymentMethod == option.code,
                  onSelected: (_) => controller.setPaymentMethod(option.code),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({required this.quote, required this.vehicle, this.serverTotal});

  final RideQuote quote;
  final RideVehicle? vehicle;

  /// The fare the server returns for this route and this class, when it has
  /// answered. When it has, the card shows that number alone: the device's
  /// breakdown is its own arithmetic and no longer adds up to the charge.
  final double? serverTotal;

  @override
  Widget build(BuildContext context) {
    final double? server = serverTotal;
    final double total = server ?? quote.total;
    return AppCard(
      semanticLabel: context.l10n.t('rideFareDetails'),
      child: Column(
        key: const ValueKey<String>('ride-price-card'),
        children: <Widget>[
          if (server == null) ...<Widget>[
          _line(
            context,
            context.l10n.t('rideBaseFare', <String, Object?>{
              'km': quote.distanceKm.fmt(1),
            }),
            quote.base,
          ),
          if (quote.hasSurge) _line(context, context.l10n.t('ridePeak'), quote.surgeAmount),
          _line(
            context,
            context.l10n.t('rideTierMultiplier', <String, Object?>{
              'multiplier': quote.tierMultiplier.fmt(1),
            }),
            null,
          ),
          _line(context, context.l10n.t('rideServiceFee'), quote.serviceFee),
          if (quote.displayGap != 0)
            _line(
              context,
              context.l10n.t('rideRounding'),
              quote.displayGap,
            ),
          _line(
            context,
            context.l10n.t('rideTripDuration', <String, Object?>{
              'minutes': GeoMath.estimateMinutes(quote.distanceKm).fmt(0),
            }),
            null,
          ),
          ],
          const Divider(height: AppSpacing.s20),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(context.l10n.t('rideTotal'), style: AppTextStyles.h3(AppColors.textPrimary)),
              ),
              Text(
                context.l10n.t('ridePriceShort', <String, Object?>{
                  'price': total.fmt(0),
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
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(label, style: AppTextStyles.body13(AppColors.textSecondary)),
            ),
            Text(
              amount == null
                  ? ''
                  : context.l10n.t('ridePriceShort', <String, Object?>{
                      'price': amount.fmt(0),
                    }),
              style: AppTextStyles.body13(),
            ),
          ],
        ),
      );
}

class _StickyCta extends StatelessWidget {
  const _StickyCta({
    required this.quote,
    this.serverTotal,
    required this.enabled,
    required this.loading,
    required this.hint,
    required this.onPressed,
    this.scheduled = false,
    this.label,
  });

  final RideQuote? quote;

  /// The fare the server will charge, when it has answered; the button commits
  /// to this number rather than to the device's estimate.
  final double? serverTotal;
  final bool enabled;
  final bool loading;
  final String? hint;
  final VoidCallback? onPressed;
  final bool scheduled;

  /// When set, the button says this instead of the price ("التالي" on the two
  /// steps before the summary). The price label stays for the last step, where
  /// the number is what she is about to commit to.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final RideQuote? current = quote;
    final String? hintText = hint;
    final String actionLabel = context.l10n
        .t(scheduled ? 'rideScheduleCta' : 'bookRide');
    final double? total = serverTotal ?? current?.total;
    final String labelText = label ??
        (current == null
            ? (hintText ?? actionLabel)
            : '$actionLabel · ${total!.fmt(0)} ${context.l10n.t('egp')}');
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
            label: labelText,
            icon: Icons.arrow_forward,
            enabled: enabled,
            loading: loading,
            onPressed: onPressed,
          ),
          if (!enabled && hintText != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              hintText,
              key: const ValueKey<String>('ride-cta-hint'),
              style: AppTextStyles.micro9(AppColors.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}


/// The three steps, always visible, so she knows how much is left.
///
/// The bar is also the only way back: a step that was answered stays answered,
/// but going back is explicit rather than a scroll she has to rediscover.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.step, required this.onBack});

  final int step;
  final VoidCallback? onBack;

  static const List<String> _labels = <String>[
    'rideStepRoute',
    'rideStepVehicle',
    'rideStepConfirm',
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const ValueKey<String>('ride-step-bar'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (onBack != null)
          IconButton(
            key: const ValueKey<String>('ride-step-back'),
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
            color: AppColors.textSecondary,
            tooltip: context.l10n.t('rideBack'),
          ),
        for (int i = 0; i < _labels.length; i++) ...<Widget>[
          if (i > 0) AppSpacing.w8,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  height: 3,
                  decoration: BoxDecoration(
                    // Done and current used to be the same green, so on the last
                    // step the whole bar was one colour and the only thing
                    // telling the rider where she was, was a 9px label changing
                    // colour. The bar now separates done from current, and the
                    // current label carries a weight, which is the part that
                    // reads at 9px.
                    color: i == step
                        ? AppColors.primary
                        : (i < step
                            ? AppColors.primary.withValues(alpha: 0.45)
                            : AppColors.border),
                    borderRadius: AppRadius.pillAll,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  context.l10n.t(_labels[i]),
                  key: ValueKey<String>('ride-step-$i'),
                  style: i == step
                      ? AppTextStyles.micro9(AppColors.textPrimary)
                          .copyWith(fontWeight: FontWeight.w700)
                      : AppTextStyles.micro9(
                          i < step ? AppColors.textSecondary : AppColors.textTertiary,
                        ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// What she is about to order, in one card, before the button says "اطلب".
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.from,
    required this.to,
    required this.stopCount,
    required this.vehicle,
    required this.quote,
    this.scheduledAt,
    this.guestName,
    this.serverTotal,
  });

  final RidePlace from;
  final RidePlace to;
  final int stopCount;
  final RideVehicle? vehicle;
  final RideQuote? quote;
  final DateTime? scheduledAt;
  final String? guestName;

  /// The server's fare, when it has answered; the summary commits to it.
  final double? serverTotal;

  @override
  Widget build(BuildContext context) {
    final RideQuote? currentQuote = quote;
    final RideVehicle? currentVehicle = vehicle;
    final DateTime? when = scheduledAt;
    final String? guest = guestName;
    return AppCard(
      key: const ValueKey<String>('ride-summary'),
      semanticLabel: context.l10n.t('rideSummaryTitle'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t('rideSummaryTitle'),
            style: AppTextStyles.h4(AppColors.textPrimary),
          ),
          AppSpacing.h12,
          _row(context, Icons.trip_origin_rounded, context.l10n.t('rideFrom'), from.label),
          AppSpacing.h8,
          _row(context, Icons.place_rounded, context.l10n.t('rideTo'), to.label),
          if (stopCount > 0) ...<Widget>[
            AppSpacing.h8,
            _row(context, Icons.add_location_alt_outlined, context.l10n.t('rideStops'),
                '$stopCount'),
          ],
          if (currentVehicle != null) ...<Widget>[
            AppSpacing.h8,
            _row(context, Icons.two_wheeler_rounded, context.l10n.t('rideVehicle'),
                currentVehicle.label),
          ],
          if (when != null) ...<Widget>[
            AppSpacing.h8,
            _row(
              context,
              Icons.schedule_rounded,
              context.l10n.t('rideSummarySchedule'),
              '${when.day}/${when.month} · '
                  '${when.hour.toString().padLeft(2, '0')}:'
                  '${when.minute.toString().padLeft(2, '0')}',
            ),
          ],
          if (guest != null) ...<Widget>[
            AppSpacing.h8,
            _row(context, Icons.person_add_alt_1_rounded, context.l10n.t('rideSummaryFor'), guest),
          ],
          if (currentQuote != null) ...<Widget>[
            AppSpacing.h12,
            Divider(color: AppColors.border, height: 1),
            AppSpacing.h12,
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    context.l10n.t('rideSummaryTotal'),
                    style: AppTextStyles.body13(AppColors.textSecondary),
                  ),
                ),
                Text(
                  '${(serverTotal ?? currentQuote.total).fmt(0)} ${context.l10n.t('egp')}',
                  key: const ValueKey<String>('ride-summary-total'),
                  style: AppTextStyles.h4(AppColors.primaryDeep),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 16, color: AppColors.primary),
        AppSpacing.w8,
        SizedBox(
          width: 72,
          child: Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
        ),
        Expanded(
          child: Text(
            value,
            style: AppTextStyles.body13(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
