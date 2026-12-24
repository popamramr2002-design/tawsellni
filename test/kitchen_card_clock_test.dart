import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// What a closed kitchen says on the storefront card.
///
/// Two states that must not be confused: closed **by the clock** with a known
/// next opening, and closed with no clock at all — a database without the
/// migration, or a kitchen with no week set. The second must never claim a time.
void main() {
  Kitchen kitchen({required bool isOpen, bool? isOpenNow, DateTime? opensNextAt}) =>
      Kitchen(
        id: 'k1',
        name: 'مطبخ أم سلمى',
        area: 'فيصل',
        city: 'الجيزة',
        description: '',
        isOpen: isOpen,
        isOpenNow: isOpenNow,
        opensNextAt: opensNextAt,
      );

  test('no clock column means no clock, never "closed"', () {
    final Kitchen k = kitchen(isOpen: true);
    expect(k.isOpenNow, isNull);
    expect(k.opensNextAt, isNull);
    // The switch alone decides, exactly as before the migration.
    expect(k.orderable, isTrue);
  });

  test('the server can say closed while her switch is on', () {
    // 21:30 on a Thursday outside her hours: the switch is on, the clock is not.
    final Kitchen k = kitchen(
      isOpen: true,
      isOpenNow: false,
      opensNextAt: DateTime(2026, 12, 25, 18, 0),
    );
    expect(k.isOpen, isTrue);
    expect(k.isOpenNow, isFalse);
    expect(k.orderable, isTrue, reason: 'orderable is still her switch');
    // Which is why the card checks both, not just orderable.
    expect(kitchenOpeningLabel(k.opensNextAt!, DateTime(2026, 12, 24, 21, 30)),
        'يفتح بكرة 6:00 م');
  });

  test('an open kitchen says nothing about opening', () {
    final Kitchen k = kitchen(isOpen: true, isOpenNow: true);
    expect(k.isOpenNow, isTrue);
    expect(k.opensNextAt, isNull);
  });
}
