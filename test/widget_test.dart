import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tawsellni/core/router/app_router.dart';
import 'package:tawsellni/main.dart';

void main() {
  testWidgets('app boots without errors', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: TawsellniApp()));
    // Splash runs a looping animation, so pump fixed frames instead of pumpAndSettle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(tester.takeException(), isNull);
    expect(find.byType(TawsellniApp), findsOneWidget);
    expect(find.text('توصّلني'), findsWidgets);
  });

  test('route helpers build the expected paths', () {
    expect(AppRoutes.offers('abc'), '/order/abc/offers');
    expect(AppRoutes.track('abc'), '/order/abc/track');
    expect(AppRoutes.rate('t1'), '/rate/t1');
    expect(AppRoutes.captainRequest('r1'), '/captain/request/r1');
    expect(AppRoutes.captainTrip('t1'), '/captain/trip/t1');
  });
}
