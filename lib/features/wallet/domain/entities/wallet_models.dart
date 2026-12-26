import '../../../../core/utils/json_utils.dart';

enum WalletTransactionType { topup, withdraw, tripEarning, commission, refund, adjustment }

extension WalletTransactionTypeX on WalletTransactionType {
  String get label => switch (this) {
        WalletTransactionType.topup => 'إيداع',
        WalletTransactionType.withdraw => 'سحب',
        WalletTransactionType.tripEarning => 'أرباح رحلة',
        WalletTransactionType.commission => 'عمولة المنصة',
        WalletTransactionType.refund => 'استرداد',
        WalletTransactionType.adjustment => 'تسوية',
      };

  String get apiValue => switch (this) {
        WalletTransactionType.topup => 'topup',
        WalletTransactionType.withdraw => 'withdraw',
        WalletTransactionType.tripEarning => 'trip_earning',
        WalletTransactionType.commission => 'commission',
        WalletTransactionType.refund => 'refund',
        WalletTransactionType.adjustment => 'adjustment',
      };
}

class WalletTransaction {
  const WalletTransaction({
    required this.id,
    required this.type,
    required this.amount,
    required this.createdAt,
    this.status = 'completed',
    this.note,
    this.userId,
    this.distanceKm,
  });

  final String id;
  final WalletTransactionType type;
  final double amount;
  final DateTime createdAt;
  final String status;
  final String? note;

  /// Owner of the transaction; null on legacy/demo rows that belong to the
  /// signed-in account.
  final String? userId;

  /// Distance of the trip behind an earning row, used by the km report.
  final double? distanceKm;

  bool get isCredit => amount >= 0;

  factory WalletTransaction.fromMap(Map<String, dynamic> map) => WalletTransaction(
        id: Json.str(map['id']),
        type: WalletTransactionType.values.firstWhere(
          (WalletTransactionType t) => t.apiValue == Json.str(map['type']),
          orElse: () => WalletTransactionType.adjustment,
        ),
        amount: Json.dbl(map['amount']),
        createdAt: Json.date(map['created_at']),
        status: Json.str(map['status'], 'completed'),
        note: Json.strOrNull(map['note']),
        userId: Json.strOrNull(map['user_id']),
        distanceKm: map['distance_km'] == null ? null : Json.dbl(map['distance_km']),
      );
}

class WalletSummary {
  const WalletSummary({
    required this.balance,
    this.currency = 'EGP',
    this.monthEarnings = 0,
    this.monthCommission = 0,
    this.monthTrips = 0,
    this.pendingWithdrawals = 0,
  });

  final double balance;
  final String currency;
  final double monthEarnings;
  final double monthCommission;
  final int monthTrips;

  /// Money the user has already asked to withdraw and an admin has not approved
  /// yet. The balance is debited only on approval, so without this the screen
  /// called the gross figure "available" and a second request could be made
  /// against money already requested.
  final double pendingWithdrawals;

  /// What the user can actually ask for right now.
  ///
  /// It is the arithmetic, not a floor: a wallet that owes money has a negative
  /// balance, and clamping it to zero put «المتاح 0.00» beside «الإجمالي
  /// -24.80» on the same card with nothing to explain the gap. The two numbers
  /// now reconcile, and a negative available still refuses every withdrawal,
  /// because no amount he can ask for is less than a negative number.
  double get available => balance - pendingWithdrawals;

  double get monthNet => monthEarnings - monthCommission;

  static const WalletSummary empty = WalletSummary(balance: 0);
}

class MonthlyReport {
  const MonthlyReport({
    required this.trips,
    required this.gross,
    required this.commission,
    required this.net,
    required this.month,
  });

  final int trips;
  final double gross;
  final double commission;
  final double net;
  final DateTime month;
}

/// One day inside a wallet report.
class WalletReportDay {
  const WalletReportDay({
    required this.day,
    this.trips = 0,
    this.distanceKm = 0,
    this.gross = 0,
    this.commission = 0,
    this.topUps = 0,
    this.withdrawals = 0,
  });

  final DateTime day;
  final int trips;
  final double distanceKm;
  final double gross;
  final double commission;
  final double topUps;
  final double withdrawals;

  double get net => gross - commission + topUps - withdrawals;
  double get avgPerKm => distanceKm > 0 ? gross / distanceKm : 0;

  /// Merges another slice of the same day (earnings + deposits, for example).
  WalletReportDay merge({
    int trips = 0,
    double distanceKm = 0,
    double gross = 0,
    double commission = 0,
    double topUps = 0,
    double withdrawals = 0,
  }) =>
      WalletReportDay(
        day: day,
        trips: this.trips + trips,
        distanceKm: this.distanceKm + distanceKm,
        gross: this.gross + gross,
        commission: this.commission + commission,
        topUps: this.topUps + topUps,
        withdrawals: this.withdrawals + withdrawals,
      );
}

/// Daily / monthly wallet report: trips, kilometres, average price per km and
/// every money movement in the period.
class WalletReport {
  const WalletReport({
    required this.from,
    required this.to,
    required this.days,
  });

  final DateTime from;
  final DateTime to;
  final List<WalletReportDay> days;

  int get trips => days.fold<int>(0, (int sum, WalletReportDay d) => sum + d.trips);
  double get distanceKm => days.fold<double>(0, (double sum, WalletReportDay d) => sum + d.distanceKm);
  double get gross => days.fold<double>(0, (double sum, WalletReportDay d) => sum + d.gross);
  double get commission => days.fold<double>(0, (double sum, WalletReportDay d) => sum + d.commission);
  double get topUps => days.fold<double>(0, (double sum, WalletReportDay d) => sum + d.topUps);
  double get withdrawals =>
      days.fold<double>(0, (double sum, WalletReportDay d) => sum + d.withdrawals);
  double get net => gross - commission + topUps - withdrawals;
  double get avgPerKm => distanceKm > 0 ? gross / distanceKm : 0;

  bool get isEmpty => days.isEmpty;

  static WalletReport empty(DateTime from, DateTime to) =>
      WalletReport(from: from, to: to, days: const <WalletReportDay>[]);
}

/// What a captain is carrying in cash, read from
/// `captain_can_take_cash_order` with nothing due — the same function the
/// accept screen gates on, so the two screens cannot disagree.
///
/// It is not part of [WalletSummary] on purpose: the balance is a debt and this
/// is money in his hand. One number cannot answer both questions, and adding
/// them would tell him he has money he does not have.
class CashPosition {
  const CashPosition({
    required this.inHand,
    this.committed = 0,
    this.cap,
    this.settleNowAt,
    this.blocked = false,
  });

  /// `wallets.cash_in_hand`: collected from customers and not handed over yet.
  final double inHand;

  /// Cash already promised on orders he accepted and has not collected. It is
  /// the reason a captain near the cap cannot keep accepting small orders, so
  /// the card says it instead of showing one number that reads like a debt
  /// twice.
  final double committed;

  /// `app_settings.captain_cash_in_hand_cap`.
  final double? cap;

  /// Half the cap: at or above this he must settle before taking more cash.
  final double? settleNowAt;

  /// The gate refuses another cash order right now.
  final bool blocked;
}

/// A customer's money in and money out, summed by the server.
///
/// `wallet_report` cannot answer this: it folds a spend (`adjustment < 0`) into
/// its withdrawals column, so a customer's groceries and his withdrawal
/// requests arrive as one number.
class CustomerTotals {
  const CustomerTotals({required this.toppedUp, required this.spent});

  /// Every top-up that moved his balance.
  final double toppedUp;

  /// Every debit: rides, groceries, kitchen orders.
  final double spent;
}
