import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/supabase_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// A failure has to say which failure it was.
///
/// The cook closing her kitchen got «حصلت مشكلة. إعادة المحاولة بعد لحظة.» for
/// everything, which is a shrug: a dead connection, a refusal and a broken
/// server all read the same and none of them told her what to do.
void main() {
  Future<String> text(WidgetTester tester, String? code) async {
    late String out;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (BuildContext context) {
            out = kitchenErrorText(context, code);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pump();
    return out;
  }

  testWidgets('no connection is not a shrug', (WidgetTester tester) async {
    expect(await text(tester, 'offline'), 'مفيش اتصال. جرّب تاني.');
  });

  testWidgets('a server that answered and failed says so', (WidgetTester tester) async {
    final String message = await text(tester, 'server_error');
    expect(message, 'خطأ في الخادم — نعمل على إصلاحه');
    expect(message, isNot('حصلت مشكلة. إعادة المحاولة بعد لحظة.'));
  });

  testWidgets('a known refusal keeps its own sentence', (WidgetTester tester) async {
    expect(await text(tester, 'unauthorized'), 'سجّل الدخول الأول.');
  });

  test('a successful switch is not an error', () {
    // The shape `set_kitchen_open` really returns. It used to be read for a
    // `status` field it does not have, which threw on every success.
    expect(
      kitchenSwitchError(<String, dynamic>{'kitchen_id': 'k1', 'is_open': false}),
      isNull,
    );
    expect(
      kitchenSwitchError(<String, dynamic>{'error': 'unauthorized'}),
      'unauthorized',
    );
    expect(
      kitchenSwitchError(<Map<String, dynamic>>[
        <String, dynamic>{'error': 'kitchen_not_found'},
      ]),
      'kitchen_not_found',
    );
  });

  test('a policy refusal is a refusal, anything else is the server failing', () {
    expect(
      kitchenServerCode(const PostgrestException(message: 'denied', code: '42501')),
      'unauthorized',
    );
    expect(
      kitchenServerCode(const PostgrestException(message: 'boom', code: '57014')),
      'server_error',
    );
    expect(
      kitchenServerCode(const PostgrestException(message: 'no code')),
      'server_error',
    );
  });

  testWidgets('a dispatch refused for a missing pin says which thing is missing',
      (WidgetTester tester) async {
    // The cook presses «جاهز — ابعت كابتن» on an order whose address has no pin.
    // Before this code existed the refusal arrived as «حصلت مشكلة» and she could
    // not tell a dead connection from a customer who never dropped a point.
    final String sentence = await text(tester, 'missing_drop_point');
    expect(sentence.contains('الخريطة'), isTrue,
        reason: 'it must name the map, which is the thing the customer has to fix');
    expect(sentence, isNot(contains('حصلت مشكلة')));
  });
}
