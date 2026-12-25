import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/captain/domain/dismissals.dart';

/// Two tables hold dismissals tonight — `captain_request_dismissals` for a
/// request, `shipment_dismissals` for a parcel — because a parcel is a
/// `shipments` row and the request table's key refuses it.
///
/// Two tables are two chances to drift, and the day they drift a captain sees
/// work he already put away. So the rule itself lives in one place,
/// `stillDismissed`, and both feeds ask it. The day one of them grows a
/// condition the other does not have, this file stops being a description of
/// the code and starts failing.
void main() {
  group('a dismissal holds until the work changes', () {
    final DateTime said = DateTime(2026, 12, 25, 18, 0);

    test('never dismissed: it shows', () {
      expect(stillDismissed(dismissedAt: null, changedAt: said), isFalse);
    });

    test('dismissed and unchanged: it stays away', () {
      expect(stillDismissed(dismissedAt: said, changedAt: said), isTrue);
    });

    test('the sender changed it afterwards: it comes back as a new offer', () {
      expect(
        stillDismissed(dismissedAt: said, changedAt: said.add(const Duration(minutes: 1))),
        isFalse,
      );
    });

    test('changed before he said no: still away', () {
      expect(
        stillDismissed(dismissedAt: said, changedAt: said.subtract(const Duration(hours: 1))),
        isTrue,
      );
    });

    test('a row with no change stamp is treated as unchanged', () {
      expect(stillDismissed(dismissedAt: said, changedAt: null), isTrue);
    });
  });
}
