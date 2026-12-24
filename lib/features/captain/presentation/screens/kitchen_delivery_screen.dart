import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:ui' show FontFeature;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/di/app_providers.dart' show captainRepositoryProvider;
import '../../../../core/errors/app_exception.dart' show AppErrors;
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/services/location_service.dart' show distanceBetween;
import '../../../../core/format/numbers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_widgets.dart' show showAppSnack;
import '../../../../core/widgets/confirmation_dialog.dart';
import '../../../../core/widgets/page_bar.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../kitchens/domain/entities/kitchen_order_roles.dart';
import '../../../kitchens/presentation/widgets/kitchen_widgets.dart';
import '../../../kitchens/providers/kitchen_order_roles_providers.dart';
import '../../../rider_orders/domain/entities/offer_and_trip.dart' show Trip, TripStatus;
import '../../../rider_orders/domain/entities/ride_request.dart' show GeoPoint;
import '../providers/captain_providers.dart';

/// The captain's half of a kitchen order: two doors and the money.
///
/// He is not handed a receipt. The dish names, the quantities and the price of
/// one are the kitchen's business and the customer's; what the man on the bike
/// needs is where to collect, where to deliver, who to ring at each end, and how
/// much cash changes hands. That is the whole screen, and the split is why it
/// exists as its own route instead of a second tab on the order.
///
/// The read behind it (`kitchen_delivery_view`, migration 20270161) answers only
/// the captain the delivery is assigned to. Nothing here is assembled on the
/// device: `kitchen_orders` has no policy for a captain and `kitchens.phone` is
/// outside every client role's grant, so the server is the only place these two
/// doors can be joined.
class KitchenDeliveryScreen extends ConsumerStatefulWidget {
  const KitchenDeliveryScreen({super.key, required this.requestId});

  static const String screenKey = 'kitchen-delivery-screen';

  /// The delivery request, not the order id: the captain is assigned to a
  /// `requests` row, and that is the id his own trip is keyed by.
  final String requestId;

  @override
  ConsumerState<KitchenDeliveryScreen> createState() => _KitchenDeliveryScreenState();
}

class _KitchenDeliveryScreenState extends ConsumerState<KitchenDeliveryScreen> {
  Timer? _poll;

  /// One action at a time. A captain who taps twice must not write `started`
  /// twice, and the second tap would also race the first one's invalidate.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 25), (_) {
      if (!mounted) return;
      ref.invalidate(kitchenDeliveryProvider(widget.requestId));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// One step forward, and the screen follows at once.
  ///
  /// The three moments are written in one place and one place only: `arrived_at`
  /// when he reaches the kitchen, `started_at` when the food is on the bike,
  /// `completed_at` when it is in the customer's hands. `kitchen_orders.status`
  /// follows the trip by trigger (20270165), so there is nothing else to write
  /// and nothing to write twice.
  Future<void> _advance(String tripId, TripStatus status) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(captainRepositoryProvider).advanceTrip(tripId, status);
      // Both reads are invalidated together: the chip at the top and the bar at
      // the bottom describe the same trip, and a captain who presses a button
      // and watches half the screen change presses it again.
      ref.invalidate(kitchenDeliveryProvider(widget.requestId));
      ref.invalidate(activeTripProvider);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// «تم التسليم»: the one step that cannot be taken back.
  ///
  /// `completeTrip` advances the trip to `delivered` and then closes it, which
  /// charges the commission and moves his fee into his wallet. Same two calls in
  /// the same order as the ride flow, because a captain should not have to learn
  /// two ways of finishing a delivery.
  Future<void> _complete(String tripId) async {
    if (_busy) return;
    final bool confirmed = await ConfirmationDialog.show(
      context,
      title: context.l10n.t('confirm'),
      message: context.l10n.t('kitchenDeliveryConfirmDelivered'),
      confirmLabel: context.l10n.t('yes'),
      cancelLabel: context.l10n.t('cancel'),
      icon: Icons.check_circle_outline_rounded,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(captainRepositoryProvider).completeTrip(tripId);
      ref.invalidate(kitchenDeliveryProvider(widget.requestId));
      ref.invalidate(activeTripProvider);
      if (mounted) {
        showAppSnack(context, context.l10n.t('kitchenDeliveryDeliveredSnack'));
      }
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<KitchenDelivery?> async =
        ref.watch(kitchenDeliveryProvider(widget.requestId));

    // The trip this screen acts on, and only that one. The delivery view answers
    // the request id, not the trip id, so the id comes from the captain's own
    // active trip — and only when its `request_id` is this screen's request. No
    // match means no bar: a missing button is recoverable, a wrong trip id
    // writes someone else's delivery.
    final Trip? activeTrip = ref.watch(activeTripProvider).valueOrNull;
    final Trip? mine = activeTrip != null && activeTrip.requestId == widget.requestId
        ? activeTrip
        : null;
    final KitchenDelivery? delivery = async.valueOrNull;

    return Scaffold(
      key: const ValueKey<String>(KitchenDeliveryScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppPageBar(title: context.l10n.t('kitchenDeliveryTitle')),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 96),
          error: (Object error, StackTrace stack) => ErrorState(
            message: context.l10n.t('kitchenDeliveryLoadError'),
            onRetry: () => ref.invalidate(kitchenDeliveryProvider(widget.requestId)),
          ),
          data: (KitchenDelivery? delivery) => delivery == null
              ? ErrorState(
                  message: context.l10n.t('kitchenDeliveryLoadError'),
                  onRetry: () =>
                      ref.invalidate(kitchenDeliveryProvider(widget.requestId)),
                )
              : KitchenDeliveryView(
                  delivery: delivery,
                  captainLat:
                      ref.watch(captainProfileProvider).valueOrNull?.lat,
                  captainLng:
                      ref.watch(captainProfileProvider).valueOrNull?.lng,
                ),
        ),
      ),
      // Outside the scroll view, in its own safe area: the one thing on this
      // screen that must never be scrolled away is the next move.
      bottomNavigationBar: delivery == null || mine == null
          ? null
          : SafeArea(
              top: false,
              child: KitchenDeliveryActionBar(
                delivery: delivery,
                busy: _busy,
                startedAt: mine.startedAt,
                onArrived: () => _advance(mine.id, TripStatus.arrived),
                onPickedUp: () => _advance(mine.id, TripStatus.started),
                onDelivered: () => _complete(mine.id),
              ),
            ),
    );
  }
}

/// The screen without a server behind it: one delivery in, four blocks out.
///
/// Separated from the loader so a golden and a widget test can render a real
/// delivery at 360 wide without a network, and so the layout can be read without
/// the provider in the way.
class KitchenDeliveryView extends StatelessWidget {
  const KitchenDeliveryView({
    super.key,
    required this.delivery,
    this.captainLat,
    this.captainLng,
    this.onOpenMaps,
  });

  final KitchenDelivery delivery;

  /// Where he is, when the app knows. The pickup card measures from here.
  ///
  /// Passed in rather than read from a provider so a golden and a test can put a
  /// captain at a known point and check the number he would actually see.
  final double? captainLat;
  final double? captainLng;

  /// How a tap on an address reaches the map app.
  ///
  /// Null launches the platform's own intent. A test passes a recorder, taps the
  /// row and reads the exact URL the captain's thumb would have produced — the
  /// alternative is asserting on a URL builder while the card quietly hands it
  /// the wrong door.
  final Future<void> Function(Uri uri)? onOpenMaps;

  /// Him → the kitchen: the number that decides whether the run is worth taking.
  ///
  /// Null when either end has no pin. A captain who sees no distance knows the
  /// app has not measured it; a captain who sees «0 كم» believes the kitchen is
  /// next door.
  double? get _pickupDistanceKm {
    final double? fromLat = captainLat;
    final double? fromLng = captainLng;
    final double? toLat = delivery.pickupLat;
    final double? toLng = delivery.pickupLng;
    if (fromLat == null || fromLng == null || toLat == null || toLng == null) {
      return null;
    }
    return distanceBetween(
      GeoPoint(lat: fromLat, lng: fromLng, address: ''),
      GeoPoint(lat: toLat, lng: toLng, address: ''),
    );
  }

  /// The kitchen → the customer.
  ///
  /// The distance the delivery was priced on comes first: the number he reads
  /// and the number he is paid on must be the same one. The two pins are the
  /// fallback, and no number at all is the answer when neither exists.
  double? get _dropDistanceKm {
    final double? priced = delivery.distanceKm;
    if (priced != null && priced > 0) return priced;
    final double? fromLat = delivery.pickupLat;
    final double? fromLng = delivery.pickupLng;
    final double? toLat = delivery.dropLat;
    final double? toLng = delivery.dropLng;
    if (fromLat == null || fromLng == null || toLat == null || toLng == null) {
      return null;
    }
    return distanceBetween(
      GeoPoint(lat: fromLat, lng: fromLng, address: ''),
      GeoPoint(lat: toLat, lng: toLng, address: ''),
    );
  }

  /// What the map app is pointed at. A pin beats a street name: in Giza the
  /// landmark is the address and the pin is the only thing that survives it. An
  /// address string is the fallback, and an empty one is not a target at all.
  String? get _pickupPoint => _point(delivery.pickupLat, delivery.pickupLng) ?? delivery.pickup;
  String? get _dropPoint => _point(delivery.dropLat, delivery.dropLng) ?? delivery.drop;

  static String? _point(double? lat, double? lng) {
    if (lat == null || lng == null) return null;
    // format-ok: map coordinates for the device's map app, never read by a person
    return '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
  }

  /// Hands the leg to the device's map app.
  ///
  /// The failure is a snack, not a dead row: the address and the number stay on
  /// the card, which is the part that still gets him to the door.
  Future<void> _navigate(
    BuildContext context, {
    required String? destination,
    required String? origin,
  }) async {
    if (destination == null) return;
    final Uri uri = kitchenDeliveryDirectionsUri(destination: destination, origin: origin);
    final Future<void> Function(Uri uri)? opener = onOpenMaps;
    if (opener != null) {
      await opener(uri);
      return;
    }
    try {
      final bool opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && context.mounted) {
        showAppSnack(context, context.l10n.t('kitchenDeliveryMapFailed'), error: true);
      }
    } catch (_) {
      if (context.mounted) {
        showAppSnack(context, context.l10n.t('kitchenDeliveryMapFailed'), error: true);
      }
    }
  }

  String get _number =>
      delivery.orderId.length > 6 ? delivery.orderId.substring(0, 6) : delivery.orderId;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const ValueKey<String>('kitchen-delivery-view'),
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.s16,
        AppSpacing.s16,
        AppSpacing.s16,
        AppSpacing.s24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  context.l10n.t('kitchenDeliveryOrderNumber',
                      <String, Object?>{'number': _number}),
                  key: const ValueKey<String>('kitchen-delivery-number'),
                  style: AppTextStyles.h2(AppColors.textPrimary),
                ),
              ),
              _StageChip(stage: delivery.stage),
            ],
          ),
          AppSpacing.h16,
          _StopCard(
            id: 'pickup',
            icon: Icons.storefront_rounded,
            tint: AppColors.primary,
            titleKey: 'kitchenDeliveryPickup',
            name: delivery.kitchenName,
            address: delivery.pickup,
            addressMissingKey: 'kitchenDeliveryAddressMissing',
            phone: delivery.kitchenNumber,
            phoneMissingKey: 'kitchenDeliveryKitchenPhoneMissing',
            distanceKm: _pickupDistanceKm,
            distanceKey: 'kitchenDeliveryDistanceFromYou',
            // Him to the kitchen: no origin, because the map app already knows
            // where he is standing.
            onNavigate: () => _navigate(context, destination: _pickupPoint, origin: null),
          ),
          AppSpacing.h12,
          _StopCard(
            id: 'drop',
            icon: Icons.location_on_rounded,
            // Blue, not the brand green: two cards that look the same read as one
            // card, and the one thing this screen must never be is one address.
            tint: AppColors.info,
            titleKey: 'kitchenDeliveryDrop',
            name: delivery.customer,
            nameMissingKey: 'kitchenDeliveryCustomerNameMissing',
            address: delivery.drop,
            addressMissingKey: 'kitchenDeliveryAddressMissing',
            phone: delivery.customerNumber,
            phoneMissingKey: 'kitchenDeliveryCustomerPhoneMissing',
            distanceKm: _dropDistanceKm,
            distanceKey: 'kitchenDeliveryDistanceFromKitchen',
            // Kitchen to the customer: both ends named, so the map app shows the
            // leg he is actually driving and not the one from his thumb.
            onNavigate: () =>
                _navigate(context, destination: _dropPoint, origin: _pickupPoint),
          ),
          AppSpacing.h12,
          _money(context),
        ],
      ),
    );
  }

  /// His fare, and nothing else.
  ///
  /// He does not collect the order: the customer pays the food and the service
  /// fee in the app, and the only money that changes hands at the door is this
  /// fee. A big «هتحصّل 318» here is the confusion the split exists to remove,
  /// so the total is not on this screen at all.
  Widget _money(BuildContext context) {
    return AppCard(
      key: const ValueKey<String>('kitchen-delivery-money'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t('kitchenDeliveryFee'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h4,
          Text(
            kitchenMoney(delivery.deliveryFee),
            key: const ValueKey<String>('kitchen-delivery-fee'),
            style: AppTextStyles.h1(AppColors.primaryDark),
          ),
          AppSpacing.h8,
          Text(
            context.l10n.t('kitchenDeliveryFeeIsHis'),
            key: const ValueKey<String>('kitchen-delivery-fee-note'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

}

/// The map app's own directions URL.
///
/// `api=1` is the documented "open the installed map app" form, and it is the
/// same one `RoutePreviewScreen` already uses, so a captain gets one maps
/// behaviour in the app and not two. A coordinate destination survives a
/// building with no street number; an address string is what is left when nobody
/// dropped a pin. Built here, outside the widget, so a test can read the URL a
/// tap would open without a device.
Uri kitchenDeliveryDirectionsUri({
  required String destination,
  String? origin,
}) =>
    Uri.https('www.google.com', '/maps/dir/', <String, String>{
      'api': '1',
      'destination': destination,
      if (origin != null && origin.trim().isNotEmpty) 'origin': origin.trim(),
    });

/// One door: a heading, a name, the address in the words the person at that
/// door wrote, a distance, and a number that dials.
class _StopCard extends StatelessWidget {
  const _StopCard({
    required this.id,
    required this.icon,
    required this.tint,
    required this.titleKey,
    required this.name,
    required this.address,
    required this.addressMissingKey,
    required this.phone,
    required this.phoneMissingKey,
    this.nameMissingKey,
    this.distanceKm,
    this.distanceKey,
    this.onNavigate,
  });

  /// `pickup` or `drop`. Every key on the card is built from it, so a test can
  /// name the half it is asking about without a second list of key strings.
  final String id;
  final IconData icon;
  final Color tint;
  final String titleKey;
  final String? name;
  final String? nameMissingKey;
  final String? address;
  final String addressMissingKey;
  final String? phone;
  final String phoneMissingKey;

  /// How far this door is, and from what. Null means the app could not measure
  /// it, and the card then says nothing rather than a zero.
  final double? distanceKm;
  final String? distanceKey;

  /// The whole address row opens navigation to this door.
  final VoidCallback? onNavigate;

  Key get _nameKey => ValueKey<String>('kitchen-delivery-$id-name');
  Key get _addressKey => ValueKey<String>('kitchen-delivery-$id-address');
  Key get _phoneKey => ValueKey<String>('kitchen-delivery-$id-phone');
  Key get _distanceKey => ValueKey<String>('kitchen-delivery-$id-distance');
  Key get _addressTapKey => ValueKey<String>('kitchen-delivery-$id-navigate');

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ValueKey<String>('kitchen-delivery-$id'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.12),
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(icon, size: 18, color: tint),
              ),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  context.l10n.t(titleKey),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ),
            ],
          ),
          AppSpacing.h12,
          if (name == null && nameMissingKey != null)
            Text(
              context.l10n.t(nameMissingKey!),
              key: _nameKey,
              style: AppTextStyles.body13(AppColors.textSecondary),
            )
          else if (name != null)
            // The most important word on the card: who he is looking for. It
            // gets display weight and its own line, and the role above it stays
            // small and quiet so the name is the thing the eye lands on.
            Text(
              name!,
              key: _nameKey,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.h1(AppColors.textPrimary),
            ),
          AppSpacing.h4,
          if (address == null)
            Text(
              context.l10n.t(addressMissingKey),
              key: _addressKey,
              style: AppTextStyles.body13(AppColors.textSecondary),
            )
          else
            // The address is the target, not a label with a button beside it: a
            // captain who has decided to go wants to press the place, and the
            // map icon says what pressing it does before he presses it.
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: _addressTapKey,
                borderRadius: AppRadius.mdAll,
                onTap: onNavigate,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(Icons.map_outlined, size: 18, color: tint),
                      AppSpacing.w8,
                      Expanded(
                        child: Text(
                          address!,
                          key: _addressKey,
                          style: AppTextStyles.body13(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (distanceKm != null && distanceKey != null) ...<Widget>[
            AppSpacing.h4,
            Row(
              children: <Widget>[
                const SizedBox(width: AppSpacing.s4),
                Icon(Icons.route_rounded, size: 16, color: AppColors.textSecondary),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    context.l10n.t(distanceKey!, <String, Object?>{
                      'km': distanceKm!.fmt(1),
                    }),
                    key: _distanceKey,
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ],
          AppSpacing.h12,
          Divider(height: 1, color: AppColors.border),
          AppSpacing.h8,
          if (phone == null)
            Text(
              context.l10n.t(phoneMissingKey),
              key: _phoneKey,
              style: AppTextStyles.body13(AppColors.textSecondary),
            )
          else
            // The whole row is the button. A number at a door is read aloud and
            // dialled, so it is set larger than body with tabular figures and
            // letter spacing — the digits line up and do not run together — and
            // the call affordance sits at the leading edge where a thumb finds
            // it without aiming.
            Material(
              color: AppColors.surfaceMuted,
              borderRadius: AppRadius.mdAll,
              child: InkWell(
                key: ValueKey<String>('kitchen-delivery-$id-call'),
                borderRadius: AppRadius.mdAll,
                onTap: () => _call(phone!),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s12,
                    vertical: AppSpacing.s12,
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.call_rounded, size: 20, color: AppColors.primary),
                      AppSpacing.w8,
                      Expanded(
                        child: Text(
                          phone!,
                          key: _phoneKey,
                          textDirection: TextDirection.ltr,
                          style: AppTextStyles.h3(AppColors.textPrimary).copyWith(
                            letterSpacing: 1.2,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _call(String number) async {
    final Uri uri = Uri(scheme: 'tel', path: number);
    try {
      await launchUrl(uri);
    } catch (_) {
      // No dialler on this device. The number stays on screen, which is the part
      // that matters at a door.
    }
  }
}

class _StageChip extends StatelessWidget {
  const _StageChip({required this.stage});

  final KitchenDeliveryStage stage;

  @override
  Widget build(BuildContext context) {
    final (Color background, Color foreground) = switch (stage) {
      KitchenDeliveryStage.delivered => (AppColors.successBg, AppColors.success),
      KitchenDeliveryStage.cancelled => (AppColors.dangerBg, AppColors.danger),
      KitchenDeliveryStage.toCustomer => (AppColors.infoBg, AppColors.info),
      _ => (AppColors.warningBg, AppColors.warning),
    };
    return Container(
      key: const ValueKey<String>('kitchen-delivery-stage'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s10,
        vertical: AppSpacing.s4,
      ),
      decoration: BoxDecoration(color: background, borderRadius: AppRadius.pillAll),
      child: Text(
        context.l10n.t(stage.labelKey),
        style: AppTextStyles.caption11Strong(foreground),
      ),
    );
  }
}

/// The captain's next move, on the screen where he is standing.
///
/// These three actions used to live on the trip screen only, so a captain on a
/// kitchen order had to leave the two addresses he was driving between to press
/// a button. The stage decides the button, because the stage is the trip's own
/// clock read back to him: `toKitchen` means `arrived_at` is still null,
/// `atKitchen` means he has arrived, `toCustomer` means the food is on the bike.
/// There is no second source of truth for it to drift from.
class KitchenDeliveryActionBar extends StatelessWidget {
  const KitchenDeliveryActionBar({
    super.key,
    required this.delivery,
    required this.busy,
    this.startedAt,
    this.onArrived,
    this.onPickedUp,
    this.onDelivered,
  });

  final KitchenDelivery delivery;
  final bool busy;

  /// When the food left the kitchen, when the app knows it.
  ///
  /// The server refuses a delivery inside two minutes of it
  /// (`TOO_EARLY_TO_COMPLETE`, 20261217), so the button waits instead of failing
  /// in his hand. The ride flow keeps the same guard and the same two minutes.
  final DateTime? startedAt;

  final VoidCallback? onArrived;
  final VoidCallback? onPickedUp;
  final VoidCallback? onDelivered;

  static const String barKey = 'kitchen-delivery-action-bar';

  static const Duration minRide = Duration(minutes: 2);

  bool get _tooSoon {
    final DateTime? started = startedAt;
    if (started == null) return false;
    return DateTime.now().difference(started) < minRide;
  }

  @override
  Widget build(BuildContext context) {
    final (String? labelKey, VoidCallback? action, String? who, String? whoKey) =
        switch (delivery.stage) {
      KitchenDeliveryStage.toKitchen => (
          'kitchenDeliveryActionArrived',
          onArrived,
          delivery.kitchenName,
          'kitchenDeliveryActionFrom',
        ),
      KitchenDeliveryStage.atKitchen => (
          'kitchenDeliveryActionPickedUp',
          onPickedUp,
          delivery.kitchenName,
          'kitchenDeliveryActionFrom',
        ),
      KitchenDeliveryStage.toCustomer => (
          'kitchenDeliveryActionDelivered',
          onDelivered,
          delivery.customer,
          'kitchenDeliveryActionTo',
        ),
      // Delivered and cancelled are closed. A bar with nothing in it is worse
      // than no bar: this screen ends where the money does.
      _ => (null, null, null, null),
    };

    if (labelKey == null || action == null) return const SizedBox.shrink();

    final bool waiting = delivery.stage == KitchenDeliveryStage.toCustomer && _tooSoon;
    final bool blocked = busy || waiting;

    return Container(
      key: const ValueKey<String>(KitchenDeliveryActionBar.barKey),
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.s16,
        AppSpacing.s12,
        AppSpacing.s16,
        AppSpacing.s12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Who he is looking for, under the button he is about to press. He
          // should never have to scroll up to remember the name at the door.
          if (who != null && whoKey != null) ...<Widget>[
            Text(
              context.l10n.t(whoKey, <String, Object?>{'name': who}),
              key: const ValueKey<String>('kitchen-delivery-action-who'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h8,
          ],
          if (waiting) ...<Widget>[
            Text(
              context.l10n.t('kitchenDeliveryDeliverTooSoon'),
              key: const ValueKey<String>('kitchen-delivery-action-wait'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h8,
          ],
          // Text alone, no icon. `FilledButton.icon` puts the icon and the label
          // in a Row and hands the label what is left over; in RTL that came to
          // about 90 px for a 100 px label, and «وصلت المطبخ» rendered as
          // «وصلت...». The caption above already says which door this is, so the
          // icon was decoration that cost the only words the button has.
          SizedBox(
            height: 48,
            child: FilledButton(
              key: const ValueKey<String>('kitchen-delivery-action'),
              onPressed: blocked ? null : action,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48),
                textStyle: AppTextStyles.body13Strong(Colors.white),
              ),
              child: Text(
                busy ? '...' : context.l10n.t(labelKey),
                maxLines: 1,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
