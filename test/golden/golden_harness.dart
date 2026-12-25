import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/widgets/map_canvas.dart';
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
  // Every golden suite calls this in `setUpAll`, so it is the one place that can
  // install the tolerance for all of them. See [GoldenNoiseComparator].
  useGoldenNoiseTolerance();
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
  // The map's on-disk tile cache asks `path_provider` for a directory, and a
  // test has no platform: the call throws from an async gap and fails the test
  // a second after the frame was captured. Caching is not what a golden is
  // evidence for, so it is off for every baseline.
  MapCanvas.tileCaching = false;
  addTearDown(() => MapCanvas.tileCaching = true);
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

/// How far a golden may drift before it counts as a change.
///
/// A golden is evidence for layout, spacing, colour, text and digits. It is not
/// evidence for the last bit of an antialiased edge. On 25 Dec the rider form
/// baseline failed on **one pixel of 329,160** — at (203, 372), on the
/// antialiased top edge of the «يلا بينا» button — differing by one level in the
/// green channel, with no glyph and no row involved. The same commit rendered
/// that pixel one way on one run and the other way on the next, so a
/// zero-tolerance comparator turns a rounding difference into a red gate on the
/// deploy path.
///
/// This is **not** the capture artifact the note at the top of this file warns
/// about (the 1px baseline line under every text run). That one is in every
/// image and widening for it would hide real type changes. This is a bound on
/// how far individual pixels may drift, and it is deliberately tiny: at most
/// [goldenNoisyPixelBudget] pixels, each at most [goldenChannelDeltaBudget]
/// levels from the baseline.
///
/// The budget must stay far below the smallest real change these baselines can
/// carry. The smallest one documented here is the 162px local-SDK drift on
/// `ride_card_default.png` — twenty times this budget. A moved row, a wrapped
/// label, a colour or a size change is thousands of pixels or a channel jump of
/// tens of levels, and is still refused. `role_details_golden_test.dart` proves
/// that on purpose by nudging the form and expecting the failure.
const int goldenNoisyPixelBudget = 8;
const int goldenChannelDeltaBudget = 2;

/// The comparator the golden suite runs on: the standard one, plus a floor of
/// antialiasing noise.
///
/// Anything outside the budget is handed to [LocalFileComparator], so a real
/// change produces exactly the failure it always did — the same diff images, the
/// same message, the same percentage.
class GoldenNoiseComparator extends LocalFileComparator {
  GoldenNoiseComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final _GoldenNoise? noise = await _measure(imageBytes, golden);
    if (noise == null) return super.compare(imageBytes, golden);
    if (noise.withinBudget) {
      if (noise.pixels > 0) {
        // ignore: avoid_print
        print('golden: $golden differs by ${noise.pixels} pixel(s), at most '
            '${noise.maxDelta} level(s) — antialiasing noise, not a change');
      }
      return true;
    }
    return super.compare(imageBytes, golden);
  }

  /// Counts the pixels that differ and the largest channel difference.
  ///
  /// `null` means "cannot measure" — a missing baseline or an image this cannot
  /// decode — and the caller then falls through to the standard comparison so
  /// the failure is the familiar one.
  Future<_GoldenNoise?> _measure(Uint8List actual, Uri golden) async {
    final File expectedFile = File.fromUri(basedir.resolveUri(golden));
    if (!expectedFile.existsSync()) return null;
    final ui.Image? actualImage = await _decode(actual);
    final ui.Image? expectedImage = await _decode(expectedFile.readAsBytesSync());
    if (actualImage == null || expectedImage == null) return null;
    if (actualImage.width != expectedImage.width ||
        actualImage.height != expectedImage.height) {
      actualImage.dispose();
      expectedImage.dispose();
      // A different size is never noise.
      return const _GoldenNoise(1 << 30, 255);
    }
    final ByteData? actualBytes =
        await actualImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    final ByteData? expectedBytes =
        await expectedImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    actualImage.dispose();
    expectedImage.dispose();
    if (actualBytes == null || expectedBytes == null) return null;
    int pixels = 0;
    int maxDelta = 0;
    for (int i = 0; i < actualBytes.lengthInBytes; i += 4) {
      int delta = 0;
      for (int channel = 0; channel < 4; channel++) {
        final int difference =
            (actualBytes.getUint8(i + channel) - expectedBytes.getUint8(i + channel)).abs();
        if (difference > delta) delta = difference;
      }
      if (delta == 0) continue;
      pixels++;
      if (delta > maxDelta) maxDelta = delta;
    }
    return _GoldenNoise(pixels, maxDelta);
  }

  static Future<ui.Image?> _decode(Uint8List bytes) async {
    try {
      final ui.Codec codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      return frame.image;
    } catch (_) {
      return null;
    }
  }
}

class _GoldenNoise {
  const _GoldenNoise(this.pixels, this.maxDelta);

  final int pixels;
  final int maxDelta;

  bool get withinBudget =>
      pixels <= goldenNoisyPixelBudget && maxDelta <= goldenChannelDeltaBudget;
}

/// Installs [GoldenNoiseComparator] over the default one, keeping its directory.
void useGoldenNoiseTolerance() {
  final GoldenFileComparator current = goldenFileComparator;
  if (current is GoldenNoiseComparator) return;
  if (current is! LocalFileComparator) return;
  goldenFileComparator =
      GoldenNoiseComparator(current.basedir.resolve('golden_harness.dart'));
}

/// Lets a real (non-fake-time) future land without guessing a wall-clock delay.
///
/// `pumpAndSettle` only advances fake time, so a screen waiting on a repository
/// future needs a real turn of the event loop. A fixed `Duration(milliseconds:
/// 20)` inside `runAsync` is a guess that a loaded runner can lose; a zero delay
/// lands as soon as the pending microtask runs, and a few rounds of it settle the
/// tree without naming a duration anybody has to believe.
Future<void> settlePendingFutures(WidgetTester tester, {int rounds = 5}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
