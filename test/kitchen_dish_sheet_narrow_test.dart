import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_menu_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The editor's photo box went from 132 to 262 high so it shows the crop the
/// customer gets. This is the bill for that: 130 more pixels inside a sheet, on
/// the narrowest phone the app supports. The body scrolls, so the check is that
/// the save button can be brought fully on screen — a taller preview that pushes
/// «احفظ» under the home indicator would be a worse bug than a cropped photo.
void main() {
  testWidgets('the taller photo does not hide the save button at 320',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppColors.applyTheme(AppColors.tokens);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
        ],
        child: const MaterialApp(
          locale: Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CookMenuScreen(),
        ),
      ),
    );
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final Finder menu = find.byWidgetPredicate(
      (Widget w) => w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('cook-dish-menu-'),
    );
    expect(menu, findsWidgets);
    await tester.tap(menu.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تعديل الطبق').last);
    await tester.pumpAndSettle();

    final Finder save = find.byKey(const ValueKey<String>('cook-dish-save'));
    expect(save, findsOneWidget);
    // The sheet scrolls: bring it into view and check it lands inside the
    // screen rather than under the home indicator.
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    final Rect rect = tester.getRect(save);
    expect(rect.top, lessThan(640));
    expect(rect.bottom, lessThanOrEqualTo(640));
  });
}
