import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
import 'package:tawsellni/features/captain/presentation/active_trip_screen.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';

import 'support/captain_harness.dart';

/// Ride lifecycle — the bug reported after acceptance:
/// «بعد قبول الكابتن للرحلة، ثم الضغط على 'تم الوصول'، لا يحدث شيء».
///
/// Two layers are covered here:
///   * the model, which is where the stage was being lost
///     (`trips` had no `status` column, so every trip read back `accepted`);
///   * the screen, which must move accepted → arrived → started → completed;
///   * `0057_trip_lifecycle.sql`, whose text is asserted so a later edit cannot
///     quietly drop the stage write or one of the anti-fraud gates.
void main() {
  // ── 1. the model ─────────────────────────────────────────────────────────
  group('Trip.fromMap · the ride stage', () {
    Map<String, dynamic> row({
      Object? status,
      String? arrivedAt,
      String? startedAt,
      String? completedAt,
      String? cancelReason,
    }) =>
        <String, dynamic>{
          'id': 't1',
          'request_id': 'r1',
          'captain_id': 'c1',
          if (status != null) 'status': status,
          if (arrivedAt != null) 'arrived_at': arrivedAt,
          if (startedAt != null) 'started_at': startedAt,
          if (completedAt != null) 'completed_at': completedAt,
          if (cancelReason != null) 'cancel_reason': cancelReason,
        };

    test('reads the persisted stage when the column is present', () {
      expect(Trip.fromMap(row(status: 'arrived')).status, TripStatus.arrived);
      expect(Trip.fromMap(row(status: 'started')).status, TripStatus.started);
      expect(Trip.fromMap(row(status: 'delivered')).status, TripStatus.delivered);
      expect(Trip.fromMap(row(status: 'completed')).status, TripStatus.completed);
      expect(Trip.fromMap(row(status: 'cancelled')).status, TripStatus.cancelled);
    });

    // The regression: before 0057 there was no `status` at all, so the stage has
    // to be recoverable from the timestamps each transition wrote.
    test('derives arrived from arrived_at when there is no status', () {
      expect(
        Trip.fromMap(row(arrivedAt: '2026-12-01T10:00:00Z')).status,
        TripStatus.arrived,
      );
    });

    test('derives started from started_at', () {
      expect(
        Trip.fromMap(row(arrivedAt: '2026-12-01T10:00:00Z', startedAt: '2026-12-01T10:05:00Z'))
            .status,
        TripStatus.started,
      );
    });

    test('derives completed from completed_at', () {
      expect(
        Trip.fromMap(row(
          arrivedAt: '2026-12-01T10:00:00Z',
          startedAt: '2026-12-01T10:05:00Z',
          completedAt: '2026-12-01T10:30:00Z',
        )).status,
        TripStatus.completed,
      );
    });

    test('derives cancelled from cancel_reason', () {
      expect(
        Trip.fromMap(row(cancelReason: 'الراكب غير متعاون')).status,
        TripStatus.cancelled,
      );
    });

    test('a fresh trip is accepted', () {
      expect(Trip.fromMap(row()).status, TripStatus.accepted);
    });

    test('an unknown stage falls back to the timestamps, not to accepted', () {
      expect(
        Trip.fromMap(row(status: 'teleported', arrivedAt: '2026-12-01T10:00:00Z')).status,
        TripStatus.arrived,
      );
    });

    test('the stage decides whether the trip is finished', () {
      expect(Trip.fromMap(row(status: 'started')).isFinished, isFalse);
      expect(Trip.fromMap(row(status: 'arrived')).isFinished, isFalse);
      expect(Trip.fromMap(row(status: 'completed')).isFinished, isTrue);
      expect(Trip.fromMap(row(status: 'cancelled')).isFinished, isTrue);
    });

    test('arriving is not confused with arrived', () {
      expect(Trip.fromMap(row(status: 'arriving')).status, TripStatus.arriving);
    });
  });

  // ── 2. the migration ─────────────────────────────────────────────────────
  group('0057_trip_lifecycle.sql', () {
    final String sql =
        File('supabase/migrations/0057_trip_lifecycle.sql').readAsStringSync();

    test('adds the missing trips.status column as trip_status', () {
      expect(
        sql,
        contains('alter table public.trips add column if not exists status public.trip_status;'),
      );
    });

    test('backfills the stage from the timestamps before going NOT NULL', () {
      expect(sql, contains('where status is null'));
      expect(sql, contains("when arrived_at is not null then 'arrived'"));
      expect(sql, contains('alter column status set not null'));
    });

    test('advance_trip stores each stage instead of only a timestamp', () {
      for (final String stage in <String>['arriving', 'arrived', 'started', 'delivered']) {
        expect(
          sql.contains("set status = '$stage'"),
          isTrue,
          reason: 'advance_trip never persists $stage',
        );
      }
    });

    test('refuses started without a fresh PIN verification', () {
      expect(sql, contains('ride_pin_verified_at'));
      expect(sql, contains('PIN_NOT_VERIFIED'));
      expect(sql, contains("interval '10 minutes'"));
      expect(sql, contains('ride_pin_verified_at = null')); // single use
    });

    test('verify_ride_pin records a successful check', () {
      expect(sql, contains('ride_pin_verified_at = now()'));
    });

    test('refuses delivered before two minutes of riding', () {
      expect(sql, contains("v_min_ride interval := interval '2 minutes'"));
      expect(sql, contains('TOO_EARLY_TO_COMPLETE'));
    });

    test('complete_trip is idempotent so a retry never double-charges', () {
      expect(sql, contains('where trip_id = p_trip_id and type = \'commission\''));
      expect(sql, contains('return v_trip;'));
    });

    test('complete_trip refuses a ride that never started', () {
      expect(sql, contains('TRIP_NOT_STARTED'));
    });

    test('a dead trip cannot move again', () {
      expect(sql, contains('TRIP_CANCELLED'));
      expect(sql, contains('TRIP_ALREADY_FINISHED'));
    });

    test('one captain cannot hold two live rides', () {
      expect(sql, contains('create unique index trips_one_active_per_captain'));
      expect(sql, contains("where status in ('accepted', 'arriving', 'arrived', 'started')"));
    });

    test('cancel_request and rider_confirm_delivery keep the stage truthful', () {
      expect(sql, contains('create or replace function public.cancel_request'));
      expect(sql, contains('create or replace function public.rider_confirm_delivery'));
      expect(sql, contains("status = 'cancelled'"));
    });

    test('is reachable by authenticated only, never by anonymous', () {
      expect(sql, contains('revoke all on function public.advance_trip'));
      expect(
        sql,
        contains('grant execute on function public.advance_trip'),
        reason: 'advance_trip must be granted explicitly',
      );
      expect(sql, contains('to authenticated'));
    });

    test('never drops or truncates anything', () {
      for (final String forbidden in <String>['drop table', 'truncate', 'drop column']) {
        expect(sql.contains(forbidden), isFalse, reason: '0057 must not contain $forbidden');
      }
    });
  });

  // ── 3. the screen ────────────────────────────────────────────────────────
  group('active trip screen · the lifecycle the captain actually taps', () {
    setUp(() {
      CaptainRepository.resetDemoPinState();
      FeatureFlags.setCaptainTripEnabled(false);
      FeatureFlags.setCaptainPinEnabled(false);
    });

    tearDown(() {
      CaptainRepository.resetDemoPinState();
      FeatureFlags.setCaptainTripEnabled(false);
      FeatureFlags.setCaptainPinEnabled(false);
    });

    Future<void> pumpTrip(WidgetTester tester, ProviderContainer container) async {
      useTallCaptainScreen(tester, height: 2400);
      await tester.pumpWidget(captainRouterApp(const ActiveTripScreen(tripId: pinnedTripId), container));
      await tester.pump();
      await tester.pump();
    }

    Future<void> disposeTrip(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }

    testWidgets('accepted shows «لقد وصلت»', (WidgetTester tester) async {
      seedDemoTrip(status: TripStatus.accepted);
      await pumpTrip(tester, captainContainer());

      expect(find.text('لقد وصلت'), findsOneWidget);
      await disposeTrip(tester);
    });

    testWidgets('«لقد وصلت» moves the trip to arrived', (WidgetTester tester) async {
      seedDemoTrip(status: TripStatus.accepted);
      await pumpTrip(tester, captainContainer());

      await tester.tap(find.text('لقد وصلت'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);
      await disposeTrip(tester);
    });

    testWidgets('the main action also advances to arrived', (WidgetTester tester) async {
      seedDemoTrip(status: TripStatus.accepted);
      await pumpTrip(tester, captainContainer());

      await tester.tap(find.text('لقد وصلت لنقطة الالتقاء'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);
      await disposeTrip(tester);
    });

    testWidgets('an arrived trip offers «ابدأ التوصيلة» and hides «لقد وصلت»',
        (WidgetTester tester) async {
      seedDemoTrip(status: TripStatus.arrived);
      await pumpTrip(tester, captainContainer());

      expect(find.text('ابدأ التوصيلة'), findsOneWidget);
      expect(find.text('لقد وصلت'), findsNothing);
      await disposeTrip(tester);
    });

    testWidgets('«انتهاء الرحله» asks first and can be cancelled', (WidgetTester tester) async {
      seedDemoTrip(status: TripStatus.started);
      await pumpTrip(tester, captainContainer());

      await tester.tap(find.text('انتهاء الرحله'));
      await tester.pumpAndSettle();
      expect(find.text('هل تأكدت من وصول الراكب؟'), findsOneWidget);

      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);
      await disposeTrip(tester);
    });

    testWidgets('confirming «انتهاء الرحله» completes the ride', (WidgetTester tester) async {
      CaptainRepository.resetDemoPinState();
      seedDemoTrip(status: TripStatus.started);
      await pumpTrip(tester, captainContainer());

      await tester.tap(find.text('انتهاء الرحله'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نعم'));
      await tester.pumpAndSettle();

      // Closing a ride is not one tap. Production refuses `advance_trip`
      // without a delivery photo (PROOF_REQUIRED, 0073) and then without a
      // rider code verified in the last ten minutes
      // (DELIVERY_CODE_NOT_VERIFIED, 0075), so the captain walks photo →
      // code → close. The photo is the demo path here; the code is the gate
      // this test is about, and the ride must still end up `completed`.
      for (int i = 0; i < 4; i++) {
        await tester.enterText(
          find.byKey(ValueKey<String>('pin-digit-$i')),
          CaptainRepository.demoDeliveryCode[i],
        );
      }
      await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.completed);
      await disposeTrip(tester);
    });

    testWidgets('a completed trip offers no further action', (WidgetTester tester) async {
      seedDemoTrip(status: TripStatus.completed);
      await pumpTrip(tester, captainContainer());

      expect(find.text('انتهاء الرحله'), findsNothing);
      expect(find.text('لقد وصلت'), findsNothing);
      await disposeTrip(tester);
    });
  });
}
