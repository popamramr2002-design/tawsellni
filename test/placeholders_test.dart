import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/_placeholders/courses_home_screen.dart';
import 'package:tawsellni/features/_placeholders/handyman_home_screen.dart';

import 'support/navigation_harness.dart';

/// Part I — the two new services ship as honest placeholders.
void main() {
  testWidgets('courses and handyman say they are coming soon',
      (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const CoursesHomeScreen()));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>(CoursesHomeScreen.screenKey)), findsOneWidget);
    expect(find.text('قريباً: دورات مدرسية'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('coming-soon-notify')), findsOneWidget);

    await tester.pumpWidget(navigationApp(home: const HandymanHomeScreen()));
    await tester.pump();

    expect(find.text('قريباً: صنايعي'), findsOneWidget);
  });
}
