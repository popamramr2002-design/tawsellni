import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// What her storefront says about being open, in the four cases that exist.
///
/// The three closed cases are the point: `opens_next_at` is the *next* open, so a
/// kitchen shut until Friday must not be announced as opening tomorrow. And with
/// no hours at all it must say the old thing rather than invent a time.
Kitchen _kitchen({
  required bool open,
  DateTime? opens,
  DateTime? closes,
  DateTime? today,
}) =>
    Kitchen(
      id: 'k-1',
      name: 'مطبخ أم سلمى',
      area: 'فيصل',
      isOpen: open,
      opensAtLocal: opens,
      closesAtLocal: closes,
      todayLocal: today,
    );

Future<String> _label(WidgetTester tester, Kitchen kitchen) async {
  late String text;
  await tester.pumpWidget(MaterialApp(
    home: Builder(builder: (BuildContext context) {
      text = kitchenStatusLabel(context, kitchen);
      return const SizedBox.shrink();
    }),
  ));
  return text;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ar', null);
  });

  final DateTime today = DateTime(2026, 12, 25);

  testWidgets('open with a closing time says the hour', (WidgetTester t) async {
    final String text = await _label(t,
        _kitchen(open: true, closes: DateTime(2026, 12, 25, 23), today: today));
    expect(text, contains('11:00'));
    expect(text, isNot(contains('مفتوح دلوقتي')));
  });

  testWidgets('closed and opening later today', (WidgetTester t) async {
    final String text = await _label(t,
        _kitchen(open: false, opens: DateTime(2026, 12, 25, 18), today: today));
    expect(text, contains('النهارده'));
  });

  testWidgets('closed and opening tomorrow', (WidgetTester t) async {
    final String text = await _label(t,
        _kitchen(open: false, opens: DateTime(2026, 12, 26, 18), today: today));
    expect(text, contains('بكرة'));
  });

  testWidgets('closed until Friday is not tomorrow', (WidgetTester t) async {
    final String text = await _label(t,
        _kitchen(open: false, opens: DateTime(2027, 1, 1, 18), today: today));
    expect(text, isNot(contains('بكرة')));
    expect(text, contains('الجمعة'));
  });

  testWidgets('no hours at all keeps the old wording', (WidgetTester t) async {
    expect(await _label(t, _kitchen(open: true)), contains('مفتوح'));
    expect(await _label(t, _kitchen(open: false)), contains('مقفول'));
  });
}
