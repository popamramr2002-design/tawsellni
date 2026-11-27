import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/school/domain/entities/school_models.dart';

void main() {
  final DemoStore store = DemoStore.instance;

  group('school pricing', () {
    test('a round trip and a private car cost more than a one-way van', () {
      final SchoolQuote vanOneWay = SchoolPricing.quote(
        distanceKm: 8,
        vehicle: SchoolVehicle.van,
        daysPerWeek: 5,
        roundTrip: false,
      );
      final SchoolQuote vanRound = SchoolPricing.quote(
        distanceKm: 8,
        vehicle: SchoolVehicle.van,
        daysPerWeek: 5,
        roundTrip: true,
      );
      final SchoolQuote sedanRound = SchoolPricing.quote(
        distanceKm: 8,
        vehicle: SchoolVehicle.sedan,
        daysPerWeek: 5,
        roundTrip: true,
      );
      expect(vanRound.perDay, greaterThan(vanOneWay.perDay));
      expect(sedanRound.perDay, greaterThan(vanRound.perDay));
      expect(vanRound.monthly, greaterThan(vanOneWay.monthly));
    });

    test('the extra kilometres beyond five are charged', () {
      final SchoolQuote near = SchoolPricing.quote(
        distanceKm: 4,
        vehicle: SchoolVehicle.van,
        daysPerWeek: 6,
        roundTrip: false,
      );
      final SchoolQuote far = SchoolPricing.quote(
        distanceKm: 12,
        vehicle: SchoolVehicle.van,
        daysPerWeek: 6,
        roundTrip: false,
      );
      expect(near.perDay, SchoolPricing.dailyBase);
      expect(far.perDay, greaterThan(near.perDay));
    });

    test('the monthly minimum applies to short one-way lines', () {
      final SchoolQuote quote = SchoolPricing.quote(
        distanceKm: 3,
        vehicle: SchoolVehicle.van,
        daysPerWeek: 1,
        roundTrip: false,
      );
      expect(quote.minimumApplied, isTrue);
      expect(quote.monthly, SchoolPricing.minMonthly);
    });

    test('the sibling discount is 10% of the monthly price', () {
      final SchoolQuote quote = SchoolPricing.quote(
        distanceKm: 9,
        vehicle: SchoolVehicle.van,
        daysPerWeek: 6,
        roundTrip: true,
      );
      expect(quote.siblingMonthly, closeTo(quote.monthly * 0.9, 0.01));
    });
  });

  group('school schedule', () {
    test('rejects an empty week', () {
      expect(
        SchoolPricing.validateSchedule(
          days: const <int>[],
          morningTime: '06:45',
          returnTime: '14:30',
          roundTrip: true,
        ),
        contains('يومًا'),
      );
    });

    test('rejects a return time before the morning trip', () {
      expect(
        SchoolPricing.validateSchedule(
          days: schoolWeekdays,
          morningTime: '06:45',
          returnTime: '07:00',
          roundTrip: true,
        ),
        isNotNull,
      );
      expect(
        SchoolPricing.validateSchedule(
          days: schoolWeekdays,
          morningTime: '06:45',
          returnTime: '14:30',
          roundTrip: true,
        ),
        isNull,
      );
    });

    test('a one-way seat needs no return time', () {
      expect(
        SchoolPricing.validateSchedule(
          days: const <int>[6, 7, 1],
          morningTime: '07:00',
          roundTrip: false,
        ),
        isNull,
      );
    });
  });

  group('school seats', () {
    test('seeded schools are served and the landmark distance is positive', () {
      expect(store.schools, isNotEmpty);
      final School school = store.schools.first;
      final double km = schoolDistanceKm(
        fromLat: 30.0120,
        fromLng: 31.2450,
        toLat: school.lat,
        toLng: school.lng,
      );
      expect(km, greaterThan(0));
      expect(km, lessThan(60));
    });

    test('a new seat starts pending, a captain claims it and it becomes active', () {
      final DateTime now = DateTime.now();
      final SchoolSubscription draft = SchoolSubscription(
        id: 'test-line-1',
        guardianId: 'guardian-test',
        guardianName: 'منى سامي',
        guardianPhone: '01212345678',
        childName: 'ليلى سامي',
        childGrade: 'الصف الثاني الابتدائي',
        schoolId: store.schools.first.id,
        schoolName: store.schools.first.name,
        schoolArea: store.schools.first.area,
        pickupAddress: 'شارع 9، المعادي',
        pickupLat: 30.0120,
        pickupLng: 31.2450,
        distanceKm: 4.2,
        vehicle: SchoolVehicle.van,
        days: schoolWeekdays,
        morningTime: '06:45',
        returnTime: '14:30',
        roundTrip: true,
        monthlyPrice: 960,
        startsOn: now,
        createdAt: now,
      );
      store.addSchoolSubscription(draft);
      expect(store.subscriptionsForGuardian('guardian-test').first.status, SchoolSubscriptionStatus.pending);
      expect(
        store.availableSchoolLines().any((SchoolSubscription s) => s.id == draft.id),
        isTrue,
      );

      store.acceptSchoolLine(draft.id, captainId: DemoStore.captainId);
      final SchoolSubscription claimed =
          store.subscriptionsForGuardian('guardian-test').firstWhere((s) => s.id == draft.id);
      expect(claimed.status, SchoolSubscriptionStatus.active);
      expect(claimed.captainId, DemoStore.captainId);
      expect(claimed.hasCaptain, isTrue);
      expect(
        store.schoolRunsForCaptain(DemoStore.captainId).any((s) => s.id == draft.id),
        isTrue,
      );
    });

    test('pausing and cancelling a seat keeps the child data', () {
      final SchoolSubscription line = store.subscriptionsForGuardian(DemoStore.riderId).first;
      store.setSchoolStatus(line.id, SchoolSubscriptionStatus.paused);
      expect(
        store.subscriptionsForGuardian(DemoStore.riderId).firstWhere((s) => s.id == line.id).status,
        SchoolSubscriptionStatus.paused,
      );
      store.setSchoolStatus(line.id, SchoolSubscriptionStatus.cancelled);
      final SchoolSubscription cancelled =
          store.subscriptionsForGuardian(DemoStore.riderId).firstWhere((s) => s.id == line.id);
      expect(cancelled.status, SchoolSubscriptionStatus.cancelled);
      expect(cancelled.childName, line.childName);
    });
  });
}
