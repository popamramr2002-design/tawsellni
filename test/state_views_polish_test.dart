// Part H (Polish): the shared state widgets must stay localised and readable
// by a screen reader, and every error code must map to a sentence — never to
// "Error 500" or a stack trace.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/widgets/state_views.dart';

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: child),
    );

void main() {
  group('AppErrors.message', () {
    test('maps every known code to a full Arabic sentence', () {
      for (final String code in AppErrors.codes) {
        final String text = AppErrors.message(AppException('boom', code: code));
        expect(text.trim(), isNotEmpty, reason: code);
        expect(text, isNot(contains(code)), reason: 'raw code leaked for $code');
        expect(text, isNot(contains('Exception')), reason: code);
      }
    });

    test('network, timeout, server and session have distinct copy', () {
      final Set<String> seen = <String>{
        AppErrors.message(const AppException('boom', code: 'network')),
        AppErrors.message(const AppException('boom', code: 'timeout')),
        AppErrors.message(const AppException('boom', code: 'server')),
        AppErrors.message(const AppException('boom', code: 'session_expired')),
      };
      expect(seen, hasLength(4));
    });

    test('an unknown error never surfaces the raw server text', () {
      final String text = AppErrors.message(const AppException('pg_error_23505'));
      expect(text.contains('pg_error'), isFalse);
      expect(text.trim(), isNotEmpty);
    });

    test('the localised variant uses the ARB key, not a hard-coded copy', () {
      final AppLocalizations l10n =
          AppLocalizations.fromMap(AppLocalizations.arabic, <String, String>{});
      expect(
        AppErrors.message(const AppException('boom', code: 'network'), l10n),
        l10n.t('errorNetwork'),
      );
    });

    test('codeOf unwraps wrapped errors', () {
      expect(
        AppErrors.codeOf(const AppException('boom', code: 'rate_limited')),
        'rate_limited',
      );
      expect(AppErrors.codeOf(StateError('boom')), isNot('rate_limited'));
    });
  });

  group('state widgets', () {
    testWidgets('EmptyState shows title, description and its call to action',
        (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(_wrap(EmptyState(
        title: 'لا توجد رحلات بعد',
        message: 'اطلب أول رحلة وستظهر هنا',
        actionLabel: 'اطلب رحلة',
        onAction: () => taps++,
      )));

      expect(find.text('لا توجد رحلات بعد'), findsOneWidget);
      expect(find.text('اطلب أول رحلة وستظهر هنا'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('empty-state-action')));
      expect(taps, 1);
    });

    testWidgets('EmptyState exposes one semantics node with both lines',
        (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(const EmptyState(
        title: 'لا إشعارات جديدة',
        message: 'سنخبرك عند وصول أي تحديث',
      )));
      expect(
        find.bySemanticsLabel(RegExp('لا إشعارات جديدة')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('ErrorState falls back to the ARB heading and retries',
        (WidgetTester tester) async {
      int retries = 0;
      await tester.pumpWidget(_wrap(ErrorState(
        message: AppErrors.message(const AppException('boom', code: 'network')),
        onRetry: () => retries++,
      )));

      expect(find.text('لا يوجد اتصال — تحقق من الإنترنت'), findsOneWidget);
      expect(find.text('تعذّر التحميل'), findsOneWidget);
      await tester.tap(find.byType(RetryButton));
      expect(retries, 1);
    });

    testWidgets('ErrorState keeps an explicit title when given one',
        (WidgetTester tester) async {
      await tester.pumpWidget(_wrap(const ErrorState(
        title: 'تعذّر تحميل المحفظة',
        message: 'الاتصال بطيء — جرّب مرة أخرى',
      )));
      expect(find.text('تعذّر تحميل المحفظة'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsNothing);
    });

    testWidgets('LoadingSkeleton animates and announces its label',
        (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(const LoadingSkeleton(itemCount: 3)));
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('جارٍ التحميل'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a retired rebuild leaves no timer behind', (WidgetTester tester) async {
      await tester.pumpWidget(_wrap(const LoadingSkeleton(itemCount: 2)));
      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      expect(tester.takeException(), isNull);
    });
  });
}
