import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
import 'package:tawsellni/features/captain/domain/entities/pin_verification.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';

import 'support/captain_harness.dart';

/// The start action, not the screen.
///
/// `advance_trip('started')` reads `requests.ride_pin_verified_at` and refuses
/// to move the trip without a fresh one. On 25 December a live ride went to
/// `in_progress` on a tap while the «رمز الرحلة» sheet was open, so the tests
/// below enter through the action — the same door a deep link, a retry or a
/// second screen would use — and never through the input widget.
void main() {
  setUp(() {
    CaptainRepository.resetDemoPinState();
    seedDemoTrip();
  });

  tearDown(CaptainRepository.resetDemoPinState);

  test('a start with no verification does not move the trip, and is counted',
      () async {
    final CaptainRepository repository = demoCaptainRepository();
    expect(CaptainRepository.demoPinAttempts(pinnedTripId), 0);

    await expectLater(
      repository.advanceTrip(pinnedTripId, TripStatus.started),
      throwsA(
        isA<AppException>()
            .having((AppException error) => error.code, 'code', 'PIN_NOT_VERIFIED'),
      ),
    );

    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);
    // The attempt reached the gate, so it is counted: the same counter the
    // database keeps in `requests.ride_pin_attempts`.
    expect(CaptainRepository.demoPinAttempts(pinnedTripId), 1);
  });

  test('three refused starts lock the gate, exactly like three wrong codes',
      () async {
    final CaptainRepository repository = demoCaptainRepository();

    for (int attempt = 0; attempt < 3; attempt++) {
      await expectLater(
        repository.advanceTrip(pinnedTripId, TripStatus.started),
        throwsA(isA<AppException>()),
      );
    }

    expect(CaptainRepository.demoPinAttempts(pinnedTripId), 3);
    final PinVerification after =
        await repository.verifyRidePin(tripId: pinnedTripId, pin: CaptainRepository.demoPin);
    expect(after.ok, isFalse);
    expect(after.isLocked, isTrue);
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);
  });

  test('the verification the input wrote is what the start spends', () async {
    final CaptainRepository repository = demoCaptainRepository();
    final PinVerification checked = await repository.verifyRidePin(
      tripId: pinnedTripId,
      pin: CaptainRepository.demoPin,
    );
    expect(checked.ok, isTrue);
    expect(CaptainRepository.demoPinVerified(pinnedTripId), isTrue);

    await repository.advanceTrip(pinnedTripId, TripStatus.started);

    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);
    // Single use, like `ride_pin_verified_at = null` in `advance_trip`.
    expect(CaptainRepository.demoPinVerified(pinnedTripId), isFalse);
  });

  test('a wrong code leaves nothing for the start to spend', () async {
    final CaptainRepository repository = demoCaptainRepository();
    final PinVerification wrong =
        await repository.verifyRidePin(tripId: pinnedTripId, pin: '9999');
    expect(wrong.ok, isFalse);

    await expectLater(
      repository.advanceTrip(pinnedTripId, TripStatus.started),
      throwsA(isA<AppException>()),
    );
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);
    expect(CaptainRepository.demoPinAttempts(pinnedTripId), 2);
  });

  test('the gate only guards the start: arrived still moves without a code',
      () async {
    final CaptainRepository repository = demoCaptainRepository();
    seedDemoTrip(status: TripStatus.accepted);

    await repository.advanceTrip(pinnedTripId, TripStatus.arrived);

    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);
    expect(CaptainRepository.demoPinAttempts(pinnedTripId), 0);
  });

  test('a ride the row says needs no code still passes the gate', () async {
    // The rider's own `require_ride_pin` switch is the only thing that turns
    // the gate off, and it is read from the row, not chosen here. The demo row
    // has no snapshot, which counts as "required" exactly like the SQL
    // `coalesce((snapshot->>'require_ride_pin')::boolean, true)`.
    final CaptainRepository repository = demoCaptainRepository();
    expect((await repository.ridePinGate(pinnedTripId))!.required, isTrue);
  });
}
