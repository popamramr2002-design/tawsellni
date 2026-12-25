import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/widgets/app_widgets.dart';
import 'package:tawsellni/features/auth/presentation/widgets/otp_input.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
import 'package:tawsellni/features/captain/domain/entities/pin_verification.dart';
import 'package:tawsellni/features/captain/presentation/pin_entry_screen.dart';

import 'support/captain_harness.dart';

Future<void> pumpPin(
  WidgetTester tester,
  ProviderContainer container, {
  String tripId = 't-pin-1',
  bool autoStart = false,
}) async {
  useTallCaptainScreen(tester, height: 1200);
  await tester.pumpWidget(
    captainRouterApp(PinEntryScreen(tripId: tripId, autoStart: autoStart), container),
  );
  await tester.pump();
}

/// The ride code is one hidden input behind four painted boxes, the same
/// widget the login code screen uses. The old `pin-digit-$i` finders are gone
/// with the four TextFields: there is one field, and typing the fourth digit
/// submits by itself.
Finder pinField() => find.descendant(of: find.byType(OtpInput), matching: find.byType(TextField));

Future<void> enterCode(WidgetTester tester, String code) async {
  await tester.enterText(pinField(), code);
  await tester.pump();
}

Future<void> disposePin(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  setUp(() {
    CaptainRepository.resetDemoPinState();
    FeatureFlags.setCaptainPinEnabled(false);
  });

  tearDown(() {
    CaptainRepository.resetDemoPinState();
    FeatureFlags.setCaptainPinEnabled(false);
  });

  testWidgets('renders four boxes, the verify button and the attempt hint',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);

    expect(find.byKey(const ValueKey<String>(PinEntryScreen.screenKey)), findsOneWidget);
    expect(find.byType(OtpInput), findsOneWidget);
    expect(tester.widget<OtpInput>(find.byType(OtpInput)).length, 4);
    // One input for four boxes. Four real inputs in the web build was the bug.
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pin-verify')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pin-remaining')), findsOneWidget);
    expect(find.text('باقي 3 محاولة'), findsOneWidget);
    await disposePin(tester);
  });

  testWidgets('the digits land in the one input behind the boxes',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);

    await tester.enterText(pinField(), '12');
    await tester.pump();

    final TextField input = tester.widget<TextField>(pinField());
    expect(input.controller!.text, '12');
    await disposePin(tester);
  });

  testWidgets('letters are rejected by the digit formatter', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);

    await tester.enterText(pinField(), 'a');
    await tester.pump();

    final TextField box = tester.widget<TextField>(pinField());
    expect(box.controller!.text, isEmpty);
    await disposePin(tester);
  });

  testWidgets('a short code is refused before any call', (WidgetTester tester) async {
    final RecordingCaptainRepository repository = RecordingCaptainRepository();
    final ProviderContainer container = captainContainer(captain: repository);
    await pumpPin(tester, container);

    await enterCode(tester, '12');
    await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
    await tester.pump();

    expect(find.text('أكمل الأربعة أرقام أولًا.'), findsOneWidget);
    expect(repository.pins, isEmpty);
    await disposePin(tester);
  });

  testWidgets('a wrong code shows the countdown of attempts', (WidgetTester tester) async {
    final RecordingCaptainRepository repository = RecordingCaptainRepository();
    final ProviderContainer container = captainContainer(captain: repository);
    await pumpPin(tester, container);

    await enterCode(tester, '9999');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey<String>('pin-error')), findsOneWidget);
    expect(find.textContaining('باقي 2 محاولة'), findsOneWidget);
    expect(repository.pins.single.ok, isFalse);
    expect(repository.pins.single.code, PinCode.wrong);
    await disposePin(tester);
  });

  testWidgets('the third wrong code locks the entry for 60 seconds',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);

    // Three wrong codes, each one different so the field actually changes;
    // the fourth digit submits by itself.
    for (final String wrong in <String>['9999', '8888', '7777']) {
      await enterCode(tester, wrong);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.byKey(const ValueKey<String>('pin-lockout')), findsOneWidget);
    expect(find.textContaining('أعد المحاولة بعد'), findsOneWidget);
    final AppButton verify = tester.widget<AppButton>(
      find.byKey(const ValueKey<String>('pin-verify')),
    );
    expect(verify.onPressed, isNull);
    await disposePin(tester);
  });

  testWidgets('the countdown decreases every second while locked',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);
    // Three wrong codes, each one different so the field actually changes;
    // the fourth digit submits by itself.
    for (final String wrong in <String>['9999', '8888', '7777']) {
      await enterCode(tester, wrong);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.text('أعد المحاولة بعد 60 ثانية'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('أعد المحاولة بعد 59 ثانية'), findsOneWidget);
    await disposePin(tester);
  });

  testWidgets('the correct demo PIN navigates to the trip', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container, tripId: 't-pin-ok');

    await enterCode(tester, '1234');
    await tester.pumpAndSettle();

    expect(find.text('trip-marker-t-pin-ok'), findsOneWidget);
    await disposePin(tester);
  });

  testWidgets('with autoStart a correct PIN pops true instead of navigating',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    bool? popped;
    useTallCaptainScreen(tester, height: 1200);
    await tester.pumpWidget(
      captainRouterApp(
        Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async {
              popped = await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (_) => const PinEntryScreen(tripId: 't-pin-pop', autoStart: true),
                ),
              );
            },
            child: const Text('open-pin'),
          ),
        ),
        container,
      ),
    );
    await tester.tap(find.text('open-pin'));
    await tester.pumpAndSettle();

    await enterCode(tester, '1234');
    await tester.pumpAndSettle();

    expect(popped, isTrue);
    expect(find.text('open-pin'), findsOneWidget);
    await disposePin(tester);
  });

  testWidgets('the four boxes are one input, so a screen reader reads one field',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);

    // The per-box labels went with the per-box fields. The code is now one
    // input behind four painted boxes, the widget the login screen uses.
    expect(find.byType(OtpInput), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await disposePin(tester);
  });

  testWidgets('a repository failure is shown on the screen', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      captain: RecordingCaptainRepository(failPin: true),
    );
    await pumpPin(tester, container);

    await enterCode(tester, '1234');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('تعذّر التحقق'), findsOneWidget);
    await disposePin(tester);
  });

  testWidgets('the demo gate always accepts 1234 and rejects anything else',
      (WidgetTester tester) async {
    final CaptainRepository repository = demoCaptainRepository();
    expect((await repository.verifyRidePin(tripId: 't-1', pin: '1234')).ok, isTrue);
    expect((await repository.verifyRidePin(tripId: 't-1', pin: '0000')).ok, isFalse);
    expect(CaptainRepository.demoPin, '1234');
  });

  testWidgets('the help button explains where the code comes from',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('pin-help')));
    await tester.pump();

    expect(find.textContaining('الراكب'), findsWidgets);
    await disposePin(tester);
  });
}
