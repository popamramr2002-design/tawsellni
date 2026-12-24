import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
import 'package:tawsellni/features/captain/domain/entities/pin_verification.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';

import 'support/captain_harness.dart';

/// The two gates `advance_trip('delivered')` enforces in production, checked
/// against the demo build that mirrors them: no photo means no delivery
/// (PROOF_REQUIRED, 0073), and no verified code means no delivery either
/// (DELIVERY_CODE_NOT_VERIFIED, 0075).
void main() {
  setUp(() {
    CaptainRepository.resetDemoPinState();
    seedDemoTrip(status: TripStatus.started);
  });

  tearDown(CaptainRepository.resetDemoPinState);

  test('a completion with no photo is refused, and the trip stays open', () async {
    final CaptainRepository repository = demoCaptainRepository();

    await expectLater(
      repository.completeTrip(pinnedTripId),
      throwsA(isA<AppException>().having((AppException e) => e.code, 'code', 'PROOF_REQUIRED')),
    );
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);
  });

  test('the missing photo is said in its own words, not the generic failure', () async {
    final CaptainRepository repository = demoCaptainRepository();

    try {
      await repository.completeTrip(pinnedTripId);
      fail('a completion without a photo must not succeed');
    } on AppException catch (error) {
      expect(AppErrors.message(error), contains('صورة التسليم'));
      expect(AppErrors.message(error), isNot(contains('غير متوقع')));
    }
  });

  test('an empty path is refused before anything is sent', () async {
    final CaptainRepository repository = demoCaptainRepository();

    await expectLater(
      repository.attachTripProof(pinnedTripId, '   '),
      throwsA(isA<AppException>().having((AppException e) => e.code, 'code', 'proof_required')),
    );
  });

  test('a wrong code is refused with its own message and does not close the trip', () async {
    final CaptainRepository repository = demoCaptainRepository();
    await repository.attachTripProof(pinnedTripId, 'demo://proof/trip.jpg');

    final PinVerification answer =
        await repository.verifyDeliveryCode(tripId: pinnedTripId, code: '9999');

    expect(answer.ok, isFalse);
    expect(answer.code, PinCode.wrong);
    // The sentence names the failure and counts the tries left, which is the
    // difference between "you typed it wrong" and "the ride cannot close".
    expect(answer.message, contains('رمز غير صحيح'));
    expect(answer.message, contains('باقي 2 محاولة'));
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);
  });

  test('a wrong code leaves the completion refused as unverified', () async {
    final CaptainRepository repository = demoCaptainRepository();
    await repository.attachTripProof(pinnedTripId, 'demo://proof/trip.jpg');
    await repository.verifyDeliveryCode(tripId: pinnedTripId, code: '9999');

    await expectLater(
      repository.completeTrip(pinnedTripId),
      throwsA(
        isA<AppException>()
            .having((AppException e) => e.code, 'code', 'DELIVERY_CODE_NOT_VERIFIED'),
      ),
    );
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);
  });

  test('three wrong codes lock the entry instead of closing the trip', () async {
    final CaptainRepository repository = demoCaptainRepository();
    await repository.attachTripProof(pinnedTripId, 'demo://proof/trip.jpg');

    for (int attempt = 0; attempt < PinVerification.maxAttempts; attempt++) {
      await repository.verifyDeliveryCode(tripId: pinnedTripId, code: '0000');
    }
    final PinVerification locked =
        await repository.verifyDeliveryCode(tripId: pinnedTripId, code: '0000');

    expect(locked.code, PinCode.locked);
    expect(locked.retryAfter, greaterThan(0));
    expect(locked.message, contains('انتظر'));
  });

  test('the photo and the rider code together close the trip', () async {
    final CaptainRepository repository = demoCaptainRepository();
    await repository.attachTripProof(pinnedTripId, 'demo://proof/trip.jpg');

    final PinVerification answer = await repository.verifyDeliveryCode(
      tripId: pinnedTripId,
      code: CaptainRepository.demoDeliveryCode,
    );
    expect(answer.ok, isTrue);

    final Trip trip = await repository.completeTrip(pinnedTripId);
    expect(trip.status, TripStatus.completed);
    expect(demoStoreTrip(pinnedTripId)!.completedAt, isNotNull);
  });

  test('the code is single use: a second completion needs a fresh one', () async {
    final CaptainRepository repository = demoCaptainRepository();
    await repository.attachTripProof(pinnedTripId, 'demo://proof/trip.jpg');
    await repository.verifyDeliveryCode(
      tripId: pinnedTripId,
      code: CaptainRepository.demoDeliveryCode,
    );
    await repository.completeTrip(pinnedTripId);

    await expectLater(
      repository.completeTrip(pinnedTripId),
      throwsA(
        isA<AppException>()
            .having((AppException e) => e.code, 'code', 'DELIVERY_CODE_NOT_VERIFIED'),
      ),
    );
  });
}
