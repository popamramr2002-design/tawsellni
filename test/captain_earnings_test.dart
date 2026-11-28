import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_stats.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_earnings_screen.dart';
import 'package:tawsellni/features/wallet/domain/entities/wallet_models.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

/// Part J (J2.3) — balance, one window of totals, transactions, withdraw.
void main() {
  ProviderContainer containerUnderTest({List<WalletTransaction> transactions = const <WalletTransaction>[]}) =>
      captainDrawerContainer(
        summary: const WalletSummary(
          balance: 1500,
          monthEarnings: 500,
          monthCommission: 50,
          monthTrips: 5,
        ),
        transactions: transactions,
        stats: <CaptainPeriod, CaptainStats>{
          CaptainPeriod.today: statsOf(CaptainPeriod.today, trips: 2, gross: 100, commission: 10),
          CaptainPeriod.week: statsOf(CaptainPeriod.week, trips: 9, gross: 700, commission: 70),
          CaptainPeriod.month: statsOf(CaptainPeriod.month, trips: 30, gross: 3000, commission: 300),
        },
      );

  Future<void> pump(WidgetTester tester, ProviderContainer container) async {
    useTallCaptainScreen(tester, height: 2400);
    await tester.pumpWidget(captainDrawerApp(const CaptainEarningsScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  // The screen passes the raw number and `_resolve` formats it; the expectation
  // has to do the same or the two strings differ in digits.
  String trips(int count) =>
      testL10n.t('captain_earnings_trips', <String, Object?>{'count': count});

  testWidgets('shows the balance, the window totals and the withdraw door',
      (WidgetTester tester) async {
    final ProviderContainer container = containerUnderTest();
    await pump(tester, container);

    expect(find.byKey(const ValueKey<String>('captain-earnings-balance')), findsOneWidget);
    expect(find.text(testL10n.money(1500)), findsOneWidget);
    expect(find.text(testL10n.money(100)), findsOneWidget);
    expect(find.text(trips(2)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('captain-earnings-withdraw')));
    await tester.pumpAndSettle();
    expect(find.text('marker-withdraw'), findsOneWidget);
  });

  testWidgets('each period tab reads its own window', (WidgetTester tester) async {
    final ProviderContainer container = containerUnderTest();
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('captain-earnings-tab-week')));
    await tester.pumpAndSettle();
    expect(find.text(testL10n.money(700)), findsOneWidget);
    expect(find.text(trips(9)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('captain-earnings-tab-month')));
    await tester.pumpAndSettle();
    expect(find.text(testL10n.money(3000)), findsOneWidget);
    expect(find.text(trips(30)), findsOneWidget);
  });

  testWidgets('lists the transactions, and says so when there are none',
      (WidgetTester tester) async {
    final ProviderContainer withRows = containerUnderTest(
      transactions: <WalletTransaction>[
        WalletTransaction(
          id: 'tx-1',
          type: WalletTransactionType.tripEarning,
          amount: 120,
          createdAt: DateTime(2026, 1, 2),
          note: 'أرباح رحلة',
        ),
      ],
    );
    await pump(tester, withRows);
    expect(find.byKey(const ValueKey<String>('captain-earnings-tx-tx-1')), findsOneWidget);

    final ProviderContainer empty = containerUnderTest();
    await pump(tester, empty);
    expect(find.text(testL10n.t('captain_earnings_empty')), findsOneWidget);
  });
}
