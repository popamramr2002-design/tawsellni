import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../config/environment.dart';
import '../demo/demo_store.dart';

import '../../features/auth/presentation/providers/auth_controller.dart';
import '../../features/captain/data/captain_repository.dart';
import '../../features/docs/data/documents_repository.dart';
import '../../features/market/data/market_repository.dart';
import '../../features/news/data/news_repository.dart';
import '../../features/news/domain/entities/news_models.dart';
import '../../features/rider_orders/data/orders_repository.dart';
import '../../features/support/data/support_repository.dart';
import '../../features/wallet/domain/entities/manual_payment.dart';
import '../../features/wallet/domain/entities/wallet_models.dart';
import '../../features/wallet/domain/payment_gateway.dart';
import '../../features/wallet/data/wallet_repository.dart';
import '../network/supabase_providers.dart';

/// Repository wiring. Each repository receives the signed-in user and transparently
/// falls back to the in-memory demo backend when no Supabase project is configured.
final Provider<OrdersRepository> ordersRepositoryProvider = Provider<OrdersRepository>((ref) {
  return OrdersRepository(
    client: ref.watch(supabaseClientProvider),
    demo: ref.watch(demoModeProvider),
    userId: ref.watch(currentUserProvider)?.id,
  );
});

final Provider<CaptainRepository> captainRepositoryProvider = Provider<CaptainRepository>((ref) {
  final String? userId = ref.watch(currentUserProvider)?.id;
  final bool demo = !EnvironmentConfig.useBackend ||
      AppConfig.demoMode ||
      ref.watch(supabaseClientProvider) == null ||
      userId == null;
  return CaptainRepository(
    client: ref.watch(supabaseClientProvider),
    demo: demo,
    userId: userId,
  );
});

final Provider<MarketRepository> marketRepositoryProvider = Provider<MarketRepository>((ref) {
  return MarketRepository(
    client: ref.watch(supabaseClientProvider),
    demo: ref.watch(demoModeProvider),
    userId: ref.watch(currentUserProvider)?.id,
  );
});

final Provider<DocumentsRepository> documentsRepositoryProvider = Provider<DocumentsRepository>((ref) {
  return DocumentsRepository(
    client: ref.watch(supabaseClientProvider),
    demo: ref.watch(demoModeProvider),
    userId: ref.watch(currentUserProvider)?.id,
  );
});

final Provider<WalletRepository> walletRepositoryProvider = Provider<WalletRepository>((ref) {
  return WalletRepository(
    client: ref.watch(supabaseClientProvider),
    demo: ref.watch(demoModeProvider),
    userId: ref.watch(currentUserProvider)?.id,
  );
});

final Provider<SupportRepository> supportRepositoryProvider = Provider<SupportRepository>((ref) {
  return SupportRepository(
    client: ref.watch(supabaseClientProvider),
    demo: ref.watch(demoModeProvider),
    userId: ref.watch(currentUserProvider)?.id,
  );
});

final Provider<PaymentGateway> paymentGatewayProvider = Provider<PaymentGateway>((ref) {
  return const CashWalletGateway();
});

final FutureProvider<WalletSummary> walletSummaryProvider = FutureProvider<WalletSummary>((ref) {
  return ref.watch(walletRepositoryProvider).summary();
});

final FutureProvider<List<WalletTransaction>> walletTransactionsProvider =
    FutureProvider<List<WalletTransaction>>((ref) {
  return ref.watch(walletRepositoryProvider).transactions();
});

/// Wallet repository for the requested side of the app.
///
/// In demo mode a captain wallet must read the seeded captain account even when
/// the same session switched to captain mode, so the id is overridden there.
final ProviderFamily<WalletRepository, bool> walletRepositoryFamilyProvider =
    Provider.family<WalletRepository, bool>((ref, bool captain) {
  if (captain && AppConfig.demoMode) {
    return WalletRepository(
      client: ref.watch(supabaseClientProvider),
      demo: true,
      userId: DemoStore.captainId,
    );
  }
  return ref.watch(walletRepositoryProvider);
});

final FutureProviderFamily<WalletSummary, bool> walletSummaryForProvider =
    FutureProvider.family<WalletSummary, bool>(
  (ref, bool captain) => ref.watch(walletRepositoryFamilyProvider(captain)).summary(),
);

final FutureProviderFamily<List<WalletTransaction>, bool> walletTransactionsForProvider =
    FutureProvider.family<List<WalletTransaction>, bool>(
  (ref, bool captain) => ref.watch(walletRepositoryFamilyProvider(captain)).transactions(),
);

final FutureProviderFamily<List<TopUpRequest>, bool> topUpsForProvider =
    FutureProvider.family<List<TopUpRequest>, bool>(
  (ref, bool captain) => ref.watch(walletRepositoryFamilyProvider(captain)).topUps(),
);

final FutureProviderFamily<List<WithdrawalRequest>, bool> withdrawalsForProvider =
    FutureProvider.family<List<WithdrawalRequest>, bool>(
  (ref, bool captain) => ref.watch(walletRepositoryFamilyProvider(captain)).withdrawals(),
);

final FutureProviderFamily<WalletReport, bool> walletMonthReportForProvider =
    FutureProvider.family<WalletReport, bool>((ref, bool captain) {
  final DateTime now = DateTime.now();
  return ref
      .watch(walletRepositoryFamilyProvider(captain))
      .report(from: DateTime(now.year, now.month), to: now);
});

/// The captain's cash in hand. A plain provider, not a family: cash is a
/// captain's question, and a customer's screen never asks it.
final FutureProvider<CashPosition> captainCashPositionProvider =
    FutureProvider<CashPosition>(
  (ref) => ref.watch(walletRepositoryFamilyProvider(true)).cashPosition(),
);

/// A customer's money in and money out, summed on the server.
final FutureProvider<CustomerTotals> customerWalletTotalsProvider =
    FutureProvider<CustomerTotals>(
  (ref) => ref.watch(walletRepositoryFamilyProvider(false)).customerTotals(),
);

final FutureProviderFamily<PaymentSettings, bool> paymentSettingsForProvider =
    FutureProvider.family<PaymentSettings, bool>(
  (ref, bool captain) => ref.watch(walletRepositoryFamilyProvider(captain)).settings(),
);

final FutureProviderFamily<PayoutDetails?, bool> payoutDetailsForProvider =
    FutureProvider.family<PayoutDetails?, bool>(
  (ref, bool captain) => ref.watch(walletRepositoryFamilyProvider(captain)).payoutDetails(),
);

final Provider<NewsRepository> newsRepositoryProvider = Provider<NewsRepository>((ref) {
  final user = ref.watch(currentUserProvider);
  return NewsRepository(
    client: ref.watch(supabaseClientProvider),
    demo: ref.watch(demoModeProvider),
    userId: user?.id,
    userName: user?.name,
    captain: user?.isCaptain ?? false,
  );
});

final FutureProvider<List<NewsPost>> newsFeedProvider = FutureProvider<List<NewsPost>>(
  (ref) => ref.watch(newsRepositoryProvider).feed(),
);

final FutureProvider<PaymentSettings> paymentSettingsProvider =
    FutureProvider<PaymentSettings>((ref) => ref.watch(walletRepositoryProvider).settings());

final FutureProvider<PayoutDetails?> payoutDetailsProvider =
    FutureProvider<PayoutDetails?>((ref) => ref.watch(walletRepositoryProvider).payoutDetails());
