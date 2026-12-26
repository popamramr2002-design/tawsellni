import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_trips_history_screen.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

Trip finishedTrip(String id, {required DateTime completedAt}) => Trip(
      id: id,
      requestId: 'req-$id',
      captainId: 'c-1',
      status: TripStatus.delivered,
      finalPrice: 140,
      distanceKm: 9.2,
      dropAddress: 'مدينة نصر',
      acceptedAt: completedAt.subtract(const Duration(minutes: 30)),
      completedAt: completedAt,
      captainRated: true,
    );

/// Part J (J2.3) — finished trips, cut to a date window.
void main() {
  // The card's date goes through `Dates`, which reads intl's locale data. The
  // app initializes it during boot (`main.dart`), so a test that renders a card
  // has to do the same.
  setUpAll(() => initializeDateFormatting('ar', null));

  Future<void> pump(WidgetTester tester, ProviderContainer container) async {
    useTallCaptainScreen(tester, height: 2000);
    await tester.pumpWidget(captainDrawerApp(const CaptainTripsHistoryScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('lists a finished trip with its price and rating',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      completed: <Trip>[finishedTrip('t-1', completedAt: DateTime.now())],
    );
    await pump(tester, container);

    expect(find.byKey(const ValueKey<String>('captain-history-trip-t-1')), findsOneWidget);
    expect(find.text('مدينة نصر'), findsOneWidget);
    expect(find.text(testL10n.money(140)), findsOneWidget);
  });

  testWidgets('an old trip falls outside the day window', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      completed: <Trip>[
        finishedTrip('t-old', completedAt: DateTime.now().subtract(const Duration(days: 40))),
      ],
    );
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('captain-history-filter-day')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('captain-history-trip-t-old')), findsNothing);
    expect(find.text(testL10n.t('captain_history_empty')), findsOneWidget);
  });
}
