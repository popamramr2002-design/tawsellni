import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/core/network/bounded_read.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchens_home_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';
import 'package:tawsellni/features/support/presentation/notifications_screen.dart';

/// A read that never answers must not be a screen that never says anything.
///
/// On the live storefront a `kitchen_cards` request was issued and then never
/// returned: no response, no failure. The screen sat in its loading state
/// forever, which in a still image is a blank page and on a phone is a dead app.
/// This test reproduces that state without a network, so it cannot flake: the
/// repository hands back a future that never completes, and the only thing that
/// can end the wait is the bound.
class _HangingRepository extends DemoKitchenRepository {
  int calls = 0;

  @override
  Future<List<Kitchen>> kitchens({String? area}) {
    calls++;
    return Completer<List<Kitchen>>().future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a read that never answers paints the skeleton, then words and a retry',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final _HangingRepository repository = _HangingRepository();

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(repository),
        notificationsProvider.overrideWith((Ref ref) async => const <AppNotification>[]),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: KitchensHomeScreen(),
          ),
        ),
      ),
    );
    await tester.pump();

    // First frame: the skeleton, so a screenshot cannot be mistaken for a
    // broken screen while the read is still open.
    expect(find.byKey(const ValueKey<String>('skeleton-0')), findsOneWidget);
    expect(repository.calls, 1);

    // The request never answers, so only the bound can end this wait.
    await tester.pump(kScreenReadTimeout + const Duration(seconds: 1));
    await tester.pump();

    expect(
      find.text(kArabicStrings['kitchenError_timeout']!),
      findsOneWidget,
      reason: 'a read that timed out must say so in words, not stay blank',
    );
    expect(find.byKey(const ValueKey<String>('skeleton-0')), findsNothing);

    // The retry re-fires the read rather than only repainting.
    await tester.tap(find.text(kArabicStrings['retry']!));
    await tester.pump();
    expect(repository.calls, 2, reason: 'the retry must re-fire the request');

    // The re-fired read is still open, and it carries its own bound. Let it
    // reach that bound so no timer outlives the widget tree.
    await tester.pump(kScreenReadTimeout + const Duration(seconds: 1));
    await tester.pump();
    expect(find.text(kArabicStrings['kitchenError_timeout']!), findsOneWidget);
  });
}
