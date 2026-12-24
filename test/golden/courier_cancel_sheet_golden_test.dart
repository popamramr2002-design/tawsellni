@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/theme/theme_tokens.dart';
import 'package:tawsellni/features/shipping/presentation/cancel_route_sheet.dart';

import 'golden_harness.dart';

/// The two-button sheet he asked for — «رجّع الشحنة» / «ألغى وتحمّل القيمة» —
/// in both themes. It only exists behind a tap, so it had no baseline at all.
class _Host extends StatelessWidget {
  const _Host();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Scaffold(
      body: Center(
        child: TextButton(
          key: const ValueKey<String>('open-sheet'),
          onPressed: () => showCancelRouteSheet(context, l10n),
          child: const Text('إلغاء الطلب'),
        ),
      ),
    );
  }
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final String id in <String>['green', 'mocha']) {
    testWidgets('cancel route sheet, $id', (WidgetTester tester) async {
      ThemeRegistry.select(id);
      addTearDown(() => ThemeRegistry.select('green'));
      useGoldenScreen(tester);

      await tester.pumpWidget(goldenApp(const _Host(), theme: AppTheme.light()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('open-sheet')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('cancel-route-return')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('cancel-route-bear')), findsOneWidget);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('baselines/courier_cancel_sheet_$id.png'),
      );
    });
  }
}
