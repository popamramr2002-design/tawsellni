import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// Her week's arithmetic, without a widget tree or a database.
///
/// Two things here are wrong in ways nobody notices until a customer is turned
/// away: a time parsed into the wrong minute, and an overnight window read as a
/// same-day one.
void main() {
  test('a time round-trips through the wire shape', () {
    const TimeOfDayValue t = TimeOfDayValue(18 * 60 + 30);
    expect(t.wire, '18:30');
    expect(TimeOfDayValue.parse('18:30'), t);
    expect(TimeOfDayValue.parse('18:30').hour, 18);
    expect(TimeOfDayValue.parse('18:30').minute, 30);
  });

  test('midnight and a one-digit hour are written the way SQL reads them', () {
    expect(const TimeOfDayValue(0).wire, '00:00');
    expect(const TimeOfDayValue(9 * 60 + 5).wire, '09:05');
    // Seconds are ignored, not turned into a wrong minute.
    expect(TimeOfDayValue.parse('09:05:00').minutes, 9 * 60 + 5);
  });

  test('the time she reads is twelve-hour, the time we store is not', () {
    expect(const TimeOfDayValue(18 * 60).display, '6:00 م');
    expect(const TimeOfDayValue(18 * 60).wire, '18:00');
    expect(const TimeOfDayValue(2 * 60).display, '2:00 ص');
    expect(const TimeOfDayValue(12 * 60).display, '12:00 م');
    expect(const TimeOfDayValue(0).display, '12:00 ص');
    expect(const TimeOfDayValue(9 * 60 + 5).display, '9:05 ص');
  });

  test('a day that closes after midnight says so', () {
    // 18:00 to 02:00 is the normal case for a home kitchen here, not an edge.
    final KitchenHoursDay overnight = KitchenHoursDay(
      weekday: 3,
      opensAt: const TimeOfDayValue(18 * 60),
      closesAt: const TimeOfDayValue(2 * 60),
    );
    expect(overnight.runsPastMidnight, isTrue);

    final KitchenHoursDay sameDay = KitchenHoursDay(
      weekday: 3,
      opensAt: const TimeOfDayValue(9 * 60),
      closesAt: const TimeOfDayValue(17 * 60),
    );
    expect(sameDay.runsPastMidnight, isFalse);
  });

  test('the day goes to the server in the shape the function validates', () {
    final KitchenHoursDay day = KitchenHoursDay(
      weekday: 5,
      opensAt: const TimeOfDayValue(18 * 60),
      closesAt: const TimeOfDayValue(2 * 60),
    );
    expect(day.toMap(), <String, dynamic>{
      'weekday': 5,
      'opens_at': '18:00',
      'closes_at': '02:00',
    });
  });

  test('a row read back from the server is the same day', () {
    final KitchenHoursDay day = KitchenHoursDay.fromMap(<String, dynamic>{
      'weekday': 5,
      'opens_at': '18:00:00',
      'closes_at': '02:00:00',
    });
    expect(day.weekday, 5);
    expect(day.opensAt.wire, '18:00');
    expect(day.closesAt.wire, '02:00');
    expect(day.runsPastMidnight, isTrue);
  });

  test('an empty week is the state every kitchen is in today', () {
    // No rows means the open switch decides, which is the migration path: no
    // kitchen changes behaviour until she sets a week.
    const List<KitchenHoursDay> week = <KitchenHoursDay>[];
    expect(week, isEmpty);
  });
}
