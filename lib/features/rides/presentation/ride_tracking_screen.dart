import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/realtime/location_broadcast.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../core/widgets/pin_display.dart';
import '../../../core/widgets/rating_stars.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/widgets/trip_timeline.dart';
import '../domain/entities/ride_models.dart';
import '../providers/ride_providers.dart';
import 'widgets/ride_map.dart';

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
            final RideCaptain? liveCaptain = position == null || ride.captain == null
                ? ride.captain
                : ride.captain!.copyWith(lat: position.lat, lng: position.lng);
            final double _distance = distanceKm(ride.from.asLocation, ride.to.asLocation);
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
                      vehicleIcon: Icons.local_taxi_rounded,
                    ),
                    AppSpacing.h16,
                    AppCard(
                      semanticLabel: context.l10n.t('rideStatus'),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.schedule_rounded, size: 18, color: AppColors.primary),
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
                              'price': ride.price.toStringAsFixed(0),
                            }),
                            style: AppTextStyles.h4(AppColors.primaryDeep),
                          ),
                        ],
                      ),
                    ),
                    AppSpacing.h16,
                    Container(
                      key: const ValueKey<String>('tracking-distance'),
                      margin: EdgeInsets.symmetric(horizontal: AppSpacing.s16),
                      padding: EdgeInsets.all(AppSpacing.s16),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: _TrackDetail(
                              icon: Icons.route_outlined,
                              label: context.l10n.t('distance'),
                              value:
                                  '${_distance.toStringAsFixed(1)} ${context.l10n.t('km')}',
                            ),
                          ),
                          Container(width: 1, height: 40, color: AppColors.border),
                          Expanded(
                            child: _TrackDetail(
                              icon: Icons.access_time_rounded,
                              label: context.l10n.t('estimatedTime'),
                              value:
                                  '${_estimateMinutes(_distance)} ${context.l10n.t('minutes')}',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (ride.hasPin && ride.status != RideStatus.completed && ride.status != RideStatus.cancelled) ...<Widget>[
                      AppSpacing.h16,
                      AppCard(
                        key: const ValueKey<String>('tracking-pin'),
                        color: AppColors.primarySoft,
                        semanticLabel: context.l10n.t('ridePinHint'),
                        child: Column(
                          children: <Widget>[
                            PinDisplay(pin: ride.pin!, label: context.l10n.t('ridePinLabel')),
                            AppSpacing.h8,
                            Text(
                              context.l10n.t('ridePinDesc'),
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (ride.captain != null) ...<Widget>[
                      AppSpacing.h16,
                      _CaptainCard(ride: ride.copyWith(captain: liveCaptain)),
                    ],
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

  int _estimateMinutes(double km) {
    if (km <= 0) return 0;
    return (km / 30 * 60).ceil();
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
      message: context.l10n.t('rideCancelConfirmBody'),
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
        SnackBar(content: Text(context.l10n.t('rideCancelled'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _CaptainCard extends StatelessWidget {
  const _CaptainCard({required this.ride});

  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final RideCaptain captain = ride.captain!;
    return AppCard(
      key: const ValueKey<String>('tracking-captain-card'),
      semanticLabel: context.l10n.t('rideCaptainData', <String, Object?>{'name': captain.name}),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 26,
                backgroundColor: AppColors.primarySoft,
                backgroundImage:
                    captain.photoUrl == null ? null : NetworkImage(captain.photoUrl!),
                child: captain.photoUrl == null
                    ? Text(
                        captain.name.characters.first,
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
                            captain.name,
                            style: AppTextStyles.h4(AppColors.textPrimary),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (captain.verified) ...<Widget>[
                          AppSpacing.w4,
                          const Icon(Icons.verified_rounded, size: 16, color: AppColors.success),
                        ],
                      ],
                    ),
                    Row(
                      children: <Widget>[
                        RatingStars(rating: captain.rating, size: 14),
                        AppSpacing.w4,
                        Text(
                          captain.rating.toStringAsFixed(1),
                          style: AppTextStyles.caption11(AppColors.textSecondary),
                        ),
                        AppSpacing.w8,
                        Text(
                          context.l10n.t('rideCaptainExperience', <String, Object?>{
                            'years': captain.yearsExperience,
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
          if (captain.vehicleLine.isNotEmpty) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Icon(Icons.directions_car_rounded, size: 16, color: AppColors.textSecondary),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    captain.vehicleLine,
                    style: AppTextStyles.caption11(AppColors.textPrimary),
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
                  onPressed: captain.phone.isEmpty ? null : () => _call(captain.phone),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey<String>('tracking-chat'),
                  label: context.l10n.t('rideChat'),
                  icon: Icons.chat_bubble_rounded,
                  height: 44,
                  onPressed: () => context.pushRideChat(ride.id),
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
    await Clipboard.setData(
      ClipboardData(
        text: context.l10n.t('rideShareTitle', <String, Object?>{'id': ride.id}),
      ),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.t('rideShareCopied'))),
    );
  }
}

class _TrackDetail extends StatelessWidget {
  const _TrackDetail({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, color: AppColors.primary, size: 22),
        SizedBox(height: AppSpacing.s8),
        Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
        SizedBox(height: AppSpacing.s4),
        Text(value, style: AppTextStyles.h4(AppColors.textPrimary).copyWith(fontWeight: FontWeight.w800)),
      ],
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
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            color: sent ? AppColors.success : AppColors.danger,
            shape: BoxShape.circle,
            boxShadow: AppShadow.md,
          ),
          child: Icon(
            sent ? Icons.check_rounded : Icons.sos_rounded,
            color: Colors.white,
            size: 26,
          ),
        ),
      ),
    );
  }
}
