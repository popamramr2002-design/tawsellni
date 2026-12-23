import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import '../../../rider_orders/domain/entities/offer_and_trip.dart';
import '../providers/captain_providers.dart';
import '../../../../core/format/numbers.dart';

/// The window the history is cut to.
enum TripsHistoryWindow { day, week, month }

/// `/captain/trips-history` — finished trips, newest first.
///
/// The chips cut the list by date rather than by service: a `trips` row carries
/// the request and its price, not a `service_type_id`, so a ride/ship/school
/// filter would have to guess from a display name. DEBT-059 tracks adding the
/// column, after which the chips can switch to it.
class CaptainTripsHistoryScreen extends ConsumerStatefulWidget {
  const CaptainTripsHistoryScreen({super.key});

  static const String screenKey = 'captain-trips-history-screen';

  @override
  ConsumerState<CaptainTripsHistoryScreen> createState() => _CaptainTripsHistoryScreenState();
}

class _CaptainTripsHistoryScreenState extends ConsumerState<CaptainTripsHistoryScreen> {
  TripsHistoryWindow _window = TripsHistoryWindow.month;

  /// Yesterday-and-before is dropped by `day`, and so on. Local midnight, like
  /// `CaptainPeriod.from`, so «اليوم» means the calendar day.
  DateTime get _from {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    return switch (_window) {
      TripsHistoryWindow.day => today,
      TripsHistoryWindow.week => today.subtract(const Duration(days: 6)),
      TripsHistoryWindow.month => today.subtract(const Duration(days: 29)),
    };
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'trips_history',
      isCaptain: true,
      title: l10n.t('captain_trips_history_title'),
      screenKey: const ValueKey<String>(CaptainTripsHistoryScreen.screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('captain-history-refresh'),
          tooltip: l10n.t('retry'),
          onPressed: () => ref.invalidate(completedTripsProvider),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: Column(
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s12, AppSpacing.md, 0),
            child: Row(
              children: <Widget>[
                for (final TripsHistoryWindow value in TripsHistoryWindow.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
                    child: ChoiceChip(
                      key: ValueKey<String>('captain-history-filter-${value.name}'),
                      label: Text(_windowLabel(l10n, value)),
                      selected: _window == value,
                      onSelected: (_) => setState(() => _window = value),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ref.watch(completedTripsProvider).when(
                  loading: () => const SkeletonList(itemCount: 3, height: 96),
                  error: (Object error, StackTrace stack) => StateViews.error(
                    error: error,
                    onRetry: () => ref.invalidate(completedTripsProvider),
                  ),
                  data: (List<Trip> all) {
                    final DateTime from = _from;
                    final List<Trip> rows = all
                        .where((Trip t) => !(t.completedAt ?? t.acceptedAt ?? DateTime(1970)).isBefore(from))
                        .toList();
                    if (rows.isEmpty) {
                      return StateViews.empty(
                        title: l10n.t('captain_history_empty'),
                        icon: Icons.receipt_long_outlined,
                      );
                    }
                    return ListView.builder(
                      padding: AppSpacing.page,
                      itemCount: rows.length,
                      itemBuilder: (BuildContext context, int index) =>
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                            child: _tripCard(l10n, rows[index]),
                          ),
                    );
                  },
                ),
          ),
        ],
      ),
    );
  }

  Widget _tripCard(AppLocalizations l10n, Trip trip) {
    final ThemeData theme = Theme.of(context);
    final DateTime at = trip.completedAt ?? trip.acceptedAt ?? DateTime.now();
    return AppCard(
      key: ValueKey<String>('captain-history-trip-${trip.id}'),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  trip.dropAddress ?? trip.pickupAddress ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Text(
                l10n.money(trip.finalPrice),
                style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
              ),
            ],
          ),
          AppSpacing.h4,
          Row(
            children: <Widget>[
              Text(
                '${at.year}/${at.month}/${at.day}',
                style: theme.textTheme.labelSmall,
              ),
              AppSpacing.w8,
              Icon(Icons.star_rounded, size: 13, color: AppColors.warning),
              const SizedBox(width: 2),
              Text(
                (trip.captainRating ?? trip.riderRating ?? 0).toString(),
                style: theme.textTheme.labelSmall,
              ),
              const Spacer(),
              Text(
                '${trip.distanceKm.fmt(1)} km',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _windowLabel(AppLocalizations l10n, TripsHistoryWindow value) => switch (value) {
        TripsHistoryWindow.day => l10n.t('captain_earnings_today'),
        TripsHistoryWindow.week => l10n.t('captain_earnings_week'),
        TripsHistoryWindow.month => l10n.t('captain_earnings_month'),
      };
}
