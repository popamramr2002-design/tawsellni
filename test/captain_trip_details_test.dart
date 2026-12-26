import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/format/numbers.dart';
import 'package:tawsellni/core/widgets/map_canvas.dart';
import 'package:tawsellni/core/utils/formatters.dart';
import 'package:tawsellni/features/captain/domain/trip_ledger.dart';
import 'package:tawsellni/features/captain/presentation/providers/captain_providers.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_trip_details_screen.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_trips_history_screen.dart';
import 'package:tawsellni/features/order_chat/domain/order_chat_models.dart';
import 'package:tawsellni/features/order_chat/providers/order_chat_providers.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

/// A finished trip with every column the details screen reads.
Trip recordedTrip({
  String id = 't-1',
  bool riderRated = true,
  /// His own star, which the record reads from his own `ratings` row.
  int? myRatingStars = 5,
  double finalPrice = 120,
  double commissionAmount = 12,
  String? paymentMethod = 'cash',
  DateTime? startedAt,
  double? pickupLat = 30.0459,
  double? pickupLng = 31.2243,
  double? dropLat = 30.0626,
  double? dropLng = 31.2497,
}) {
  final DateTime end = DateTime(2026, 12, 25, 19, 12);
  return Trip(
    id: id,
    requestId: 'req-$id',
    captainId: 'c-1',
    status: TripStatus.completed,
    finalPrice: finalPrice,
    commissionRate: 10,
    commissionAmount: commissionAmount,
    distanceKm: 8.4,
    durationMin: 22,
    acceptedAt: end.subtract(const Duration(minutes: 31)),
    startedAt: startedAt ?? end.subtract(const Duration(minutes: 22)),
    completedAt: end,
    riderRated: riderRated,
    captainRated: myRatingStars != null,
    myRatingStars: myRatingStars,
    pickupAddress: 'شارع الجيش، العتبة',
    dropAddress: 'مدينة نصر',
    pickupLat: pickupLat,
    pickupLng: pickupLng,
    dropLat: dropLat,
    dropLng: dropLng,
    serviceName: 'داخل المدينة',
    riderName: 'سلمى',
    riderPhone: '201000000002',
    paymentMethod: paymentMethod,
  );
}

/// The details screen, with the two reads it makes answered by the test.
Future<void> pumpDetails(
  WidgetTester tester, {
  required Trip trip,
  TripLedger ledger = const TripLedger(commission: 12, net: 108),
  List<OrderChatParty> parties = const <OrderChatParty>[],
}) async {
  useTallCaptainScreen(tester, height: 2400);
  final ProviderContainer container = captainDrawerContainer(
    extraOverrides: <Override>[
      captainTripProvider(trip.id).overrideWith((Ref ref) async => trip),
      tripLedgerProvider(trip.id).overrideWith((Ref ref) async => ledger),
      // The call button asks who the two parties are. Answered here so the test
      // never reaches a repository, and so the unknown case is exercised.
      orderChatPartiesProvider.overrideWith(
        (Ref ref, OrderChatOrder order) async => parties,
      ),
    ],
  );
  await tester.pumpWidget(
    captainDrawerApp(CaptainTripDetailsScreen(tripId: trip.id), container),
  );
  await tester.pump();
  await tester.pumpAndSettle();
}

/// The text of one keyed row, so an assertion names the line it is about.
///
/// The key sits on an [InfoRow] for most lines and on a bare [Text] for the
/// note, so the keyed widget itself is read first and its descendants after.
String textOf(WidgetTester tester, String key) {
  final Finder row = find.byKey(ValueKey<String>(key));
  expect(row, findsOneWidget);
  final Widget self = tester.widget(row);
  if (self is Text) return self.data ?? '';
  return tester
      .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
      .map((Text t) => t.data ?? '')
      .join(' ');
}

void main() {
  // The record prints real dates («الجمعة 25 ديسمبر، 7:12 م»), and `Dates` goes
  // through intl, which needs its locale data in a test binding.
  setUpAll(() => initializeDateFormatting('ar', null));

  testWidgets('the record carries both addresses, the times and the money split',
      (WidgetTester tester) async {
    final Trip trip = recordedTrip();
    await pumpDetails(tester, trip: trip);

    // Route, in words — never a coordinate.
    expect(find.text('شارع الجيش، العتبة'), findsOneWidget);
    expect(find.text('مدينة نصر'), findsOneWidget);

    // Times and the duration the two timestamps give.
    expect(textOf(tester, 'trip-details-duration'), contains(Dates.eta(22)));

    // The split, each number from its own column.
    expect(textOf(tester, 'trip-details-fare'), contains(Money.format(120)));
    expect(textOf(tester, 'trip-details-commission'), contains(Money.format(12)));
    expect(textOf(tester, 'trip-details-net'), contains(Money.format(108)));
    expect(textOf(tester, 'trip-details-payment'), contains('نقدًا'));
  });

  testWidgets('the map pins the two ends, and the words under it are the addresses',
      (WidgetTester tester) async {
    await pumpDetails(tester, trip: recordedTrip());

    final Finder map = find.byKey(const ValueKey<String>('trip-details-map'));
    expect(map, findsOneWidget);
    final MapCanvas canvas = tester.widget<MapCanvas>(map);
    // The pins are the coordinates the customer picked, in the order the trip
    // ran: the request's pickup, then its destination.
    expect(canvas.pickup?.lat, 30.0459);
    expect(canvas.pickup?.lng, 31.2243);
    expect(canvas.dropoff?.lat, 30.0626);
    expect(canvas.dropoff?.lng, 31.2497);
    // The map does not replace the words: both addresses are still spelled out.
    expect(find.text('شارع الجيش، العتبة'), findsOneWidget);
    expect(find.text('مدينة نصر'), findsOneWidget);
  });

  testWidgets('a request that never got a pin shows the addresses and says so',
      (WidgetTester tester) async {
    await pumpDetails(
      tester,
      trip: recordedTrip(pickupLat: null, pickupLng: null, dropLat: null, dropLng: null),
    );

    expect(find.byKey(const ValueKey<String>('trip-details-map')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('trip-details-map-missing')),
      findsOneWidget,
    );
    expect(find.text('شارع الجيش، العتبة'), findsOneWidget);
    expect(find.text('مدينة نصر'), findsOneWidget);
  });

  test('a zero pair is not a pin', () {
    final Trip trip = Trip.fromMap(<String, dynamic>{
      'id': 't-9',
      'request_id': 'req-9',
      'captain_id': 'c-1',
      'request': <String, dynamic>{
        'pickup_address': 'الهرم',
        'drop_address': 'فيصل',
        'pickup_lat': 0,
        'pickup_lng': 0,
        'drop_lat': 29.9876,
        'drop_lng': 31.2012,
      },
    });
    expect(trip.hasPickupPoint, isFalse);
    expect(trip.hasDropPoint, isTrue);
    expect(trip.dropLat, 29.9876);
  });

  testWidgets('the record shows the rating he wrote and never the one about him',
      (WidgetTester tester) async {
    await pumpDetails(tester, trip: recordedTrip(myRatingStars: 3));

    // His own half stays: a man may read what he wrote.
    final String given = textOf(tester, 'trip-details-rating-given');
    expect(given, contains('تقييمك للعميل'));
    expect(given, contains('3 من ${Numbers.number(5)}'));

    // The customer's verdict on him is not on this screen at all — the row is
    // gone, and the line under it says where approved ratings do appear.
    expect(find.byKey(const ValueKey<String>('trip-details-rating-received')), findsNothing);
    expect(find.textContaining('تقييم العميل لك'), findsNothing);
    expect(textOf(tester, 'trip-details-ratings-blind'), contains('مش بيظهر هنا'));
  });

  testWidgets('a trip he has not rated says so instead of showing zero stars',
      (WidgetTester tester) async {
    await pumpDetails(tester, trip: recordedTrip(myRatingStars: null));

    expect(textOf(tester, 'trip-details-rating-given'), contains('انت لسه ما قيّمتوش'));
    // The customer did rate him; that number is still not here.
    expect(find.textContaining('تقييم العميل لك'), findsNothing);
  });

  testWidgets('a trip with no ledger row admits the earning is unrecorded',
      (WidgetTester tester) async {
    await pumpDetails(
      tester,
      trip: recordedTrip(commissionAmount: 0),
      ledger: TripLedger.none,
    );

    // The fare is still the trip's own column.
    expect(textOf(tester, 'trip-details-fare'), contains(Money.format(120)));
    // The earning is not invented as "the whole fare reached you".
    expect(textOf(tester, 'trip-details-net'), contains('مش مسجّل'));
    expect(textOf(tester, 'trip-details-money-note'),
        contains('مفيش حركة فلوس مسجّلة'));
  });

  testWidgets('a missing start time leaves the duration unrecorded',
      (WidgetTester tester) async {
    final Trip trip = recordedTrip();
    await pumpDetails(
      tester,
      trip: Trip(
        id: trip.id,
        requestId: trip.requestId,
        captainId: trip.captainId,
        status: trip.status,
        finalPrice: trip.finalPrice,
        commissionAmount: trip.commissionAmount,
        completedAt: trip.completedAt,
        acceptedAt: trip.acceptedAt,
      ),
    );

    expect(textOf(tester, 'trip-details-duration'), contains('مش مسجّلة'));
  });

  testWidgets('the customer block never prints the number',
      (WidgetTester tester) async {
    await pumpDetails(tester, trip: recordedTrip());

    // `recordedTrip` carries a phone; the record must not show it, because the
    // call hides both numbers and this is the one screen a captain keeps.
    expect(find.textContaining('0100 000 0002'), findsNothing);
    // With no parties on the order there is no call either — and no number
    // standing in for it.
    expect(find.byKey(const ValueKey<String>('trip-details-call')), findsNothing);
  });

  testWidgets('a resolved customer offers the call instead of the number',
      (WidgetTester tester) async {
    await pumpDetails(
      tester,
      trip: recordedTrip(),
      parties: const <OrderChatParty>[
        OrderChatParty(userId: 'u-rider', role: OrderChatRole.customer, name: 'سلمى'),
        OrderChatParty(userId: 'u-captain', role: OrderChatRole.courier, name: 'كريم'),
      ],
    );

    expect(find.byKey(const ValueKey<String>('trip-details-call')), findsOneWidget);
    expect(find.textContaining('0100 000 0002'), findsNothing);
  });

  testWidgets('a finished trip card opens the record', (WidgetTester tester) async {
    useTallCaptainScreen(tester, height: 2000);
    final ProviderContainer container = captainDrawerContainer(
      completed: <Trip>[recordedTrip()],
    );
    await tester.pumpWidget(
      captainDrawerApp(const CaptainTripsHistoryScreen(), container),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('captain-history-trip-t-1')));
    await tester.pumpAndSettle();

    expect(find.text('marker-trip-record-t-1'), findsOneWidget);
  });

  testWidgets('the history card carries no star — a rating is blind',
      (WidgetTester tester) async {
    useTallCaptainScreen(tester, height: 2000);
    final ProviderContainer container = captainDrawerContainer(
      completed: <Trip>[recordedTrip(myRatingStars: 5)],
    );
    await tester.pumpWidget(
      captainDrawerApp(const CaptainTripsHistoryScreen(), container),
    );
    await tester.pumpAndSettle();

    // The card used to print the customer's star for him. Both numbers are off
    // it now: his own verdict belongs to the customer, not to this list.
    final Finder card = find.byKey(const ValueKey<String>('captain-history-trip-t-1'));
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.byIcon(Icons.star_rounded)), findsNothing);
    expect(find.descendant(of: card, matching: find.text('3')), findsNothing);
    expect(find.descendant(of: card, matching: find.text('5')), findsNothing);
  });
}
