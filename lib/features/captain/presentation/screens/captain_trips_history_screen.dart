import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/formatters.dart';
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
/// The trips list on its own, with no app bar and no drawer: the captain
/// dashboard renders it inside a tab, and [CaptainTripsHistoryScreen] wraps it
/// for the route. A tab never brings its own scaffold.
/// The route: the same list inside the captain chrome.
class CaptainTripsHistoryScreen extends ConsumerWidget {
  const CaptainTripsHistoryScreen({super.key});

  static const String screenKey = 'captain-trips-history-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'trips_history',
      isCaptain: true,
      title: l10n.t('captain_trips_history_title'),
      screenKey: const ValueKey<String>(screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('captain-history-refresh'),
          tooltip: l10n.t('retry'),
          onPressed: () => ref.invalidate(completedTripsProvider),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: const CaptainTripsHistoryBody(),
    );
  }
}

class CaptainTripsHistoryBody extends ConsumerStatefulWidget {
  const CaptainTripsHistoryBody({super.key});

  @override
  ConsumerState<CaptainTripsHistoryBody> createState() => _CaptainTripsHistoryBodyState();
}

class _CaptainTripsHistoryBodyState extends ConsumerState<CaptainTripsHistoryBody> {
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
    return Column(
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
      );
  }

  Widget _tripCard(AppLocalizations l10n, Trip trip) {
    final ThemeData theme = Theme.of(context);
    final DateTime at = trip.completedAt ?? trip.acceptedAt ?? DateTime.now();
    // The star he was given, not the one he gave: `rider_rating` is the
    // customer's verdict on him, `captain_rating` is his on the customer, and
    // the card used to print whichever existed first.
    final int? received = trip.riderRating;
    final String place = (trip.dropAddress ?? trip.pickupAddress ?? '').trim();
    return AppCard(
      key: ValueKey<String>('captain-history-trip-${trip.id}'),
      padding: const EdgeInsets.all(AppSpacing.md),
      // A card that opens something has to look like one: the chevron is the
      // same mark every other tappable row in the app uses, and the whole card
      // is the target.
      onTap: () => context.push(AppRoutes.captainTripDetails(trip.id)),
      semanticLabel: place.isEmpty
          ? l10n.t('tripDetailsTitle')
          : l10n.t('tripDetailsOpenLabel', <String, Object?>{'place': place}),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  place.isEmpty ? l10n.t('tripDetailsGenericRun') : place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Text(
                l10n.money(trip.finalPrice),
                style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
              ),
              AppSpacing.w4,
              Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.textTertiary),
            ],
          ),
          AppSpacing.h4,
          Row(
            children: <Widget>[
              Text(
                // One date form across the list and the record it opens: the
                // card used to print a bare `2026/12/25` in Latin digits while
                // the record printed «الجمعة 25 ديسمبر».
                Dates.dayShort(at),
                style: theme.textTheme.labelSmall,
              ),
              if (received != null) ...<Widget>[
                AppSpacing.w8,
                Icon(Icons.star_rounded, size: 13, color: AppColors.warning),
                AppSpacing.w4,
                Text(
                  received.fmt(0),
                  style: theme.textTheme.labelSmall,
                ),
              ],
              const Spacer(),
              Text(
                context.l10n.t('unitKm', <String, Object?>{'value': trip.distanceKm.fmt(1)}),
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The three chips name the window, so they carry its length: the keys take
  /// `{n}` and without it they printed «يوم (٠)» — a count of nothing, next to a
  /// chip that already said «اليوم».
  String _windowLabel(AppLocalizations l10n, TripsHistoryWindow value) => switch (value) {
        TripsHistoryWindow.day => l10n.t('captain_earnings_today'),
        TripsHistoryWindow.week =>
          l10n.t('captain_earnings_week', <String, Object?>{'n': '٧'}),
        TripsHistoryWindow.month =>
          l10n.t('captain_earnings_month', <String, Object?>{'n': '٣٠'}),
      };
}
