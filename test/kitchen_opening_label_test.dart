import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// «يفتح بكرة 6:00 م», tested at the boundaries that go wrong silently.
///
/// The three cases are today, tomorrow, and later in the week — and the one that
/// matters most is a kitchen that does not cook tomorrow, where "tomorrow" would
/// be a promise the kitchen does not keep.
void main() {
  setUpAll(() {
    // The labels come from the generated map, so the test needs it loaded the
    // same way the app does.
    kArabicStrings;
  });

  final DateTime now = DateTime(2026, 12, 24, 21, 0); // Thursday, 9 pm

  test('an opening later tonight says today', () {
    final DateTime opens = DateTime(2026, 12, 24, 22, 30);
    expect(kitchenOpeningLabel(opens, now), 'يفتح النهاردة 10:30 م');
  });

  test('tomorrow says tomorrow, with the time', () {
    final DateTime opens = DateTime(2026, 12, 25, 18, 0);
    expect(kitchenOpeningLabel(opens, now), 'يفتح بكرة 6:00 م');
  });

  test('later in the week names the day, never "tomorrow"', () {
    // Friday and Saturday off: the next opening is Sunday the 27th.
    final DateTime opens = DateTime(2026, 12, 27, 18, 0);
    expect(kitchenOpeningLabel(opens, now), 'الأحد 6:00 م');
  });

  test('beyond the week it carries the date, because a weekday is ambiguous', () {
    final DateTime opens = DateTime(2027, 1, 5, 12, 0);
    expect(kitchenOpeningLabel(opens, now), contains('12:00 م'));
    expect(kitchenOpeningLabel(opens, now), contains('5/1'));
  });

  test('the day boundary is midnight, not 24 hours', () {
    // 00:30 tonight is "today" at 21:00, even though it is only three hours away
    // and belongs to the next calendar day — the label follows the calendar,
    // because that is what a person means by "today".
    final DateTime justAfterMidnight = DateTime(2026, 12, 25, 0, 30);
    expect(kitchenOpeningLabel(justAfterMidnight, now), 'يفتح بكرة 12:30 ص');
  });
}
