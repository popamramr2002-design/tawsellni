import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import '../../../rider_orders/domain/entities/offer_and_trip.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../providers/captain_providers.dart';
import '../../../../core/format/numbers.dart';

/// The three states a captain cares about, not the eight the enum has.
enum RideRequestFilter { pending, assigned, inProgress }

extension RideRequestFilterX on RideRequestFilter {
  /// Stable key suffix: `pending`, `assigned`, `in_progress`.
  String get id => switch (this) {
        RideRequestFilter.pending => 'pending',
        RideRequestFilter.assigned => 'assigned',
        RideRequestFilter.inProgress => 'in_progress',
      };

  String label(AppLocalizations l10n) => switch (this) {
        RideRequestFilter.pending => l10n.t('captain_filter_pending'),
        RideRequestFilter.assigned => l10n.t('captain_filter_assigned'),
        RideRequestFilter.inProgress => l10n.t('captain_filter_in_progress'),
      };
}

/// `/captain/ride-requests` — ride requests only. Shipping lives on its own
/// screen and school lines on a third one; Part J removed the mixing.
class CaptainRideRequestsScreen extends ConsumerStatefulWidget {
  const CaptainRideRequestsScreen({super.key});

  static const String screenKey = 'captain-ride-requests-screen';

  @override
  ConsumerState<CaptainRideRequestsScreen> createState() => _CaptainRideRequestsScreenState();
}

class _CaptainRideRequestsScreenState extends ConsumerState<CaptainRideRequestsScreen> {
  RideRequestFilter _filter = RideRequestFilter.pending;

  /// Rejected in this session: nothing is written to the server, so the card
  /// comes back on the next refresh instead of pretending the request is gone
  /// for every captain.
  final Set<String> _dismissed = <String>{};

  void _refresh() {
    ref.invalidate(nearbyRequestsProvider);
    ref.invalidate(scheduledRequestsProvider);
    ref.invalidate(activeTripProvider);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'ride_requests',
      isCaptain: true,
      title: l10n.t('captain_ride_requests_title'),
      screenKey: const ValueKey<String>(CaptainRideRequestsScreen.screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('captain-ride-refresh'),
          tooltip: l10n.t('retry'),
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: Column(
        children: <Widget>[
          _FilterBar(
            filter: _filter,
            onChanged: (RideRequestFilter next) => setState(() => _filter = next),
          ),
          Expanded(child: _body(l10n)),
        ],
      ),
    );
  }

  Widget _body(AppLocalizations l10n) {
    switch (_filter) {
      case RideRequestFilter.pending:
        return ref.watch(nearbyRequestsProvider).when(
              loading: () => const SkeletonList(itemCount: 2, height: 150),
              error: (Object error, StackTrace stack) => StateViews.error(
                error: error,
                onRetry: () => ref.invalidate(nearbyRequestsProvider),
              ),
              data: (List<RideRequest> all) => _list(
                l10n,
                all.where((RideRequest r) => !_dismissed.contains(r.id)).toList(),
              ),
            );
      case RideRequestFilter.assigned:
        return ref.watch(scheduledRequestsProvider).when(
              loading: () => const SkeletonList(itemCount: 2, height: 150),
              error: (Object error, StackTrace stack) => StateViews.error(
                error: error,
                onRetry: () => ref.invalidate(scheduledRequestsProvider),
              ),
              data: (List<RideRequest> all) => _list(
                l10n,
                all.where((RideRequest r) => !_dismissed.contains(r.id)).toList(),
              ),
            );
      case RideRequestFilter.inProgress:
        return ref.watch(activeTripProvider).when(
              loading: () => const SkeletonList(itemCount: 1, height: 150),
              error: (Object error, StackTrace stack) => StateViews.error(
                error: error,
                onRetry: () => ref.invalidate(activeTripProvider),
              ),
              data: (Trip? trip) => trip == null ? _empty(l10n) : _tripCard(l10n, trip),
            );
    }
  }

  Widget _empty(AppLocalizations l10n) => StateViews.empty(
        title: l10n.t('captain_requests_empty'),
        message: l10n.t('captain_requests_empty_hint'),
        icon: Icons.explore_off_rounded,
      );

  Widget _list(AppLocalizations l10n, List<RideRequest> rows) {
    if (rows.isEmpty) return _empty(l10n);
    return ListView.builder(
      padding: AppSpacing.page,
      itemCount: rows.length,
      itemBuilder: (BuildContext context, int index) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: _requestCard(l10n, rows[index]),
      ),
    );
  }

  Widget _requestCard(AppLocalizations l10n, RideRequest request) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: ValueKey<String>('captain-ride-request-${request.id}'),
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: () => context.push(AppRoutes.captainRequest(request.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.trip_origin_rounded, size: 14, color: AppColors.primary),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  request.pickup.address,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 22, top: 2),
            child: Row(
              children: <Widget>[
                Icon(Icons.place_rounded, size: 14, color: AppColors.danger),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    request.dropoff?.address ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Text(
                l10n.money(request.offeredPrice),
                style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
              ),
              AppSpacing.w8,
              Text(l10n.t('unitKm', <String, Object?>{'value': request.distanceKm.fmt(1)}), style: theme.textTheme.labelSmall),
              const Spacer(),
              OutlinedButton(
                key: ValueKey<String>('captain-ride-reject-${request.id}'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => setState(() => _dismissed.add(request.id)),
                child: Text(l10n.t('captain_request_reject')),
              ),
              AppSpacing.w8,
              FilledButton(
                key: ValueKey<String>('captain-ride-accept-${request.id}'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => context.push(AppRoutes.captainRequest(request.id)),
                child: Text(l10n.t('captain_request_accept')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tripCard(AppLocalizations l10n, Trip trip) {
    final ThemeData theme = Theme.of(context);
    return ListView(
      padding: AppSpacing.page,
      children: <Widget>[
        AppCard(
          key: const ValueKey<String>('captain-ride-in-progress'),
          onTap: () => context.push(AppRoutes.captainTrip(trip.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(trip.dropAddress ?? '', style: theme.textTheme.titleSmall),
              AppSpacing.h4,
              Text(
                '${trip.status.label} • ${l10n.t('unitKm', <String, Object?>{'value': trip.distanceKm.fmt(1)})}',
                style: theme.textTheme.labelSmall,
              ),
              AppSpacing.h8,
              Text(
                l10n.money(trip.finalPrice),
                style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.filter, required this.onChanged});

  final RideRequestFilter filter;
  final ValueChanged<RideRequestFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s12, AppSpacing.md, 0),
      child: Row(
        children: <Widget>[
          for (final RideRequestFilter value in RideRequestFilter.values)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
              child: ChoiceChip(
                key: ValueKey<String>('captain-ride-filter-${value.id}'),
                label: Text(value.label(l10n)),
                selected: filter == value,
                onSelected: (_) => onChanged(value),
              ),
            ),
        ],
      ),
    );
  }
}
