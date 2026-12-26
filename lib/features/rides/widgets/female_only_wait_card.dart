import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../../safety/data/female_only_store.dart';
import '../../safety/data/female_only_window.dart';
import '../../safety/providers/safety_providers.dart';
import '../domain/entities/ride_models.dart';
import '../providers/ride_providers.dart';

/// «لا سائقات متاحات» while the ride is still searching (0076).
///
/// The database is what rejects a male captain, and the rider's preference is
/// never changed behind her back: this card offers the two things she can
/// actually do — keep waiting, or widen *this* ride (`relax_female_only`). It
/// renders only when the preference is on for the current window, the ride is
/// still open, and the live count of female captains is zero.
class FemaleOnlyWaitCard extends ConsumerStatefulWidget {
  const FemaleOnlyWaitCard({
    super.key,
    required this.rideId,
    required this.from,
    this.relaxed = false,
  });

  final String rideId;
  final RidePlace from;

  /// `requests.female_only_relaxed`: she already widened this ride. The card
  /// then states it instead of offering to widen a second time — and it states
  /// it from the row, so a restart does not put the offer back.
  final bool relaxed;

  @override
  ConsumerState<FemaleOnlyWaitCard> createState() => FemaleOnlyWaitCardState();
}

class FemaleOnlyWaitCardState extends ConsumerState<FemaleOnlyWaitCard> {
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
    final bool widened =
        widget.relaxed || ref.watch(relaxedRidesProvider).contains(widget.rideId);
    if (widened) {
      // The widening is done. Saying so is the point: she agreed to something
      // that changes who can take her, and the screen keeps saying what.
      return AppCard(
        key: const ValueKey<String>('female-only-widened-card'),
        color: AppColors.primarySoft,
        borderColor: AppColors.primary.withValues(alpha: 0.25),
        child: Row(
          children: <Widget>[
            Icon(Icons.lock_open_rounded, size: 18, color: AppColors.primary),
            AppSpacing.w8,
            Expanded(
              child: Text(
                context.l10n.t('femaleOnlyWidenedNote'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ),
          ],
        ),
      );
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

/// The same card, on the screen she lands on.
///
/// The card used to exist only on the tracking screen, so a rider who left it
/// kept a female-only request with nobody able to take it and no way to see that
/// or widen it. This is the home-screen half: same card, same two actions, shown
/// whenever there is a live request of hers still waiting for a captain.
class FemaleOnlyWaitNotice extends ConsumerWidget {
  const FemaleOnlyWaitNotice({super.key});

  static const String noticeKey = 'female-only-wait-notice';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Ride? ride = ref.watch(currentRideProvider).valueOrNull;
    if (ride == null) return const SizedBox.shrink();
    // `confirmed` is the request nobody has accepted yet; every later status
    // already has a captain, so there is nothing to widen.
    if (ride.status != RideStatus.confirmed) return const SizedBox.shrink();
    return Padding(
      key: const ValueKey<String>(noticeKey),
      padding: const EdgeInsets.only(top: AppSpacing.s12),
      child: FemaleOnlyWaitCard(
        rideId: ride.id,
        from: ride.from,
        relaxed: ride.femaleOnlyRelaxed,
      ),
    );
  }
}
