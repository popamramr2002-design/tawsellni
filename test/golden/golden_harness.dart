import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';

/// Shared setup for the golden suites (`test/golden/`).
///
/// Two things decide whether a golden is evidence or noise:
///
///   0. **What a golden is evidence for.** Layout, spacing, colour, text and
///      digits. It is *not* evidence that an icon looks right unless the icon
///      font is loaded below — it is, since `MaterialIcons-Regular.otf` is
///      bundled in `test/golden/fonts/` — and it has never been evidence for
///      behaviour, motion or anything the platform draws (system dialogs,
///      keyboards, maps).
///
///   1. **The real typeface.** `flutter test` renders with Ahem — every glyph a
///      filled box, every Arabic string far wider than it really is — unless the
///      app's own font is loaded first. Loading `assets/fonts/Tajawal-*.ttf`
///      here means a 360 pt screen fits the way it fits on the phone, and a
///      layout that overflows in a golden is a layout that overflows for a user.
///   3. **The yellow line under every text run is a capture artifact.** Every
///      baseline in this directory carries a 1px line at each text baseline,
///      colour `(249,250,100)`. It is in the images from before the type scale,
///      it reproduces in a bare `Text` in its own golden with no app code, and it
///      is not `debugPaintBaselinesEnabled` — setting that false changes nothing.
///      It comes out of the golden capture path of this Flutter version, not from
///      the app. Do not "fix" it by regenerating, and do not widen a tolerance to
///      absorb it: a golden that carries these lines still catches a layout, size
///      or colour change. The only cost is that a diff percentage reads slightly
///      high, and higher for a wider face — which is why Cairo's diff looked
///      bigger than the type change alone would make it.
///
///   2. **One fixed surface.** 360 × 800 at device pixel ratio 1: the Samsung
///      Galaxy S8+ size the plan names, and an image whose pixels are the layout
///      units, so a diff is readable without scaling.
///
/// Goldens are only as good as their baseline: run
/// `flutter test --update-goldens test/golden` after an intentional UI change and
/// review the new images in the diff.
Future<void> loadGoldenFonts() async {
  // Only the four weights the app actually styles with; ExtraBold/Black are
  // unused by `AppTextStyles` but cheap to keep for display sizes.
  const Map<String, List<String>> families = <String, List<String>>{
    // The face the app paints. It is the one that must be loaded or every
    // golden is boxes: `flutter test` renders with Ahem until a real font is
    // registered, and a baseline full of tofu still "passes".
    'Cairo': <String>[
      'assets/fonts/Cairo-Regular.ttf',
      'assets/fonts/Cairo-Medium.ttf',
      'assets/fonts/Cairo-Bold.ttf',
    ],
    // The older face, still bundled and still selectable from the dashboard, so
    // a screen that names it renders as it does on a phone.
    'Tajawal': <String>[
      'assets/fonts/Tajawal-Regular.ttf',
      'assets/fonts/Tajawal-Medium.ttf',
      'assets/fonts/Tajawal-Bold.ttf',
      'assets/fonts/Tajawal-ExtraBold.ttf',
    ],
    // Icons, from the copy of the SDK's own Material font kept in the repo so
    // the same file is used on a laptop and on a runner. Without it every
    // `Icon(...)` in a golden is an empty box, which is how a screen full of
    // tofu went unnoticed in the baselines for months.
    'MaterialIcons': <String>['test/golden/fonts/MaterialIcons-Regular.otf'],
  };
  for (final MapEntry<String, List<String>> family in families.entries) {
    final FontLoader loader = FontLoader(family.key);
    for (final String path in family.value) {
      final ByteData bytes = ByteData.sublistView(File(path).readAsBytesSync());
      loader.addFont(Future<ByteData>.value(bytes));
    }
    await loader.load();
  }
}

/// The 360 × 800 surface every golden is rendered on.
///
/// [width] is a parameter because the wallet's two role layouts were reviewed at
/// 390 — the width the phone in the owner's hand actually has — and a baseline
/// that claims to show a screen at 390 has to have been rendered at 390.
void useGoldenScreen(WidgetTester tester,
    {double width = 360, double height = 800}) {
  // The binding paints every elevation shadow as OPAQUE BLACK unless told
  // otherwise: a baseline of the cook's add button carried a hard black ring the
  // app never draws, and a review called a defect on it. Shadows are part of what
  // a baseline is for. Restored in an `addTearDown`, not a `tearDown`, because
  // the binding asserts before package:test's teardowns run.
  //
  // ONE BASELINE IS EXEMPT, and it must stay that way until the debt is paid:
  // `ride_card_default.png` in `ride_history_golden_test.dart` sets
  // `debugDisableShadows = true` for itself. Its committed image is what CI
  // renders; a render on this machine is 0.23% (162px) away from it — local-SDK
  // drift — so regenerating it here turns CI red, and this card's shadow is
  // 5.63% (4006px), so it cannot keep the old image either. Do not "finish the
  // shadow work" by flipping that override off: it will go red for a reason that
  // is not in your change.
  //
  // It ends the day the local Flutter SDK matches the runner's. Then that file
  // can be regenerated with shadows on and the override deleted.
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// Wraps [home] in the app theme, RTL, and a provider scope.
///
/// [direction] and [theme] are parameters because two of the eleven baselines
/// exist precisely to catch a regression in one of them: an LTR layout and the
/// dark palette.
/// Wraps [home] in the app theme, RTL, and a provider scope.
///
/// [direction] and [theme] are parameters because two of the eleven baselines
/// exist precisely to catch a regression in one of them: an LTR layout and the
/// dark palette.
Widget goldenApp(
  Widget home, {
  ProviderContainer? container,
  ThemeData? theme,
  TextDirection direction = TextDirection.rtl,
}) {
  final ThemeData resolved = theme ?? AppTheme.light();
  // Mirrors `TawsellniApp.builder`: the screens below read [AppColors], so the
  // static dark switch has to match the theme that is rendered here too.
  AppColors.setDark(resolved.brightness == Brightness.dark);
  final Widget app = MaterialApp(
    theme: resolved,
    home: Directionality(textDirection: direction, child: home),
  );
  if (container == null) return ProviderScope(child: app);
  return UncontrolledProviderScope(container: container, child: app);
}

/// The same surface for the screens that push routes (`context.push`), so a
/// golden can render the real screen instead of a widget-level stand-in.
Widget goldenRouterApp(
  GoRouter router, {
  ProviderContainer? container,
  ThemeData? theme,
  TextDirection direction = TextDirection.rtl,
}) {
  final ThemeData resolved = theme ?? AppTheme.light();
  AppColors.setDark(resolved.brightness == Brightness.dark);
  final Widget app = MaterialApp.router(
    theme: resolved,
    routerConfig: router,
    builder: (BuildContext context, Widget? child) => Directionality(
      textDirection: direction,
      child: child ?? const SizedBox.shrink(),
    ),
  );
  if (container == null) return ProviderScope(child: app);
  return UncontrolledProviderScope(container: container, child: app);
}
