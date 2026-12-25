@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/wallet/domain/entities/manual_payment.dart';
import 'package:tawsellni/features/wallet/domain/entities/wallet_models.dart';
import 'package:tawsellni/features/wallet/presentation/wallet_screen.dart';

import 'golden_harness.dart';

/// The wallet at 390: the captain's screen and the customer's screen are two
/// layouts, not one layout with two data sources.
///
/// The negative is the point. A customer's baseline must not contain a captain's
/// commission, kilometres or price of a kilometre, and a captain's baseline must
/// carry the cash in his hand as a separate card that is never summed into the
/// balance above it.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    // Every transaction row prints its date through `Dates.full`, which asks the
    // `ar` locale for its month name. Without this the tile throws and the
    // baseline would be a picture of an error.
    await initializeDateFormatting('ar', null);
  });

  const WalletSummary summary = WalletSummary(
    balance: 1840,
    pendingWithdrawals: 200,
    monthEarnings: 3120,
    monthCommission: 468,
    monthTrips: 27,
  );

  final WalletReport month = WalletReport(
    from: DateTime(2026, 12, 1),
    to: DateTime(2026, 12, 31),
    days: <WalletReportDay>[
      WalletReportDay(
        day: DateTime(2026, 12, 1),
        trips: 27,
        distanceKm: 214.6,
        gross: 3120,
        commission: 468,
        topUps: 400,
        withdrawals: 0,
      ),
    ],
  );

  final List<WalletTransaction> captainTransactions = <WalletTransaction>[
    WalletTransaction(
      id: 't-1',
      type: WalletTransactionType.tripEarning,
      amount: 96,
      createdAt: DateTime(2026, 12, 24, 19, 12),
      note: 'أرباح رحلة',
    ),
    WalletTransaction(
      id: 't-2',
      type: WalletTransactionType.commission,
      amount: -14.4,
      createdAt: DateTime(2026, 12, 24, 19, 12),
      note: 'عمولة المنصة',
    ),
    WalletTransaction(
      id: 't-3',
      type: WalletTransactionType.topup,
      amount: 500,
      createdAt: DateTime(2026, 12, 23, 11, 4),
      note: 'إيداع فودافون كاش',
    ),
    WalletTransaction(
      id: 't-4',
      type: WalletTransactionType.withdraw,
      amount: -300,
      createdAt: DateTime(2026, 12, 22, 9, 40),
      note: 'سحب',
    ),
  ];

  /// A customer's rows are his own: money in, and money that left for a ride or
  /// a meal. A debit is stored as `adjustment`, which is why the tile needs the
  /// role to label it.
  final List<WalletTransaction> customerTransactions = <WalletTransaction>[
    WalletTransaction(
      id: 'c-1',
      type: WalletTransactionType.topup,
      amount: 500,
      createdAt: DateTime(2026, 12, 23, 11, 4),
      note: 'إيداع فودافون كاش',
    ),
    WalletTransaction(
      id: 'c-2',
      type: WalletTransactionType.adjustment,
      amount: -235,
      createdAt: DateTime(2026, 12, 24, 20, 30),
      note: 'دفع أكل بيتي',
    ),
    WalletTransaction(
      id: 'c-3',
      type: WalletTransactionType.adjustment,
      amount: -500,
      createdAt: DateTime(2026, 12, 22, 18, 12),
      note: 'دفع رحلة',
    ),
    WalletTransaction(
      id: 'c-4',
      type: WalletTransactionType.withdraw,
      amount: -300,
      createdAt: DateTime(2026, 12, 21, 9, 40),
      note: 'سحب',
    ),
  ];

  ProviderContainer container({
    required bool captain,
    CashPosition? cash,
    Object? cashError,
    CustomerTotals? totals,
  }) {
    return ProviderContainer(
      overrides: <Override>[
        signedOutProvider.overrideWithValue(false),
        walletSummaryForProvider.overrideWith(
          (Ref ref, bool c) async => summary,
        ),
        walletTransactionsForProvider.overrideWith(
          (Ref ref, bool c) async =>
              c ? captainTransactions : customerTransactions,
        ),
        walletMonthReportForProvider.overrideWith(
          (Ref ref, bool c) async => month,
        ),
        topUpsForProvider.overrideWith(
          (Ref ref, bool c) async => const <TopUpRequest>[],
        ),
        withdrawalsForProvider.overrideWith(
          (Ref ref, bool c) async => const <WithdrawalRequest>[],
        ),
        payoutDetailsForProvider.overrideWith(
          (Ref ref, bool c) async => null,
        ),
        captainCashPositionProvider.overrideWith((Ref ref) async {
          if (cashError != null) throw cashError;
          return cash ?? const CashPosition(inHand: 450);
        }),
        customerWalletTotalsProvider.overrideWith(
          (Ref ref) async =>
              totals ?? const CustomerTotals(toppedUp: 1200, spent: 735),
        ),
      ],
    );
  }

  Future<void> pump(
    WidgetTester tester,
    Widget body,
    ProviderContainer scope,
  ) async {
    await tester.pumpWidget(
      goldenApp(Scaffold(body: body), container: scope),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('captain wallet carries the cash in hand',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390);
    await pump(
      tester,
      const WalletBody(captainView: true),
      container(
        captain: true,
        cash: const CashPosition(
          inHand: 450,
          committed: 120,
          cap: 2000,
          settleNowAt: 1000,
        ),
      ),
    );

    // What the baseline is evidence for, asserted here so a layout that quietly
    // drops the card cannot still produce a matching image.
    expect(find.byKey(const ValueKey<String>('wallet-cash-in-hand')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('wallet-cash-amount')),
        findsOneWidget);
    expect(find.text('الكاش اللي في إيدك'), findsOneWidget);

    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('baselines/wallet_captain_390.png'),
    );
  });

  testWidgets('captain wallet says it cannot read the cash',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390);
    await pump(
      tester,
      const WalletBody(captainView: true),
      container(captain: true, cashError: Exception('no such function')),
    );

    // A number here would be a lie on a captain's phone: no amount, an explicit
    // sentence, and a retry.
    expect(find.byKey(const ValueKey<String>('wallet-cash-unreadable')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('wallet-cash-amount')), findsNothing);

    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('baselines/wallet_captain_cash_unreadable_390.png'),
    );
  });

  testWidgets('customer wallet has no captain row',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390);
    await pump(
      tester,
      const WalletBody(),
      container(
        captain: false,
        totals: const CustomerTotals(toppedUp: 1200, spent: 735),
      ),
    );

    expect(find.byKey(const ValueKey<String>('wallet-customer-totals')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('wallet-cash-in-hand')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('wallet-month')), findsNothing);
    expect(find.text('أرباح الشهر'), findsNothing);
    expect(find.text('عمولة الشهر'), findsNothing);
    expect(find.text('متوسط سعر الكيلومتر'), findsNothing);
    expect(find.text('أرباح'), findsNothing);

    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('baselines/wallet_customer_390.png'),
    );
  });
}
