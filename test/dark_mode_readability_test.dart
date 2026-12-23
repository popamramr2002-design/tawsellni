import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/theme/theme_tokens.dart' show contrastRatio;
import 'package:tawsellni/features/profile/presentation/settings_screen.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/core/logic/tier_detector.dart' show RideMode;
import 'package:tawsellni/features/shipping/presentation/shipping_booking_screen.dart';

import 'support/ride_harness.dart';
import 'support/ship_harness.dart';

/// The colour a [Text] is actually drawn on: the nearest ancestor that paints
/// an opaque background.
///
/// The old version of this test asserted that no text was coloured the same as
/// [AppColors.background] or [AppColors.surface]. That was a proxy, and it was
/// only accidentally right: dark ink on a light chip (`onPrimary` on `primary`)
/// is high contrast, and in the dark palette `onPrimary` happens to be the same
/// hex as `background`, so the proxy fired on a correct button. This walks to
/// the surface and measures the ratio instead.
Color? _surfaceBehind(Element element) {
  Color? surface;
  element.visitAncestorElements((Element ancestor) {
    final Widget widget = ancestor.widget;
    Color? painted;
    if (widget is ColoredBox) {
      painted = widget.color;
    } else if (widget is DecoratedBox) {
      final Decoration decoration = widget.decoration;
      if (decoration is BoxDecoration) painted = decoration.color;
    } else if (widget is Container) {
      painted = widget.color;
      final Decoration? decoration = widget.decoration;
      if (painted == null && decoration is BoxDecoration) {
        painted = decoration.color;
      }
    } else if (widget is Material) {
      painted = widget.color ?? widget.backgroundColor;
    } else if (widget is Card) {
      painted = widget.color;
    } else if (widget is Scaffold) {
      painted = widget.backgroundColor;
    }
    if (painted != null && painted.a > 0) {
      surface = painted;
      return false;
    }
    return true;
  });
  return surface;
}

String _hex(Color color) {
  final int value = (color.r * 255).round() << 16 |
      (color.g * 255).round() << 8 |
      (color.b * 255).round();
  return '#${value.toRadixString(16).padLeft(6, '0')}';
}

/// Every text on screen must clear the WCAG ratio against the surface it sits
/// on: 4.5:1 for body text, 3:1 for 18pt and above or bold 14pt and above.
///
/// If the surface cannot be found the test fails. A check that quietly passes
/// when it cannot determine the background is how unreadable text ships.
void _assertReadable() {
  final List<String> failures = <String>[];
  for (final Element element in find.byType(Text).evaluate()) {
    final Text text = element.widget as Text;
    final TextStyle style = DefaultTextStyle.of(element).style.merge(text.style);
    final Color? color = style.color;
    if (color == null) continue;
    final Color? surface = _surfaceBehind(element);
    if (surface == null) {
      failures.add('no painted surface found behind "${text.data ?? text.textSpan}"');
      continue;
    }
    final double size = style.fontSize ?? 14;
    final FontWeight weight = style.fontWeight ?? FontWeight.normal;
    final bool large = size >= 18 || (size >= 14 && weight.index >= FontWeight.w600.index);
    final double required = large ? 3.0 : 4.5;
    final double ratio = contrastRatio(color, surface);
    if (ratio < required) {
      failures.add(
        '"${text.data ?? text.textSpan}" is ${ratio.toStringAsFixed(2)}:1 '
        '(${_hex(color)} on ${_hex(surface)}), '
        'needs $required:1 at ${size}pt',
      );
    }
  }
  expect(failures, isEmpty, reason: failures.join('\n'));
}

void main() {
  testWidgets('settings screen stays readable in dark mode', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AppColors.setDark(true);
    addTearDown(() => AppColors.setDark(false));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _assertReadable();
    expect(tester.takeException(), isNull);
  });

  testWidgets('ride booking screen stays readable in dark mode', (WidgetTester tester) async {
    useTallScreen(tester);
    AppColors.setDark(true);
    addTearDown(() => AppColors.setDark(false));
    final container = rideContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: RideBookingScreen(mode: RideMode.any),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _assertReadable();
    expect(tester.takeException(), isNull);
  });

  testWidgets('shipping booking screen stays readable in dark mode', (WidgetTester tester) async {
    useTallScreen(tester);
    AppColors.setDark(true);
    addTearDown(() => AppColors.setDark(false));
    final container = shipContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: ShippingBookingScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _assertReadable();
    expect(tester.takeException(), isNull);
  });
}
