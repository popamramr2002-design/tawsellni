@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/presentation/role_selection_screen.dart';

import 'golden_harness.dart';

/// The first screen a brand-new number lands on: which role is this account.
///
/// A render of the code, not a capture of the live app — the live app needs an
/// OTP to a real phone to reach it. The tiles are drawn from
/// `role_selection_screen.dart` exactly as they are written there, fixed Arabic
/// copy and all, so what the picture shows is what the app shows.
void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('role selection — the six tiles, at 390x1560',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 1560);
    AppColors.setDark(false);
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: RoleSelectionScreen(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(RoleSelectionScreen),
      matchesGoldenFile('baselines/role_selection_390_ar.png'),
    );
  });
}
