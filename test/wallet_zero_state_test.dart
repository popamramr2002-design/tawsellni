import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/wallet/domain/entities/manual_payment.dart';
import 'package:tawsellni/features/wallet/domain/entities/wallet_models.dart';
import 'package:tawsellni/features/wallet/presentation/wallet_screen.dart';

import 'golden/golden_harness.dart';

/// A wallet with nothing in it, and a wallet with money in it.
///
/// The zero state is the one a new cook sees first and most, so it has to say
/// what will land and when rather than print 0.00 over a button that does
/// nothing. And it must not promise instant money: every withdrawal is reviewed
/// by a person.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    await initializeDateFormatting('ar', null);
  });

  Future<void> pump(WidgetTester tester, WalletSummary summary) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          signedOutProvider.overrideWithValue(false),
          walletSummaryForProvider.overrideWith((ref, bool captain) async => summary),
          walletMonthReportForProvider
              .overrideWith((ref, bool captain) async => WalletReport(
                from: DateTime(2026, 12, 1),
                to: DateTime(2026, 12, 31),
                days: const <WalletReportDay>[],
              )),
          walletTransactionsForProvider
              .overrideWith((ref, bool captain) async => const <WalletTransaction>[]),
          topUpsForProvider.overrideWith((ref, bool captain) async => const <TopUpRequest>[]),
          withdrawalsForProvider
              .overrideWith((ref, bool captain) async => const <WithdrawalRequest>[]),
          payoutDetailsForProvider.overrideWith((ref, bool captain) async => null),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const WalletScreen(),
        ),
      ),
    );
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('an empty wallet says what will land and when',
      (WidgetTester tester) async {
    await pump(tester, const WalletSummary(balance: 0));

    expect(find.byKey(const ValueKey<String>('wallet-empty-state')), findsOneWidget);
    expect(find.text('لسه مفيش فلوس في المحفظة'), findsOneWidget);
    expect(
      find.text('أي مبلغ ليك بيتضاف هنا بعد ما الطلب يتسلّم — مش قبل كده.'),
      findsOneWidget,
    );
    // The promise that must not be made: nothing here says the money arrives
    // instantly, because a person approves every request first.
    expect(find.textContaining('فورًا'), findsNothing);
    expect(find.textContaining('فورا'), findsNothing);
    expect(find.textContaining('الحال'), findsNothing);
  });

  testWidgets('a wallet with money does not show the empty state',
      (WidgetTester tester) async {
    await pump(tester, const WalletSummary(balance: 320, monthEarnings: 320));

    expect(find.byKey(const ValueKey<String>('wallet-empty-state')), findsNothing);
    expect(find.text('لسه مفيش فلوس في المحفظة'), findsNothing);
  });
}
