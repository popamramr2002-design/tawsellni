import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/app_config.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/observability/app_logger.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../order_call/presentation/order_call_button.dart';
import '../../order_chat/domain/order_chat_models.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/realtime/location_broadcast.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/image_compressor.dart' as compressor;
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/map_canvas.dart';
import '../../rider_orders/domain/entities/offer_and_trip.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';
import '../domain/commission.dart';
import '../domain/entities/captain_models.dart';
import '../domain/entities/ride_pin_gate.dart';
import 'pin_entry_screen.dart';
import 'providers/captain_providers.dart';
import 'widgets/captain_widgets.dart';
import '../../../core/format/numbers.dart';

/// «الحجز لشخص آخر» — the traveller the rider booked for, or `null`.
///
/// Read straight from the request instead of widening the captain's `Trip`
/// mapping: the card hides itself when both columns are empty, and a database
/// that has not run the `guest_name`/`guest_phone` migration throws into the
/// same `null` path instead of breaking the trip screen.
class GuestRider {
  const GuestRider({this.name = '', this.phone = '', this.hidePhone = false});

  final String name;
  final String phone;
  final bool hidePhone;

  bool get hasName => name.trim().isNotEmpty;
  bool get hasPhone => phone.trim().isNotEmpty && !hidePhone;
}

final AutoDisposeFutureProviderFamily<GuestRider?, String> guestRiderProvider =
    FutureProvider.autoDispose.family<GuestRider?, String>((ref, String requestId) async {
  final client = ref.watch(supabaseClientProvider);
  if (client == null || requestId.isEmpty) return null;
  try {
    final dynamic row = await client
        .from('requests')
        .select('guest_name, guest_phone, safety_snapshot')
        .eq('id', requestId)
        .maybeSingle();
    if (row is! Map) return null;
    final String name = '${row['guest_name'] ?? ''}'.trim();
    final String phone = '${row['guest_phone'] ?? ''}'.trim();
    final dynamic snapshot = row['safety_snapshot'];
    final bool hidePhone = snapshot is Map &&
        (snapshot['hide_phone_number'] == true);
    if (name.isEmpty && phone.isEmpty) return null;
    return GuestRider(name: name, phone: phone, hidePhone: hidePhone);
  } catch (error, stack) {
    // The captain sees no guest name or number on a live trip when this is null.
    // "The guest left no name" and "we could not read it" are different, so the
    // cause is kept.
    AppLogger.instance.error('guest_rider_read_failed', error: error, stack: stack);
    return null;
  }
});

/// Captain trip execution, laid out like the reference: map on top, a rounded
/// bottom sheet with the rider, contacts, "لقد وصلت", and start/cancel actions.
class ActiveTripScreen extends ConsumerStatefulWidget {
  const ActiveTripScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<ActiveTripScreen> createState() => _ActiveTripScreenState();
}

class _ActiveTripScreenState extends ConsumerState<ActiveTripScreen> {
  Timer? _locationTimer;
  Timer? _deliveryTimer;
  int _deliveryRemainingSec = 0;
  bool _busy = false;
  LocationBroadcast? _broadcast;
  StreamController<Map<String, dynamic>>? _positions;

  /// `requests.id` of the trip: the broadcast room both sides join. Filled from
  /// the loaded trip, because the route only carries the trip id.
  String? _rideId;

  @override
  void dispose() {
    _locationTimer?.cancel();
    _deliveryTimer?.cancel();
    _positions?.close();
    unawaited(_broadcast?.dispose());
    super.dispose();
  }

  /// Broadcast is the fast path; `trip_locations` remains the durable one, so a
  /// failed channel never stops the map from updating.
  void _startBroadcast() {
    if (_broadcast != null) return;
    final String? rideId = _rideId;
    if (rideId == null) return;
    final client = ref.read(supabaseClientProvider);
    if (client == null) return;
    final StreamController<Map<String, dynamic>> controller =
        StreamController<Map<String, dynamic>>.broadcast();
    _positions = controller;
    final LocationBroadcast broadcast = LocationBroadcast(client);
    _broadcast = broadcast;
    unawaited(broadcast.startBroadcasting(rideId, controller.stream));
  }

  void _ensureLocationLoop() {
    _startBroadcast();
    _locationTimer ??= Timer.periodic(AppConfig.captainLocationInterval, (_) async {
      try {
        final GeoPoint point = await const LocationService().currentPosition();
        await ref.read(captainRepositoryProvider).pushLocation(widget.tripId, point.lat, point.lng);
        final StreamController<Map<String, dynamic>>? positions = _positions;
        if (positions != null && !positions.isClosed) {
          positions.add(<String, dynamic>{'lat': point.lat, 'lng': point.lng});
        }
      } catch (_) {
        // The trip continues even when a location tick fails.
      }
    });
  }

  /// The rider's code, read from the ride row.
  ///
  /// This only decides whether the captain still has to be asked. The gate is
  /// the action: [CaptainRepository.advanceTrip] refuses a `started` trip whose
  /// row carries no fresh `ride_pin_verified_at`. A ride the rider exempted, or
  /// one whose code was already accepted on the standalone screen (a deep link
  /// to `/captain/pin/:id` lands back here), opens no sheet — asking twice for
  /// an answer the row already holds is how a captain ends up staring at a
  /// screen that will not move.
  Future<bool> _pinCleared() async {
    final RidePinGate? gate =
        await ref.read(captainRepositoryProvider).ridePinGate(widget.tripId);
    if (gate != null && gate.satisfied) return true;
    final bool? verified = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => PinEntryScreen(tripId: widget.tripId, autoStart: true),
      ),
    );
    return verified == true;
  }

  void _ensureDeliveryCountdown(DateTime? startedAt) {
    _deliveryTimer?.cancel();
    _deliveryTimer = null;
    if (startedAt == null) {
      _deliveryRemainingSec = 0;
      return;
    }
    void tick() {
      final int elapsed = DateTime.now().difference(startedAt).inSeconds;
      final int remaining = (120 - elapsed).clamp(0, 120);
      if (mounted) setState(() => _deliveryRemainingSec = remaining);
      if (remaining <= 0) {
        _deliveryTimer?.cancel();
        _deliveryTimer = null;
      }
    }

    tick();
    _deliveryTimer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  Future<void> _advance(TripStatus status) async {
    if (_busy) return;
    if (status == TripStatus.started) {
      // The sheet must not sit over live controls: the ride screen is
      // non-interactive from before the gate opens until the trip has moved or
      // the captain backed out of it. A tap that lands on the screen underneath
      // is a start the captain never confirmed.
      setState(() => _busy = true);
      bool cleared = false;
      try {
        cleared = await _pinCleared();
      } catch (error) {
        if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
      }
      if (!cleared) {
        if (mounted) setState(() => _busy = false);
        return;
      }
    }
    setState(() => _busy = true);
    try {
      final Trip updated = await ref.read(captainRepositoryProvider).advanceTrip(widget.tripId, status);
      ref.invalidate(tripStreamProvider(widget.tripId));
      if (status == TripStatus.started) {
        _ensureLocationLoop();
        _ensureDeliveryCountdown(updated.startedAt ?? DateTime.now());
      }
      if (status == TripStatus.arrived) {
        _deliveryTimer?.cancel();
        _deliveryTimer = null;
        if (mounted) setState(() => _deliveryRemainingSec = 0);
      }
      if (status == TripStatus.delivered || status == TripStatus.completed) {
        _locationTimer?.cancel();
        _locationTimer = null;
        unawaited(_broadcast?.dispose());
        _broadcast = null;
      }
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// «تم التسليم»: confirms, then the three steps production requires before a
  /// trip can close.
  ///
  /// `advance_trip('delivered')` refuses a trip with no delivery photo
  /// (PROOF_REQUIRED, 0073), and then refuses it again with no rider code
  /// verified in the last ten minutes (DELIVERY_CODE_NOT_VERIFIED, 0075).
  /// Neither `attach_trip_proof` nor `verify_delivery_code` was ever called
  /// from the client, which is why «تم التسليم» stopped closing rides on
  /// 22 December. The order below is the order the database checks: photo,
  /// then code, then the close.
  Future<void> _complete() async {
    final bool confirmed = await ConfirmationDialog.show(
      context,
      title: context.l10n.t('confirm'),
      message: context.l10n.t('captainConfirmDelivery'),
      confirmLabel: context.l10n.t('yes'),
      cancelLabel: context.l10n.t('cancel'),
      icon: Icons.check_circle_outline_rounded,
    );
    if (!confirmed || !mounted) return;
    if (_deliveryRemainingSec > 0) {
      showAppSnack(
        context,
        'يمكنك التسليم بعد ${_deliveryRemainingSec ~/ 60}:${(_deliveryRemainingSec % 60).toString().padLeft(2, '0')}',
        error: true,
      );
      return;
    }

    // 1. The photo. Backing out of the picker stops here with the trip
    //    untouched; a failed upload has already said which failure it was.
    final String? proofPath = await _captureDeliveryProof();
    if (proofPath == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(captainRepositoryProvider).attachTripProof(widget.tripId, proofPath);
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        showAppSnack(context, AppErrors.message(error), error: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);

    // 2. The rider's four digits, on the screen the ride PIN already uses.
    final bool codeCleared = await _deliveryCodeCleared();
    if (!codeCleared || !mounted) return;

    // 3. The close.
    setState(() => _busy = true);
    try {
      await ref.read(captainRepositoryProvider).completeTrip(widget.tripId);
      _locationTimer?.cancel();
      _locationTimer = null;
      await _broadcast?.dispose();
      _broadcast = null;
      ref.invalidate(activeTripProvider);
      ref.invalidate(walletSummaryProvider);
      if (!mounted) return;
      showAppSnack(context, context.l10n.t('tripCompletedEarnings'));
      // The captain's half of the rating, right where the trip ends. The same
      // screen serves both sides; it reads the caller's role and asks him about
      // the customer.
      context.go(AppRoutes.rate(widget.tripId));
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Picks or shoots the delivery photo and uploads it to `trip-proofs`.
  ///
  /// Returns the storage path on success, and `null` when the captain backed
  /// out or the upload failed. The path starts with the captain's own `<uid>/`,
  /// which is the one thing `attach_trip_proof` checks before it records it.
  Future<String?> _captureDeliveryProof() async {
    final SupabaseClient? client = ref.read(supabaseClientProvider);
    if (client == null) {
      // Demo build: no storage and no camera plugin. The path is what the demo
      // repository records, the same shape the parcel flow uses.
      return 'demo://proof/${widget.tripId}.jpg';
    }
    final ImageSource? source = await _pickProofSource();
    if (source == null || !mounted) return null;

    setState(() => _busy = true);
    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: source, imageQuality: 82, maxWidth: 1600);
    } catch (error, stack) {
      AppLogger.instance.error('trip_proof_pick_failed', error: error, stack: stack);
      if (mounted) {
        setState(() => _busy = false);
        showAppSnack(context, 'تعذّر فتح الكاميرا أو الصور. جرّب مرة أخرى.', error: true);
      }
      return null;
    }
    if (picked == null || !mounted) {
      setState(() => _busy = false);
      return null;
    }

    final String uid = client.auth.currentUser?.id ?? '';
    if (uid.isEmpty) {
      setState(() => _busy = false);
      showAppSnack(context, 'انتهت صلاحية الجلسة. سجّل الدخول من جديد.', error: true);
      return null;
    }

    try {
      final compressor.CompressedImage compressed = await compressor.compressForUpload(picked);
      final String path =
          '$uid/${widget.tripId}-${DateTime.now().millisecondsSinceEpoch}.${compressed.extension}';
      await client.storage.from('trip-proofs').uploadBinary(
            path,
            compressed.bytes,
            fileOptions: FileOptions(contentType: compressed.mimeType, upsert: true),
          );
      return path;
    } catch (error, stack) {
      AppLogger.instance.error('trip_proof_upload_failed', error: error, stack: stack);
      if (mounted) {
        showAppSnack(
          context,
          'تعذّر رفع صورة التسليم. ${AppException.from(error, stack: stack).message}',
          error: true,
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<ImageSource?> _pickProofSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('التقاط صورة'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('اختيار من المعرض'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
            AppSpacing.h16,
          ],
        ),
      ),
    );
  }

  /// The rider's four digits, on the screen the ride PIN already uses.
  ///
  /// `verify_delivery_code` owns the attempt count and the lockout, so this
  /// only reports what came back: a wrong code says how many tries are left, a
  /// locked one says how long to wait, and a missing one asks the rider to show
  /// it.
  Future<bool> _deliveryCodeCleared() async {
    final bool? verified = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => PinEntryScreen(
          tripId: widget.tripId,
          autoStart: true,
          purpose: PinPurpose.delivery,
        ),
      ),
    );
    return verified == true;
  }

  Future<void> _cancel(Trip trip) async {
    final String? reason = await ReasonPickerSheet.show(
      context,
      title: 'سبب إلغاء الرحلة',
      note: 'الإلغاء المتكرر يؤثر على تقييمك وقد يؤدي لحظر مؤقت.',
      reasons: const <String>[
        'تعذّر الوصول لنقطة الالتقاء',
        'الراكب غير متعاون',
        'ظرف طارئ في المركبة',
        'الطلب خارج نطاق عملي',
      ],
    );
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(ordersRepositoryProvider).cancelRequest(trip.requestId, reason);
      _locationTimer?.cancel();
      if (!mounted) return;
      context.go(AppRoutes.captainHome);
      showAppSnack(context, 'تم إلغاء الرحلة');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<Trip?> tripAsync = ref.watch(tripStreamProvider(widget.tripId));
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: const AppPageBar(
        title: 'الرحلة الجارية',
        fallbackLocation: AppRoutes.captainHome,
      ),
      backgroundColor: AppColors.background,
      body: AbsorbPointer(
        key: const ValueKey<String>('active-trip-body'),
        absorbing: _busy,
        child: tripAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object error, StackTrace stack) => StateViews.error(
            error: error,
            onRetry: () => ref.invalidate(tripStreamProvider(widget.tripId)),
          ),
          data: (Trip? trip) {
            if (trip == null) {
              return StateViews.empty(
                title: 'الرحلة غير متاحة',
                message: 'قد تكون أُلغيت أو أُغلقت.',
                icon: Icons.info_outline_rounded,
                actionLabel: context.l10n.t('back'),
                onAction: () => context.go(AppRoutes.captainHome),
              );
            }
            final AsyncValue<({double lat, double lng})> location =
                ref.watch(captainLocationProvider(widget.tripId));
            _rideId ??= trip.requestId;
            // A trip reopened while already started (app restart, deep link) has no
            // loop yet: without this it would write no position and broadcast
            // nothing for the rest of the ride.
            if (trip.status == TripStatus.started && _locationTimer == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _locationTimer == null) _ensureLocationLoop();
              });
            }
            final CaptainProfile? me = FeatureFlags.captainTripEnabled
                ? ref.watch(captainProfileProvider).valueOrNull
                : null;
            final CommissionBreakdown? breakdown = FeatureFlags.captainTripEnabled
                ? ref
                    .watch(commissionCalculatorProvider)
                    .breakdown(price: trip.finalPrice, level: me?.level)
                : null;
            // Keep the delivery countdown in sync with the persisted stage even
            // when the screen is rebuilt from the stream (e.g. after a reconnect).
            if (trip.status == TripStatus.started && _deliveryTimer == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && trip.startedAt != null) {
                  _ensureDeliveryCountdown(trip.startedAt);
                }
              });
            }
            if (trip.status != TripStatus.started && _deliveryTimer != null) {
              _deliveryTimer?.cancel();
              _deliveryTimer = null;
              if (_deliveryRemainingSec != 0) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => _deliveryRemainingSec = 0);
                });
              }
            }
            // Read once into trimmed locals: the trip columns are nullable, and a
            // public field cannot be promoted. An empty rider name also made
            // `characters.first` throw, so every branch below checks for text.
            final String riderName = (trip.riderName ?? '').trim();
            final String dropAddress = (trip.dropAddress ?? '').trim();
            final String tripNotes = (trip.notes ?? '').trim();
            final bool canDeliverNow = trip.status != TripStatus.started || _deliveryRemainingSec <= 0;
            final String actionLabel = switch (trip.status) {
              TripStatus.arrived => 'ابدأ التوصيلة',
              TripStatus.started => _deliveryRemainingSec > 0
                  ? 'انتهاء الرحله (بعد ${_deliveryRemainingSec ~/ 60}:${(_deliveryRemainingSec % 60).toString().padLeft(2, '0')})'
                  : 'انتهاء الرحله',
              _ => 'لقد وصلت لنقطة الالتقاء',
            };
            final VoidCallback? action = trip.isFinished
                ? null
                : trip.status == TripStatus.started && !canDeliverNow
                    ? null
                    : () => trip.status == TripStatus.started
                        ? _complete()
                        : _advance(trip.status == TripStatus.arrived ? TripStatus.started : TripStatus.arrived);

            return Column(
              children: <Widget>[
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.36,
                  child: Stack(
                    children: <Widget>[
                      MapCanvas(
                        pickup: GeoPoint(lat: 30.0444, lng: 31.2357, address: trip.pickupAddress ?? 'الالتقاء'),
                        dropoff: dropAddress.isEmpty
                            ? null
                            : GeoPoint(
                                lat: 30.0626,
                                lng: 31.2497,
                                address: dropAddress,
                              ),
                        captain: location.valueOrNull,
                        height: double.infinity,
                      ),
                      SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          child: Row(
                            children: <Widget>[
                              MapCircleButton(
                                icon: Icons.close_rounded,
                                tooltip: context.l10n.t('back'),
                                onTap: () => context.go(AppRoutes.captainHome),
                              ),
                              const Spacer(),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s10, vertical: AppSpacing.s6),
                                decoration: BoxDecoration(
                                  color: AppColors.textPrimary.withValues(alpha: 0.85),
                                  borderRadius: AppRadius.pillAll,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    const Icon(Icons.navigation_rounded, size: 14, color: Colors.white),
                                    AppSpacing.w4,
                                    Text(
                                      'استخدم نظام التوجيهات',
                                      style: theme.textTheme.labelSmall?.copyWith(color: Colors.white),
                                    ),
                                  ],
                                ),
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
                    transform: Matrix4.translationValues(0, -20, 0),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s8, AppSpacing.md, AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const SheetHandle(),
                          Row(
                            children: <Widget>[
                              StatusBadge(
                                label: trip.status.label,
                                color: trip.status == TripStatus.completed
                                    ? AppColors.accent
                                    : AppColors.primary,
                                filled: true,
                                icon: Icons.trip_origin_rounded,
                              ),
                              const Spacer(),
                              Text(
                                Money.format(trip.finalPrice),
                                style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
                              ),
                            ],
                          ),
                          AppSpacing.h8,
                          Text(
                            'إلى نقطة الالتقاء',
                            style: theme.textTheme.titleSmall,
                          ),
                          AppSpacing.h8,
                          if (riderName.isNotEmpty)
                            AppCard(
                              child: Row(
                                children: <Widget>[
                                  CircleAvatar(
                                    radius: 22,
                                    backgroundColor: AppColors.primarySoft,
                                    child: Text(
                                      riderName.characters.first,
                                      style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
                                    ),
                                  ),
                                  AppSpacing.w12,
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(riderName, style: theme.textTheme.titleSmall),
                                        Row(
                                          children: <Widget>[
                                            Icon(Icons.star_rounded, size: 13, color: AppColors.warning),
                                            AppSpacing.w2,
                                            Text('4.8', style: theme.textTheme.labelSmall),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  OrderCallButton(
                                    key: const ValueKey<String>('active-trip-call'),
                                    kind: OrderChatKind.ride,
                                    orderId: trip.requestId,
                                    peerRole: OrderChatRole.customer,
                                    iconOnly: true,
                                  ),
                                  AppSpacing.w8,
                                  // The chat, not a WhatsApp link: a chat leaves
                                  // a record, works when the number is wrong or
                                  // has changed, and tells neither side the
                                  // other's number. It is the same conversation
                                  // the rider sees, on the same table the panel
                                  // reads.
                                  IconButton.filledTonal(
                                    key: const ValueKey<String>('active-trip-chat'),
                                    onPressed: () => context.push(AppRoutes.rideChat(trip.requestId)),
                                    icon: const Icon(Icons.chat_rounded, size: 18),
                                  ),
                                ],
                              ),
                            ),
                          _GuestRiderCard(requestId: trip.requestId),
                          if (trip.status == TripStatus.accepted ||
                              trip.status == TripStatus.arriving) ...<Widget>[
                            AppSpacing.h8,
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: _busy ? null : () => _advance(TripStatus.arrived),
                                icon: const Icon(Icons.flag_rounded, size: 18),
                                label: const Text('لقد وصلت'),
                              ),
                            ),
                          ],
                          // A kitchen delivery has a half this screen cannot show:
                          // who to ring at the kitchen, who to ring at the door,
                          // and the total to collect. The trip row carries the
                          // request's `variant`, so the button is keyed off the
                          // field the dispatcher already writes — not a guess from
                          // a service name.
                          if (trip.isKitchenDelivery) ...<Widget>[
                            AppSpacing.h8,
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                key: const ValueKey<String>('open-kitchen-delivery'),
                                onPressed: () => context.push(
                                  AppRoutes.captainKitchenDeliveryFor(trip.requestId),
                                ),
                                icon: const Icon(Icons.receipt_long_rounded, size: 18),
                                label: Text(context.l10n.t('captainKitchenOrderDetails')),
                              ),
                            ),
                          ],
                          AppSpacing.h8,
                          AppCard(
                            child: Column(
                              children: <Widget>[
                                EndpointText(
                                  color: AppColors.accent,
                                  text: trip.pickupAddress ?? 'نقطة الالتقاء',
                                ),
                                const Divider(height: 18),
                                EndpointText(
                                  color: AppColors.danger,
                                  text: dropAddress.isEmpty ? 'الوجهة' : dropAddress,
                                ),
                                if (tripNotes.isNotEmpty) ...<Widget>[
                                  const Divider(height: 18),
                                  Row(
                                    children: <Widget>[
                                      Icon(Icons.sticky_note_2_outlined, size: 15, color: AppColors.textSecondary),
                                      AppSpacing.w8,
                                      Expanded(
                                        child: Text(tripNotes, style: theme.textTheme.labelSmall),
                                      ),
                                    ],
                                  ),
                                ],
                                const Divider(height: 18),
                                Row(
                                  children: <Widget>[
                                    Icon(Icons.route_rounded, size: 15, color: AppColors.textSecondary),
                                    AppSpacing.w8,
                                    Text(
                                      '${trip.distanceKm.fmt(1)} كم • ${trip.durationMin.fmt(0)} دقيقة',
                                      style: theme.textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (breakdown != null &&
                              (trip.status == TripStatus.started ||
                                  trip.status == TripStatus.delivered ||
                                  trip.status == TripStatus.completed)) ...<Widget>[
                            AppSpacing.h8,
                            CommissionCard(breakdown: breakdown),
                          ],
                          AppSpacing.h12,
                          if (trip.isFinished) ...<Widget>[
                            Center(
                              child: Text(
                                context.l10n.t('tripFinishedNoAction'),
                                style: theme.textTheme.labelSmall?.copyWith(color: AppColors.textSecondary),
                              ),
                            ),
                            AppSpacing.h8,
                          ],
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              key: const ValueKey<String>('active-trip-action'),
                              onPressed: _busy ? null : action,
                              icon: Icon(
                                trip.status == TripStatus.started
                                    ? Icons.check_circle_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                              label: Text(_busy ? '...' : actionLabel),
                              style: FilledButton.styleFrom(
                                backgroundColor: trip.status == TripStatus.started
                                    ? AppColors.accent
                                    : AppColors.warning,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 48),
                              ),
                            ),
                          ),
                          if (!trip.isFinished) ...<Widget>[
                            AppSpacing.h8,
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: _busy ? null : () => _cancel(trip),
                                icon: Icon(Icons.close_rounded, size: 18, color: AppColors.danger),
                                label: Text('إلغاء التوصيلة', style: TextStyle(color: AppColors.danger)),
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: AppColors.danger),
                                ),
                              ),
                            ),
                          ],
                          AppSpacing.h8,
                          Center(
                            child: Text(
                              'يتم إرسال موقعك للراكب كل ${AppConfig.captainLocationInterval.inSeconds} ثوانٍ.',
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The «الحجز لشخص آخر» line: the traveller's name and their own number, so the
/// captain calls the person actually travelling instead of the account holder.
///
/// Only the bare ARB key is used (any `{placeholder}` it carries is stripped),
/// so the card stays compile-safe against the localisation helper's signature.
class _GuestRiderCard extends ConsumerWidget {
  const _GuestRiderCard({required this.requestId});

  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GuestRider? guest = ref.watch(guestRiderProvider(requestId)).valueOrNull;
    if (guest == null) return const SizedBox.shrink();
    final ThemeData theme = Theme.of(context);
    final String title = context.l10n
        .t('captainGuestRider')
        .replaceAll(RegExp(r'\{[^}]*\}'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s8),
      child: AppCard(
        child: Row(
          children: <Widget>[
            const Icon(Icons.person_pin_circle_outlined, size: 18),
            AppSpacing.w8,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: theme.textTheme.labelSmall?.copyWith(color: AppColors.textSecondary),
                  ),
                  if (guest.hasName)
                    Text(
                      guest.name,
                      key: const ValueKey<String>('captain-guest-rider'),
                      style: theme.textTheme.titleSmall,
                    ),
                  if (guest.hasPhone)
                    Text(
                      guest.phone,
                      key: const ValueKey<String>('captain-guest-phone'),
                      style: theme.textTheme.labelMedium,
                    ),
                ],
              ),
            ),
            if (guest.hasPhone)
              IconButton.filledTonal(
                key: const ValueKey<String>('captain-guest-call'),
                onPressed: () => launchUrl(Uri.parse('tel:${guest.phone}')),
                icon: const Icon(Icons.call_rounded, size: 18),
              ),
            if (guest.hasPhone) AppSpacing.w8,
            if (guest.hasPhone)
              IconButton.filledTonal(
                key: const ValueKey<String>('captain-guest-whatsapp'),
                onPressed: () => launchUrl(Uri.parse('https://wa.me/${guest.phone}')),
                icon: const Icon(Icons.chat_rounded, size: 18),
              ),
          ],
        ),
      ),
    );
  }
}
