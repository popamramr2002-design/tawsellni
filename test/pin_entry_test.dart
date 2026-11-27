import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/widgets/app_widgets.dart';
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

Future<void> enterCode(WidgetTester tester, String code) async {
  for (int i = 0; i < code.length; i++) {
    await tester.enterText(find.byKey(ValueKey<String>('pin-digit-$i')), code[i]);
    await tester.pump();
  }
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
    for (int i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey<String>('pin-digit-$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey<String>('pin-verify')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pin-remaining')), findsOneWidget);
    expect(find.text('باقي 3 محاولة'), findsOneWidget);
    await disposePin(tester);
  });

  testWidgets('typing a digit moves focus to the next box', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);

    await tester.enterText(find.byKey(const ValueKey<String>('pin-digit-0')), '1');
    await tester.pump();

    final TextField first = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('pin-digit-0')),
    );
    final TextField second = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('pin-digit-1')),
    );
    expect(first.controller!.text, '1');
    expect(second.focusNode!.hasFocus, isTrue);
    await disposePin(tester);
  });

  testWidgets('letters are rejected by the digit formatter', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);

    await tester.enterText(find.byKey(const ValueKey<String>('pin-digit-0')), 'a');
    await tester.pump();

    final TextField box = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('pin-digit-0')),
    );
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
    await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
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

    for (int attempt = 0; attempt < 3; attempt++) {
      await enterCode(tester, '9999');
      await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      for (int i = 0; i < 4; i++) {
        await tester.enterText(find.byKey(ValueKey<String>('pin-digit-$i')), '');
      }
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
    for (int attempt = 0; attempt < 3; attempt++) {
      await enterCode(tester, '9999');
      await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      for (int i = 0; i < 4; i++) {
        await tester.enterText(find.byKey(ValueKey<String>('pin-digit-$i')), '');
      }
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
    await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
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
    await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
    await tester.pumpAndSettle();

    expect(popped, isTrue);
    expect(find.text('open-pin'), findsOneWidget);
    await disposePin(tester);
  });

  testWidgets('every box carries an Arabic semantic label', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpPin(tester, container);

    expect(find.bySemanticsLabel('خانة 1 من 4'), findsOneWidget);
    expect(find.bySemanticsLabel('خانة 4 من 4'), findsOneWidget);
    await disposePin(tester);
  });

  testWidgets('a repository failure is shown on the screen', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      captain: RecordingCaptainRepository(failPin: true),
    );
    await pumpPin(tester, container);

    await enterCode(tester, '1234');
    await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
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
