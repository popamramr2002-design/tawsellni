import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/_placeholders/courses_home_screen.dart';

import 'support/navigation_harness.dart';

/// Part I — courses still ships as an honest placeholder. الصنايعي has its own
/// screens now (`lib/features/handyman/`), so it is no longer one.
void main() {
  testWidgets('courses still says it is coming soon', (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const CoursesHomeScreen()));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>(CoursesHomeScreen.screenKey)), findsOneWidget);
    expect(find.text('قريباً: دورات مدرسية'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('coming-soon-notify')), findsOneWidget);
  });
}
