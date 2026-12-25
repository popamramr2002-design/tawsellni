import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/realtime/location_broadcast.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../core/widgets/pin_display.dart';
import '../../../core/widgets/rating_stars.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/widgets/trip_timeline.dart';
import '../data/ride_repository.dart';
import '../domain/entities/ride_models.dart';
import '../providers/ride_providers.dart';
import '../../safety/data/female_only_store.dart';
import '../../safety/data/female_only_window.dart';
import '../../safety/providers/safety_providers.dart';
import 'widgets/ride_map.dart';
import '../../../core/format/numbers.dart';

double _totalDistance(Ride ride) {
  final List<RidePlace> points = <RidePlace>[ride.from, ...ride.stops, ride.to];
  double total = 0;
  for (int i = 0; i + 1 < points.length; i++) {
    total += distanceKm(points[i].asLocation, points[i + 1].asLocation);
  }
  return total;
}

/// `/ride/tracking/:id` — live ride, captain card, PIN and SOS.
class RideTrackingScreen extends ConsumerStatefulWidget {
  const RideTrackingScreen({super.key, required this.rideId});

  static const String screenKey = 'ride-tracking-screen';

  final String rideId;

  @override
  ConsumerState<RideTrackingScreen> createState() => _RideTrackingScreenState();
}

class _RideTrackingScreenState extends ConsumerState<RideTrackingScreen> {
  Timer? _sosTimer;
  bool _sosSent = false;
  bool _busy = false;

  @override
  void dispose() {
    _sosTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<Ride?> async = ref.watch(rideLiveProvider(widget.rideId));

    return Scaffold(
      key: const ValueKey<String>(RideTrackingScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.l10n.t('rideTracking')),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 4, height: 88),
          error: (Object error, _) => ErrorState(
            message: context.l10n.t('rideLoadFailed'),
            onRetry: () => ref.invalidate(rideLiveProvider(widget.rideId)),
          ),
          data: (Ride? ride) {
            if (ride == null) {
              return EmptyState(
                title: context.l10n.t('rideNotFound'),
                message: context.l10n.t('rideNotFoundDesc'),
                icon: Icons.near_me_disabled_rounded,
              );
            }
            // ADR-002: positions arrive over broadcast; the ride row (status,
            // captain, PIN) still comes from the durable postgres stream.
            final LocationBroadcastPayload? position =
                ref.watch(captainPositionProvider(widget.rideId)).value;
            final RideCaptain? baseCaptain = ride.captain;
            final RideCaptain? liveCaptain = position == null || baseCaptain == null
                ? baseCaptain
                : baseCaptain.copyWith(lat: position.lat, lng: position.lng);
            // The PIN is optional in the row: keep it trimmed and null-safe so a
            // ride without one still renders instead of throwing.
            final String pin = (ride.pin ?? '').trim();
            return Stack(
              children: <Widget>[
                ListView(
                  padding: AppSpacing.page,
                  children: <Widget>[
                    RideMap(
                      from: ride.from,
                      to: ride.to,
                      captain: liveCaptain,
                      height: 240,
                      interactive: true,
                      vehicleIcon: Icons.two_wheeler_rounded,
                    ),
                    AppSpacing.h16,
                    _EtaCard(ride: ride, captain: liveCaptain),
                    AppSpacing.h16,
                    AppCard(
                      semanticLabel: context.l10n.t('rideStatus'),
                      child: Row(
                        children: <Widget>[
                          Icon(_statusIcon(ride.status), size: 18, color: AppColors.primary),
                          AppSpacing.w12,
                          Expanded(
                            child: Text(
                              _statusLabel(context, ride.status),
                              key: const ValueKey<String>('tracking-status'),
                              style: AppTextStyles.h4(AppColors.textPrimary),
                            ),
                          ),
                          Text(
                            context.l10n.t('ridePriceShort', <String, Object?>{
                              'price': ride.price.fmt(0),
                            }),
                            style: AppTextStyles.h4(AppColors.primaryDeep),
                          ),
                        ],
                      ),
                    ),
                    if (ride.status == RideStatus.confirmed) ...<Widget>[
                      AppSpacing.h16,
                      // 0076: while the ride is still searching and no female
                      // captain is around, the choice is hers — wait, or widen
                      // this ride. Never a silent fallback to a male captain.
                      _FemaleOnlyWaitCard(rideId: ride.id, from: ride.from),
                    ],
                    // The rider's half of the start gate. It sits directly
                    // under the map and the ETA, not at the bottom of the
                    // screen: the captain asks for these four digits at the
                    // door, and a card below the timeline is a card nobody
                    // scrolls to. The delivery code is a different code, at
                    // the other end of the trip, in its own card below.
                    if (ride.status != RideStatus.confirmed && ride.status.isLive)
                      _RidePinCard(rideId: ride.id, pin: pin),
                    // 0076-stage4: who is coming and how far along the trip is
                    // come before the evidence cards — the rider opens this
                    // screen to answer "where is he", not "what is the code".
                    AppSpacing.h16,
                    _CaptainCard(captain: liveCaptain, rideId: ride.id),
                    AppSpacing.h16,
                    AppCard(
                      semanticLabel: context.l10n.t('rideStages'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(context.l10n.t('rideStages'), style: AppTextStyles.h4(AppColors.textPrimary)),
                          AppSpacing.h12,
                          TripTimeline(key: const ValueKey<String>('tracking-timeline'), steps: _steps(ride)),
                        ],
                      ),
                    ),
                    AppSpacing.h16,
                    _TripDetailsCard(ride: ride),
                    AppSpacing.h16,
                    AppCard(
                      key: const ValueKey<String>('tracking-distance'),
                      semanticLabel: context.l10n.t('rideFareDetails'),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.route_rounded, size: 18, color: AppColors.primary),
                          AppSpacing.w12,
                          Expanded(
                            child: Text(
                              '${context.l10n.t('rideDistanceLabel')}: ${_totalDistance(ride).fmt(1)} ${context.l10n.t('km')}',
                              key: const ValueKey<String>('tracking-distance-text'),
                              style: AppTextStyles.body13(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // The captain asks for these four digits at the door, and
                    // the trip cannot close until they pass. Shown from the
                    // moment a captain is on the ride until it closes.
                    if (ride.status != RideStatus.confirmed && ride.status.isLive) ...<Widget>[
                      AppSpacing.h16,
                      _DeliveryCodeCard(rideId: ride.id),
                    ],
                    if (ride.status.canCancel) ...<Widget>[
                      AppSpacing.h16,
                      SecondaryButton(
                        key: const ValueKey<String>('tracking-cancel'),
                        label: context.l10n.t('rideCancel'),
                        icon: Icons.close_rounded,
                        onPressed: _busy ? null : () => _cancel(ride),
                      ),
                    ],
                    const SizedBox(height: 120),
                  ],
                ),
                PositionedDirectional(
                  end: AppSpacing.s20,
                  bottom: AppSpacing.s24,
                  child: _SosButton(
                    sent: _sosSent,
                    onPressedDown: _startSosHold,
                    onReleased: _cancelSosHold,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<TripTimelineStep> _steps(Ride ride) {
    final int step = ride.status.step;
    TripTimelineStep at(int index, String label, DateTime? time) => TripTimelineStep(
          label: label,
          time: _time(time),
          done: step > index || ride.status == RideStatus.completed,
          active: step == index && ride.status != RideStatus.completed,
        );
    return <TripTimelineStep>[
      at(0, context.l10n.t('rideStageConfirmed'), ride.createdAt),
      at(1, context.l10n.t('rideStageBeforeCaptain'), ride.acceptedAt),
      at(2, context.l10n.t('rideStageStarted'), ride.startedAt),
      at(3, context.l10n.t('rideStageArrived'), ride.arrivedAt),
      at(4, context.l10n.t('rideStageEnded'), ride.completedAt),
    ];
  }

  IconData _statusIcon(RideStatus status) {
    switch (status) {
      case RideStatus.confirmed:
        return Icons.search_rounded;
      case RideStatus.accepted:
        return Icons.two_wheeler_rounded;
      case RideStatus.inProgress:
        return Icons.navigation_rounded;
      case RideStatus.arrived:
        return Icons.location_on_rounded;
      case RideStatus.completed:
        return Icons.check_circle_rounded;
      case RideStatus.cancelled:
        return Icons.cancel_rounded;
    }
  }

  /// Status wording comes from the ARB so a rider switching to English does not
  /// see an Arabic status in an English screen (the enum stays data-only).
  String _statusLabel(BuildContext context, RideStatus status) {
    switch (status) {
      case RideStatus.confirmed:
        return context.l10n.t('rideStatusConfirmed');
      case RideStatus.accepted:
        return context.l10n.t('rideStatusAccepted');
      case RideStatus.inProgress:
        return context.l10n.t('rideStatusInProgress');
      case RideStatus.arrived:
        return context.l10n.t('rideStatusArrived');
      case RideStatus.completed:
        return context.l10n.t('rideStatusCompleted');
      case RideStatus.cancelled:
        return context.l10n.t('rideStatusCancelled');
    }
  }

  String? _time(DateTime? value) {
    if (value == null) return null;
    final String hh = value.hour.toString().padLeft(2, '0');
    final String mm = value.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  void _startSosHold() {
    _sosTimer?.cancel();
    _sosTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      unawaited(_confirmSos());
    });
  }

  void _cancelSosHold() {
    _sosTimer?.cancel();
    _sosTimer = null;
  }

  Future<void> _confirmSos() async {
    final bool ok = await ConfirmationDialog.show(
      context,
      title: context.l10n.t('rideSosConfirmTitle'),
      message: context.l10n.t('rideSosConfirmBody'),
      confirmLabel: context.l10n.t('rideSosSend'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(rideRepositoryProvider).triggerSos(widget.rideId);
      if (!mounted) return;
      setState(() => _sosSent = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('tracking-sos-sent'),
          content: Text(context.l10n.t('sosSent')),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.t('sosFailed'))),
      );
    }
  }

  Future<void> _cancel(Ride ride) async {
    final bool ok = await ConfirmationDialog.show(
      context,
      title: context.l10n.t('rideCancelConfirmTitle'),
      // The fee line only makes sense once a captain has the ride: before that
      // there is nothing to charge for, and a warning about a fee that cannot
      // apply reads as a threat.
      message: context.l10n.t(
        ride.status == RideStatus.accepted
            ? 'rideCancelConfirmBody'
            : 'rideCancelConfirmBodyNoFee',
      ),
      confirmLabel: context.l10n.t('rideCancelYes'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(rideRepositoryProvider).cancelRide(
            ride.id,
            reason: context.l10n.t('rideCancelledByRider'),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('tracking-cancel-done'),
          content: Text(context.l10n.t('rideCancelled')),
        ),
      );
    } on RideCancelRefused {
      // The backend answered and said no: the ride is past the point where a
      // rider may cancel it. Retrying will not help, so say what the state is
      // and who to call instead of asking the rider to try again.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('tracking-cancel-blocked'),
          content: Text(context.l10n.t('rideCancelBlocked')),
        ),
      );
    } catch (_) {
      // A cancel that did not go through at all: the ride is still live and the
      // rider would otherwise be waiting for a captain who is still coming.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('tracking-cancel-failed'),
          content: Text(context.l10n.t('rideCancelFailed')),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// Arrival estimate (Uber/Careem pattern): captain distance to pickup and
/// minutes to destination, computed from the live captain position.
class _EtaCard extends StatelessWidget {
  const _EtaCard({required this.ride, required this.captain});

  final Ride ride;
  final RideCaptain? captain;

  @override
  Widget build(BuildContext context) {
    if (ride.status == RideStatus.cancelled ||
        ride.status == RideStatus.completed) {
      return const SizedBox.shrink();
    }
    final RideCaptain? c = captain;
    String message;
    IconData icon;
    Color accent;
    if (ride.status == RideStatus.arrived) {
      message = context.l10n.t('rideEtaArrived');
      icon = Icons.location_on_rounded;
      accent = AppColors.success;
    } else if (c == null || ride.status == RideStatus.confirmed) {
      message = context.l10n.t('rideEtaSearching');
      icon = Icons.search_rounded;
      accent = AppColors.primary;
    } else if (c.hasPosition) {
      final bool toDropoff = ride.status == RideStatus.inProgress;
      final RidePlace target = toDropoff ? ride.to : ride.from;
      final double km = distanceKm(
        RideLocation(lat: c.lat!, lng: c.lng!),
        target.asLocation,
      );
      final int minutes = math.max(1, (km / 22 * 60).round());
      message = toDropoff
          ? context.l10n.t('rideEtaToDropoff', <String, Object?>{
              'minutes': minutes,
            })
          : context.l10n.t('rideEtaToPickup', <String, Object?>{
              'km': km.fmt(1),
              'minutes': minutes,
            });
      icon = Icons.timer_outlined;
      accent = AppColors.primary;
    } else {
      // A captain exists — he accepted — we just have no position from him yet.
      // Saying «جاري البحث عن كابتن قريب…» here put two contradictory sentences
      // on one screen: the status strip said «قبل الكابتن» and this card, above
      // it, said nobody had accepted yet. The search sentence belongs to the
      // branch above, where there is no captain at all.
      message = context.l10n.t('rideEtaCaptainAssigned');
      icon = Icons.my_location_rounded;
      accent = AppColors.textSecondary;
    }
    return AppCard(
      key: const ValueKey<String>('tracking-eta'),
      color: AppColors.primarySoft,
      borderColor: AppColors.primary.withValues(alpha: 0.18),
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.surface,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: accent),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  context.l10n.t('rideEtaTitle'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  key: const ValueKey<String>('tracking-eta-text'),
                  style: AppTextStyles.body13(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Route, payment and vehicle summary (competitor-style trip details card).
class _TripDetailsCard extends StatelessWidget {
  const _TripDetailsCard({required this.ride});

  final Ride ride;

  String _paymentLabel(BuildContext context, String code) => switch (code) {
        'wallet' => context.l10n.t('rideWallet'),
        'visa' => context.l10n.t('rideVisa'),
        _ => context.l10n.t('rideCash'),
      };

  @override
  Widget build(BuildContext context) {
    final String vehicle = ride.vehicleLabel.trim();
    return AppCard(
      key: const ValueKey<String>('tracking-trip-details'),
      semanticLabel: context.l10n.t('rideTripDetails'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t('rideTripDetails'),
            style: AppTextStyles.h4(AppColors.textPrimary),
          ),
          const SizedBox(height: AppSpacing.s12),
          _row(
            context,
            icon: Icons.trip_origin_rounded,
            label: context.l10n.t('rideFromLabel'),
            value: ride.from.label,
            iconColor: AppColors.primary,
          ),
          const SizedBox(height: AppSpacing.s8),
          _row(
            context,
            icon: Icons.place_rounded,
            label: context.l10n.t('rideToLabel'),
            value: ride.to.label,
            iconColor: AppColors.secondary,
          ),
          for (int i = 0; i < ride.stops.length; i++) ...<Widget>[
            const SizedBox(height: AppSpacing.s8),
            _row(
              context,
              icon: Icons.pin_drop_rounded,
              label: 'وجهة ${i + 2}',
              value: ride.stops[i].label,
              iconColor: AppColors.info,
            ),
          ],
          const Divider(height: AppSpacing.s20),
          _row(
            context,
            icon: Icons.payments_rounded,
            label: context.l10n.t('ridePaymentLabel'),
            value: _paymentLabel(context, ride.paymentMethod),
            iconColor: AppColors.textSecondary,
          ),
          if (vehicle.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.s8),
            _row(
              context,
              icon: Icons.two_wheeler_rounded,
              label: context.l10n.t('rideVehicleLabel'),
              value: vehicle,
              iconColor: AppColors.textSecondary,
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    required Color iconColor,
  }) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: iconColor),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body13(),
                ),
              ],
            ),
          ),
        ],
      );
}

class _CaptainCard extends StatelessWidget {
  const _CaptainCard({required this.captain, required this.rideId});

  final RideCaptain? captain;
  final String rideId;

  @override
  Widget build(BuildContext context) {
    final RideCaptain? riderCaptain = captain;
    // A ride can exist before the captain row resolves. Show nothing rather
    // than crash on a missing captain.
    if (riderCaptain == null) return const SizedBox.shrink();
    final String captainName = riderCaptain.name.trim();
    final String displayName = captainName.isEmpty ? 'كابتن' : captainName;
    final String photo = riderCaptain.photoUrl?.trim() ?? '';
    return AppCard(
      key: const ValueKey<String>('tracking-captain-card'),
      semanticLabel: context.l10n.t('rideCaptainData', <String, Object?>{'name': displayName}),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 26,
                backgroundColor: AppColors.primarySoft,
                backgroundImage: photo.isEmpty ? null : NetworkImage(photo),
                child: photo.isEmpty
                    ? Text(
                        captainName.isEmpty ? 'ك' : captainName.characters.first,
                        style: AppTextStyles.h3(AppColors.primaryDeep),
                      )
                    : null,
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            displayName,
                            style: AppTextStyles.h4(AppColors.textPrimary),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (riderCaptain.verified) ...<Widget>[
                          AppSpacing.w4,
                          Icon(Icons.verified_rounded, size: 16, color: AppColors.success),
                        ],
                      ],
                    ),
                    Row(
                      children: <Widget>[
                        RatingStars(rating: riderCaptain.rating, size: 14),
                        AppSpacing.w4,
                        Text(
                          riderCaptain.rating.fmt(1),
                          style: AppTextStyles.caption11(AppColors.textSecondary),
                        ),
                        AppSpacing.w8,
                        Text(
                          context.l10n.t('rideCaptainExperience', <String, Object?>{
                            'years': riderCaptain.yearsExperience,
                          }),
                          style: AppTextStyles.micro9(AppColors.textTertiary),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (riderCaptain.vehicleLine.isNotEmpty) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Icon(Icons.directions_car_rounded, size: 16, color: AppColors.textSecondary),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    riderCaptain.vehicleLine,
                    style: AppTextStyles.caption11(),
                  ),
                ),
              ],
            ),
          ],
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey<String>('tracking-call'),
                  label: context.l10n.t('rideCall'),
                  icon: Icons.call_rounded,
                  height: 44,
                  onPressed: riderCaptain.phone.isEmpty ? null : () => _call(riderCaptain.phone),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey<String>('tracking-chat'),
                  label: context.l10n.t('rideChat'),
                  icon: Icons.chat_bubble_rounded,
                  height: 44,
                  onPressed: () => context.pushRideChat(rideId),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey<String>('tracking-share'),
                  label: context.l10n.t('rideShare'),
                  icon: Icons.share_rounded,
                  height: 44,
                  onPressed: () => _share(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _call(String phone) async {
    final Uri uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _share(BuildContext context) async {
    // Respect the rider's share_eta toggle stored with the request.
    try {
      final dynamic row = await Supabase.instance.client
          .from('trips')
          .select('request:requests(safety_snapshot)')
          .eq('id', rideId)
          .maybeSingle();
      final dynamic snapshot = (row is Map) ? (row['request']?['safety_snapshot']) : null;
      if (snapshot is Map && snapshot['share_eta'] == false) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.t('shareEtaDisabled'))),
        );
        return;
      }
    } catch (_) {
      // Fall through to sharing on any lookup error.
    }
    await Clipboard.setData(
      ClipboardData(
        text: context.l10n.t('rideShareTitle', <String, Object?>{'id': rideId}),
      ),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.t('rideShareCopied'))),
    );
  }
}

/// The four digits the rider reads to the captain before the trip starts.
///
/// The captain's start action refuses to move the trip without a fresh
/// `verify_ride_pin` for this code, so a rider who cannot see it turns the gate
/// into a deadlock: the captain asks, she has nothing to read, three wrong tries
/// lock the input, and the ride stalls with her in the car.
///
/// The code normally arrives on the ride row. When it does not (a payload built
/// before the column was read, a select list that omitted it) it is read again
/// straight from her own request row, because the one thing this card may never
/// do is render nothing while the captain is being told to ask for it.
class _RidePinCard extends ConsumerWidget {
  const _RidePinCard({required this.rideId, required this.pin});

  final String rideId;
  final String pin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String fromRow = pin.trim();
    final String code = fromRow.isNotEmpty
        ? fromRow
        : (ref.watch(riderRidePinProvider(rideId)).valueOrNull ?? '').trim();
    if (code.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s16),
      child: AppCard(
        key: const ValueKey<String>('tracking-pin'),
        color: AppColors.primarySoft,
        semanticLabel: context.l10n.t('ridePinHint'),
        child: Column(
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(Icons.password_rounded, size: 16, color: AppColors.primaryDeep),
                AppSpacing.w8,
                Text(
                  context.l10n.t('ridePinLabel'),
                  style: AppTextStyles.h4(AppColors.primaryDeep),
                ),
              ],
            ),
            AppSpacing.h8,
            PinDisplay(pin: code),
            AppSpacing.h8,
            Text(
              context.l10n.t('ridePinDesc'),
              textAlign: TextAlign.center,
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// The four digits the rider hands the captain when the trip ends.
///
/// `advance_trip('delivered')` will not close a trip until
/// `verify_delivery_code` has passed (0075), and the captain asks for them at
/// the door. They are not a password to keep: they are how the rider proves
/// the trip reached the right person. Renders nothing when the code is
/// unknown, so a database that cannot answer leaves the screen as it was.
///
/// It is deliberately not the same card as the ride code above: a different
/// icon, a different colour, and words that say when it is used. Two four-digit
/// codes on one screen with nothing to tell them apart is how a rider reads the
/// wrong one out and the captain types it at the wrong end of the trip.
class _DeliveryCodeCard extends ConsumerWidget {
  const _DeliveryCodeCard({required this.rideId});

  final String rideId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? code = ref.watch(riderDeliveryCodeProvider(rideId)).valueOrNull;
    if (code == null || code.trim().isEmpty) return const SizedBox.shrink();
    return AppCard(
      key: const ValueKey<String>('tracking-delivery-code'),
      color: AppColors.primarySoft,
      borderColor: AppColors.warning,
      semanticLabel: context.l10n.t('deliveryCodeLabel'),
      child: Column(
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(Icons.qr_code_2_rounded, size: 16, color: AppColors.warning),
              AppSpacing.w8,
              Text(
                context.l10n.t('deliveryCodeLabel'),
                style: AppTextStyles.h4(AppColors.warning),
              ),
            ],
          ),
          AppSpacing.h8,
          PinDisplay(pin: code),
          AppSpacing.h8,
          Text(
            context.l10n.t('deliveryCodeNote'),
            textAlign: TextAlign.center,
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _SosButton extends StatelessWidget {
  const _SosButton({
    required this.sent,
    required this.onPressedDown,
    required this.onReleased,
  });

  final bool sent;
  final VoidCallback onPressedDown;
  final VoidCallback onReleased;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.l10n.t('rideSosLongPress'),
      child: GestureDetector(
        key: const ValueKey<String>('tracking-sos'),
        onLongPressStart: (_) => onPressedDown(),
        onLongPressEnd: (_) => onReleased(),
        onLongPressCancel: onReleased,
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: sent ? AppColors.success : AppColors.danger,
            shape: BoxShape.circle,
            boxShadow: AppShadow.md,
          ),
          // The Material `sos_rounded` glyph draws the letters small enough
          // that at shipping size they read as the digits 505. A safety
          // control has to be unmistakable at a glance, so the letters are
          // drawn as text at a size a frightened person can read.
          child: Center(
            child: sent
                ? const Icon(Icons.check_rounded, color: Colors.white, size: 30)
                : Text(
                    context.l10n.t('rideSosButtonLabel'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                      height: 1,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// «لا سائقات متاحات» while the ride is still searching (0076).
///
/// The database is what rejects a male captain, and the rider's preference is
/// never changed behind her back: this card offers the two things she can
/// actually do — keep waiting, or widen *this* ride (`relax_female_only`). It
/// renders only when the preference is on for the current window, the ride is
/// still open, and the live count of female captains is zero.
class _FemaleOnlyWaitCard extends ConsumerStatefulWidget {
  const _FemaleOnlyWaitCard({required this.rideId, required this.from});

  final String rideId;
  final RidePlace from;

  @override
  ConsumerState<_FemaleOnlyWaitCard> createState() => _FemaleOnlyWaitCardState();
}

class _FemaleOnlyWaitCardState extends ConsumerState<_FemaleOnlyWaitCard> {
  bool _busy = false;
  bool _dismissed = false;

  Future<void> _widen() async {
    final FemaleOnlyStore? store = ref.read(femaleOnlyStoreProvider);
    if (store == null) return;
    setState(() => _busy = true);
    try {
      await store.relaxRequest(widget.rideId);
      final Set<String> current = ref.read(relaxedRidesProvider);
      ref.read(relaxedRidesProvider.notifier).state = <String>{...current, widget.rideId};
      if (mounted) showAppSnack(context, context.l10n.t('femaleOnlyWidened'));
    } catch (_) {
      if (mounted) showAppSnack(context, context.l10n.t('femaleOnlyWidenFailed'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();
    final FemaleOnlyWindow? window = ref.watch(femaleOnlyWindowProvider).valueOrNull;
    if (window == null || window.isActiveAt(DateTime.now()) != true) {
      return const SizedBox.shrink();
    }
    if (ref.watch(relaxedRidesProvider).contains(widget.rideId)) {
      return const SizedBox.shrink();
    }
    final int? count = ref
        .watch(captainAvailabilityProvider(
          (lat: widget.from.lat, lng: widget.from.lng, femaleOnly: true),
        ))
        .valueOrNull;
    if (count == null || count > 0) return const SizedBox.shrink();

    return AppCard(
      key: const ValueKey<String>('female-only-wait-card'),
      color: AppColors.warning.withValues(alpha: 0.08),
      borderColor: AppColors.warning.withValues(alpha: 0.35),
      semanticLabel: context.l10n.t('femaleOnlyWaitingTitle'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.hourglass_empty_rounded, size: 18, color: AppColors.warning),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  context.l10n.t('femaleOnlyWaitingTitle'),
                  style: AppTextStyles.h4(AppColors.textPrimary),
                ),
              ),
            ],
          ),
          AppSpacing.h4,
          Text(
            context.l10n.t('femaleOnlyWaitingBody'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey<String>('female-only-wait'),
                  label: context.l10n.t('femaleOnlyWait'),
                  onPressed: _busy ? null : () => setState(() => _dismissed = true),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: AppButton(
                  key: const ValueKey<String>('female-only-widen'),
                  label: context.l10n.t('femaleOnlyWiden'),
                  loading: _busy,
                  onPressed: _busy ? null : _widen,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
