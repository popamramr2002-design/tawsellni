@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/roles_offered.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/presentation/role_selection_screen.dart';

import 'golden_harness.dart';

/// The first screen a brand-new number lands on.
///
/// A render of the code, not a capture of the live app. The merchant tile ships
/// dark until its own shop surface exists, so the render turns it on to show the
/// seventh tile as it will look the day that surface lands.
void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('role selection — the seven tiles, at 390x1800',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 1800);
    RolesOffered.setForTest(RolesOffered.all.toSet());
    addTearDown(RolesOffered.resetForTest);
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
