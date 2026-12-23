import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_menu_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The cook's open/closed bar has to show what the database holds.
///
/// The report that started this: `kitchens.is_open` was `true` in the database
/// and the bar on her screen still said closed. The write had landed. These
/// tests pin the two ways that can happen, because both are about *when* the
/// list is re-read, not about the switch drawing the wrong thing.
class _CountingKitchens extends DemoKitchenRepository {
  _CountingKitchens({this.open = false});

  bool open;

  /// Every `my_kitchens()` the screen makes. The count is the point: a write
  /// that lands while the bar is being rebuilt must still be followed by a read.
  int reads = 0;

  /// Held open to model a slow write, so a test can dispose the screen while the
  /// request is still in flight — which is what the router does when it refuses
  /// a location mid-tap.
  Completer<void>? gate;

  @override
  Future<List<CookKitchen>> myKitchens() async {
    reads++;
    return <CookKitchen>[
      CookKitchen(id: 'k1', name: 'مطبخ الوعد', area: 'الجيزة', isOpen: open),
    ];
  }

  @override
  Future<void> setKitchenOpen(String kitchenId, bool value) async {
    if (gate != null) await gate!.future;
    open = value;
  }
}

class _Host extends StatelessWidget {
  const _Host({required this.showMenu});

  final bool showMenu;

  /// A router, because the shared scaffold's app bar asks it for the way back.
  /// Each pump builds a new one, so switching `showMenu` really does tear the
  /// screen down — which is the condition under test.
  @override
  Widget build(BuildContext context) => MaterialApp.router(
        locale: const Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        routerConfig: GoRouter(
          initialLocation: '/',
          routes: <RouteBase>[
            GoRoute(
              path: '/',
              builder: (_, __) =>
                  showMenu ? const CookMenuScreen() : const SizedBox.shrink(),
            ),
          ],
        ),
      );
}

void main() {
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  String sentence(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey<String>('cook-open-sentence')))
      .data!;

  testWidgets('the bar shows the state the write left behind', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _CountingKitchens repo = _CountingKitchens();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
        child: const _Host(showMenu: true),
      ),
    );
    await settle(tester);

    expect(sentence(tester), 'المطبخ مقفول');
    await tester.tap(find.byKey(const ValueKey<String>('cook-open-sentence')));
    await settle(tester);

    expect(repo.open, isTrue, reason: 'the write itself landed');
    expect(repo.reads, 2, reason: 'a write is followed by a read of the new state');
    expect(sentence(tester), 'المطبخ مفتوح');
  });

  testWidgets('a write that lands while the screen is being torn down still refreshes',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _CountingKitchens repo = _CountingKitchens()..gate = Completer<void>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
        child: const _Host(showMenu: true),
      ),
    );
    await settle(tester);
    expect(repo.reads, 1);

    await tester.tap(find.byKey(const ValueKey<String>('cook-open-sentence')));
    await tester.pump();

    // The router refuses the location mid-tap and the screen goes away while the
    // request is still open. This is the reported shape, not a contrivance.
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
        child: const _Host(showMenu: false),
      ),
    );
    await tester.pump();

    repo.gate!.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // The write landed. Coming back to the screen must not show the value the
    // cached list still holds.
    expect(repo.open, isTrue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
        child: const _Host(showMenu: true),
      ),
    );
    await settle(tester);

    expect(sentence(tester), 'المطبخ مفتوح',
        reason: 'the write succeeded, so the bar must not show the old state');
    // The refresh is deferred until something listens again, which is why the
    // read count only grows now: the container marked the list stale while the
    // screen was gone, and the bar reads the fresh answer on the way back in.
    expect(repo.reads, 2, reason: 'coming back re-reads the list');
  });
}
