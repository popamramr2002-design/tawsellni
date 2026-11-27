import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/wallet/domain/entities/manual_payment.dart';
import 'package:tawsellni/features/news/domain/entities/news_models.dart';
import 'package:tawsellni/features/wallet/domain/entities/wallet_models.dart';

void main() {
  final DemoStore store = DemoStore.instance;

  group('PayoutDetails', () {
    test('accepts a matching network prefix', () {
      expect(PayoutDetails.validate(CashProvider.vodafoneCash, '01012345678'), isNull);
      expect(PayoutDetails.validate(CashProvider.etisalatCash, '01112345678'), isNull);
    });

    test('accepts an InstaPay address or mobile number', () {
      expect(PayoutDetails.validate(CashProvider.instaPay, 'name@instapay'), isNull);
      expect(PayoutDetails.validate(CashProvider.instaPay, '01212345678'), isNull);
      expect(PayoutDetails.validate(CashProvider.instaPay, 'name'), isNotNull);
      expect(PayoutDetails.validate(CashProvider.instaPay, '010123'), isNotNull);
    });

    test('rejects a number from another network', () {
      expect(PayoutDetails.validate(CashProvider.etisalatCash, '01012345678'), contains('011'));
      expect(PayoutDetails.validate(CashProvider.vodafoneCash, '010123'), isNotNull);
    });

    test('saves and reads the reward wallet per user', () {
      store.savePayout(
        DemoStore.riderId,
        const PayoutDetails(provider: CashProvider.etisalatCash, number: '01198765432'),
      );
      final PayoutDetails? saved = store.payoutFor(DemoStore.riderId);
      expect(saved?.provider, CashProvider.etisalatCash);
      expect(saved?.number, '01198765432');
    });
  });

  group('manual deposit review', () {
    test('approved top-up credits the wallet exactly once', () {
      final double before = store.riderWalletBalance;
      final TopUpRequest request = store.submitTopUp(
        userId: DemoStore.riderId,
        userName: 'أحمد محمود',
        provider: CashProvider.vodafoneCash,
        amount: 120,
        senderNumber: '01012345678',
        proofUrl: 'demo/proof-test.jpg',
      );
      expect(request.status, PaymentRequestStatus.pending);
      expect(store.riderWalletBalance, before);

      store.approveTopUp(request.id);
      expect(store.riderWalletBalance, before + 120);
      expect(
        store.transactions.any(
          (WalletTransaction tx) =>
              tx.type == WalletTransactionType.topup && tx.amount == 120 && tx.userId == DemoStore.riderId,
        ),
        isTrue,
      );

      // A second review must not double-credit.
      store.approveTopUp(request.id);
      expect(store.riderWalletBalance, before + 120);
    });

    test('rejected top-up never moves money', () {
      final double before = store.riderWalletBalance;
      final TopUpRequest request = store.submitTopUp(
        userId: DemoStore.riderId,
        userName: 'أحمد محمود',
        provider: CashProvider.etisalatCash,
        amount: 80,
        senderNumber: '01112345678',
        proofUrl: 'demo/proof-reject.jpg',
      );
      store.rejectTopUp(request.id, note: 'الصورة غير واضحة');
      expect(store.riderWalletBalance, before);
      final TopUpRequest stored = store.topUps.firstWhere((TopUpRequest r) => r.id == request.id);
      expect(stored.status, PaymentRequestStatus.rejected);
      expect(stored.reviewNote, 'الصورة غير واضحة');
    });

    test('approved withdrawal debits the wallet and records the movement', () {
      final double before = store.walletBalance;
      final WithdrawalRequest request = store.requestWithdrawal(
        userId: DemoStore.captainId,
        userName: 'كريم عبد التواب',
        provider: CashProvider.vodafoneCash,
        accountNumber: '01098765432',
        amount: 100,
      );
      store.approveWithdrawal(request.id);
      expect(store.walletBalance, before - 100);
      expect(
        store.transactions.any(
          (WalletTransaction tx) =>
              tx.type == WalletTransactionType.withdraw &&
              tx.amount == -100 &&
              tx.userId == DemoStore.captainId,
        ),
        isTrue,
      );
    });

    test('a withdrawal above the balance is never approved', () {
      final double before = store.walletBalance;
      final WithdrawalRequest request = store.requestWithdrawal(
        userId: DemoStore.captainId,
        userName: 'كريم عبد التواب',
        provider: CashProvider.vodafoneCash,
        accountNumber: '01098765432',
        amount: before + 500,
      );
      store.approveWithdrawal(request.id);
      expect(store.walletBalance, before);
      expect(
        store.withdrawals.firstWhere((WithdrawalRequest r) => r.id == request.id).status,
        PaymentRequestStatus.pending,
      );
    });
  });

  group('wallet reports', () {
    test('captain month report counts trips, kilometres and average price', () {
      final DateTime now = DateTime.now();
      final WalletReport report = store.reportFor(
        DemoStore.captainId,
        DateTime(now.year, now.month - 2, 1),
        now,
      );
      expect(report.trips, greaterThan(0));
      expect(report.distanceKm, greaterThan(0));
      expect(report.gross, greaterThan(0));
      expect(report.commission, greaterThan(0));
      expect(report.avgPerKm, closeTo(report.gross / report.distanceKm, 0.0001));
      expect(report.days.length, greaterThan(0));
    });

    test('deposits and withdrawals show in the rider report', () {
      final DateTime now = DateTime.now();
      final WalletReport report = store.reportFor(
        DemoStore.riderId,
        DateTime(now.year, now.month - 1, 1),
        now,
      );
      expect(report.topUps, greaterThan(0));
      expect(report.withdrawals, greaterThan(0));
    });

    test('an old period has no rows', () {
      final WalletReport empty = store.reportFor(
        DemoStore.captainId,
        DateTime(2020, 1, 1),
        DateTime(2020, 1, 31),
      );
      expect(empty.isEmpty, isTrue);
      expect(empty.avgPerKm, 0);
    });
  });

  group('news feed', () {
    test('pinned posts come first and likes toggle', () {
      final List<NewsPost> feed = store.newsFeedFor(DemoStore.riderId);
      expect(feed, isNotEmpty);
      expect(feed.first.pinned, isTrue);
      final NewsPost before = feed.first;
      store.toggleNewsLike(before.id, DemoStore.riderId);
      final NewsPost liked = store.newsFeedFor(DemoStore.riderId).first;
      expect(liked.likedByMe, isTrue);
      expect(liked.likes, before.likes + 1);
      store.toggleNewsLike(before.id, DemoStore.riderId);
      final NewsPost unliked = store.newsFeedFor(DemoStore.riderId).first;
      expect(unliked.likedByMe, isFalse);
      expect(unliked.likes, before.likes);
    });

    test('captains can comment and the count grows', () {
      final int before = store.newsComments['news-2']?.length ?? 0;
      store.addNewsComment(
        postId: 'news-2',
        userId: DemoStore.captainId,
        authorName: 'كريم عبد التواب',
        authorRole: 'captain',
        body: 'المكافأة وصلت، شكرًا.',
      );
      expect(store.newsComments['news-2']?.length, before + 1);
      final NewsPost post = store.newsFeedFor(DemoStore.captainId)
          .firstWhere((NewsPost p) => p.id == 'news-2');
      expect(post.commentsCount, before + 1);
    });
  });
}
