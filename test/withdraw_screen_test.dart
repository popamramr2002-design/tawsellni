import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/wallet/presentation/withdraw_screen.dart';

import 'support/captain_harness.dart';

Future<void> fillAmount(WidgetTester tester, String amount) async {
  await tester.enterText(find.byKey(const ValueKey<String>('withdraw-amount')), amount);
  await tester.pump();
}

Future<void> submit(WidgetTester tester) async {
  final Finder button = find.text('إرسال طلب السحب');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('the screen shows the balance and the configured minimum',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      wallet: FixedWalletRepository(),
    );
    useTallCaptainScreen(tester, height: 1800);
    await tester.pumpWidget(captainRouterApp(const WithdrawScreen(captain: true), container));
    await tester.pump();
    await tester.pump();

    expect(find.text('سحب من المحفظة'), findsOneWidget);
    expect(find.textContaining('الحد الأدنى'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('withdraw-amount')), findsOneWidget);
  });

  testWidgets('an amount below the minimum is refused', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      wallet: FixedWalletRepository(minimum: 500),
    );
    useTallCaptainScreen(tester, height: 1800);
    await tester.pumpWidget(captainRouterApp(const WithdrawScreen(captain: true), container));
    await tester.pump();
    await tester.pump();

    await fillAmount(tester, '400');
    await submit(tester);

    expect(find.textContaining('الحد الأدنى للسحب'), findsOneWidget);
  });

  testWidgets('an amount above the balance is refused', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      wallet: FixedWalletRepository(balance: 900, minimum: 500),
    );
    useTallCaptainScreen(tester, height: 1800);
    await tester.pumpWidget(captainRouterApp(const WithdrawScreen(captain: true), container));
    await tester.pump();
    await tester.pump();

    await fillAmount(tester, '950');
    await submit(tester);

    expect(find.text('المبلغ أكبر من رصيدك المتاح'), findsOneWidget);
  });

  testWidgets('an empty amount is refused', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    useTallCaptainScreen(tester, height: 1800);
    await tester.pumpWidget(captainRouterApp(const WithdrawScreen(captain: true), container));
    await tester.pump();
    await tester.pump();

    await submit(tester);

    expect(find.text('اكتب مبلغ السحب'), findsOneWidget);
  });

  testWidgets('a missing wallet number is refused after the amount passes',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      wallet: FixedWalletRepository(minimum: 500),
    );
    useTallCaptainScreen(tester, height: 1800);
    await tester.pumpWidget(captainRouterApp(const WithdrawScreen(captain: true), container));
    await tester.pump();
    await tester.pump();

    await fillAmount(tester, '600');
    await tester.enterText(find.byKey(const ValueKey<String>('withdraw-number')), '');
    await submit(tester);

    expect(find.textContaining('أدخل'), findsOneWidget);
  });

  testWidgets('a number from the wrong network is refused', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      wallet: FixedWalletRepository(minimum: 500),
    );
    useTallCaptainScreen(tester, height: 1800);
    await tester.pumpWidget(captainRouterApp(const WithdrawScreen(captain: true), container));
    await tester.pump();
    await tester.pump();

    await fillAmount(tester, '600');
    await tester.enterText(
      find.byKey(const ValueKey<String>('withdraw-number')),
      '01212345678',
    );
    await submit(tester);

    expect(find.textContaining('لازم يبدأ'), findsOneWidget);
  });

  testWidgets('the minimum is read from settings, not hard-coded',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      wallet: FixedWalletRepository(minimum: 100),
    );
    useTallCaptainScreen(tester, height: 1800);
    await tester.pumpWidget(captainRouterApp(const WithdrawScreen(captain: true), container));
    await tester.pump();
    await tester.pump();

    // The helper text must quote the configured minimum (100), not 500.
    final Iterable<String> hints = tester
        .widgetList<Text>(find.textContaining('الحد الأدنى'))
        .map((Text t) => t.data ?? '');
    // Money.format prints Arabic-Indic digits, so the check uses ١٠٠ / ٥٠٠.
    expect(hints.any((String t) => t.contains('١٠٠')), isTrue, reason: hints.join(' | '));
    expect(hints.any((String t) => t.contains('٥٠٠')), isFalse, reason: hints.join(' | '));
  });

  testWidgets('a zero amount is refused', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      wallet: FixedWalletRepository(minimum: 500),
    );
    useTallCaptainScreen(tester, height: 1800);
    await tester.pumpWidget(captainRouterApp(const WithdrawScreen(captain: true), container));
    await tester.pump();
    await tester.pump();

    await fillAmount(tester, '0');
    await submit(tester);

    expect(find.text('اكتب مبلغ السحب'), findsOneWidget);
  });

  testWidgets('the collector wallets are offered as chips', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      wallet: FixedWalletRepository(minimum: 500),
    );
    useTallCaptainScreen(tester, height: 1800);
    await tester.pumpWidget(captainRouterApp(const WithdrawScreen(captain: true), container));
    await tester.pump();
    await tester.pump();

    expect(find.byType(ChoiceChip), findsWidgets);
    expect(find.text('محفظة الاستلام'), findsOneWidget);
  });
}
