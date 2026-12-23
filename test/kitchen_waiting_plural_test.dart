import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/format/numbers.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';

/// The kitchen's relative-time line, pinned in every Arabic plural category.
///
/// Two things are protected here, and both have been got wrong once already:
/// the grammar (Arabic selects a different noun for 1, 2, 3-10, 11-99 and
/// 100+) and the digits (# is resolved by AppLocalizations through
/// Numbers.number, so it follows the reader's numeral setting).
void main() {
  final Map<String, String> arabic = AppLocalizations.parseArb(
    File('lib/l10n/app_ar.arb').readAsStringSync(),
  );
  final Map<String, String> english = AppLocalizations.parseArb(
    File('lib/l10n/app_en.arb').readAsStringSync(),
  );
  final AppLocalizations ar = AppLocalizations.fromMap(const Locale('ar'), arabic);
  final AppLocalizations en = AppLocalizations.fromMap(const Locale('en'), english);

  tearDown(() => Numbers.setSystem(NumeralSystem.latin));

  test('every Arabic category of the minutes line reads correctly', () {
    Numbers.setSystem(NumeralSystem.latin);
    expect(ar.plural('kitchenWaitingMinutes', 1), 'ابعت من دقيقة');
    expect(ar.plural('kitchenWaitingMinutes', 2), 'ابعت من دقيقتين');
    expect(ar.plural('kitchenWaitingMinutes', 5), 'ابعت من 5 دقايق');
    expect(ar.plural('kitchenWaitingMinutes', 11), 'ابعت من 11 دقيقة');
    expect(ar.plural('kitchenWaitingMinutes', 45), 'ابعت من 45 دقيقة');
    expect(ar.plural('kitchenWaitingMinutes', 100), 'ابعت من 100 دقيقة');
  });

  test('every Arabic category of the days line reads correctly', () {
    Numbers.setSystem(NumeralSystem.latin);
    expect(ar.plural('kitchenWaitingDays', 1), 'ابعت من يوم');
    expect(ar.plural('kitchenWaitingDays', 2), 'ابعت من يومين');
    expect(ar.plural('kitchenWaitingDays', 5), 'ابعت من 5 أيام');
    expect(ar.plural('kitchenWaitingDays', 11), 'ابعت من 11 يوم');
    expect(ar.plural('kitchenWaitingDays', 100), 'ابعت من 100 يوم');
  });

  test('the number follows the reader, in both numeral systems', () {
    Numbers.setSystem(NumeralSystem.latin);
    expect(ar.plural('kitchenWaitingMinutes', 5), contains('5'));
    Numbers.setSystem(NumeralSystem.arabic);
    expect(ar.plural('kitchenWaitingMinutes', 5), contains('\u0665'));
    expect(ar.plural('kitchenWaitingMinutes', 5), isNot(contains('5')));
  });

  test('the English line is a sentence in both branches', () {
    Numbers.setSystem(NumeralSystem.latin);
    expect(en.plural('kitchenWaitingMinutes', 1), 'Sent a minute ago');
    expect(en.plural('kitchenWaitingMinutes', 5), 'Sent 5 minutes ago');
    expect(en.plural('kitchenWaitingDays', 1), 'Sent a day ago');
    expect(en.plural('kitchenWaitingDays', 3), 'Sent 3 days ago');
  });
}
