import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/resilience/fallback_widget.dart';

/// F8.3 — the limited-mode banner offers a retry instead of a blank screen.
void main() {
  testWidgets('shows the message and calls onRetry', (WidgetTester tester) async {
    int retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DegradedBanner(
            message: 'نعرض أسعارًا محفوظة',
            onRetry: () => retries++,
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey<String>(DegradedBanner.bannerKey)), findsOneWidget);
    expect(find.textContaining('نعرض أسعارًا محفوظة'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>(DegradedBanner.retryKey)));
    expect(retries, 1);
  });

  testWidgets('can hide the retry button', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: DegradedBanner(message: 'بدون اتصال')),
      ),
    );
    expect(find.byKey(const ValueKey<String>(DegradedBanner.bannerKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(DegradedBanner.retryKey)), findsNothing);
  });
}
