import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// The operator's rule, in one place: the picture box is the button.
///
/// These tests exist because the rule is easy to regress one screen at a time.
/// If a future change puts a chip or a bar beside the picture again, the kitchen
/// screens go back to two targets for one job.
void main() {
  Widget host(Widget child) => MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: Center(child: child)),
        ),
      );

  setUp(() {
    AppColors.applyTheme(AppColors.tokens);
  });

  testWidgets('an empty slot is one target and carries its label', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(host(KitchenPhotoTile(
      label: 'أضف صورة',
      onTap: () => taps++,
      tileKey: const ValueKey<String>('tile'),
    )));

    expect(find.byKey(const ValueKey<String>('tile')), findsOneWidget);
    expect(find.text('أضف صورة'), findsOneWidget);
    // No second control: the rule is one target, and a button beside the box is
    // exactly what the rule forbids.
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.byType(ActionChip), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('tile')));
    expect(taps, 1);
  });

  testWidgets('a filled slot keeps the picture as the target', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(host(KitchenPhotoTile(
      url: 'https://example.invalid/dish.jpg',
      height: 132,
      width: double.infinity,
      radius: 16,
      label: 'غيّر الصورة',
      onTap: () => taps++,
      tileKey: const ValueKey<String>('tile'),
    )));
    await tester.pump();

    expect(find.byType(KitchenImage), findsOneWidget);
    expect(find.text('غيّر الصورة'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('tile')));
    expect(taps, 1);
  });

  testWidgets('a running upload takes no taps', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(host(KitchenPhotoTile(
      label: 'أضف صورة',
      busy: true,
      onTap: () => taps++,
      tileKey: const ValueKey<String>('tile'),
    )));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('tile')), warnIfMissed: false);
    expect(taps, 0);
  });
}
