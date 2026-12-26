import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import 'package:uuid/uuid.dart';

import '../../../core/demo/demo_store.dart';
import '../../../core/services/image_compressor.dart' as compressor;
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/json_utils.dart';
import '../../../core/settings/app_settings.dart';
import '../domain/entities/manual_payment.dart';
import '../domain/entities/wallet_models.dart';
import '../../../core/format/numbers.dart';

/// Wallet, manual cash-wallet payments (deposit / withdraw) and reports.
///
/// Money never moves on the device in production: the screenshot goes to the
/// `payment-proofs` bucket, the request row is created as `pending`, and only the
/// admin review RPC changes the balance.
class WalletRepository {
  WalletRepository({
    required sb.SupabaseClient? client,
    required bool demo,
    required String? userId,
  })  : _client = client,
        _demo = demo,
        _userId = userId;

  final sb.SupabaseClient? _client;
  final bool _demo;
  final String? _userId;

  /// Explicit column lists (DEBT-042) — shared const per table.
  static const String _walletColumns = 'balance';
  static const String _transactionColumns =
      'id, user_id, type, amount, status, note, created_at';
  static const String _topUpColumns =
      'id, user_id, provider, amount, sender_number, proof_url, status, review_note, reviewed_at, created_at';
  static const String _withdrawalColumns =
      'id, user_id, provider, account_number, amount, status, review_note, reviewed_at, created_at';

  String get _uid => _userId ?? '';

  /// How many transactions the wallet screen loads and how many its heading
  /// says it shows. One value: the sentence reads the same number the query
  /// uses, so the two cannot drift apart.
  static const int transactionLimit = 200;

  Future<WalletSummary> summary() async {
    if (_demo) {
      final DateTime now = DateTime.now();
      final WalletReport report = DemoStore.instance.reportFor(
        _uid,
        DateTime(now.year, now.month),
        now,
      );
      return WalletSummary(
        balance: DemoStore.instance.balanceFor(_uid),
        monthEarnings: report.gross,
        monthCommission: report.commission,
        monthTrips: report.trips,
      );
    }
    try {
      final sb.SupabaseClient client = _client!;
      final Map<String, dynamic>? wallet = await client
          .from('wallets')
          .select(_walletColumns)
          .eq('user_id', _uid)
          .maybeSingle();
      final List<dynamic> report = await client.rpc(
        'monthly_report',
        params: <String, dynamic>{'p_user': _uid},
      ) as List<dynamic>;
      final Map<String, dynamic> first =
          report.isEmpty ? const <String, dynamic>{} : Json.map(report.first);
      final List<dynamic> pending = await client
          .from('withdrawal_requests')
          .select('amount')
          .eq('user_id', _uid)
          .eq('status', 'pending');
      double pendingTotal = 0;
      for (final dynamic row in pending) {
        pendingTotal += Json.dbl(Json.map(row)['amount']);
      }
      return WalletSummary(
        balance: Json.dbl(wallet?['balance']),
        pendingWithdrawals: pendingTotal,
        monthEarnings: Json.dbl(first['gross']),
        monthCommission: Json.dbl(first['commission']),
        monthTrips: Json.integer(first['trips']),
      );
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل المحفظة.');
    }
  }

  Future<List<WalletTransaction>> transactions() async {
    if (_demo) {
      return DemoStore.instance.transactions
          .where((WalletTransaction t) => t.userId == null || t.userId == _uid)
          .toList(growable: false);
    }
    try {
      final List<dynamic> rows = await _client!
          .from('transactions')
          .select(_transactionColumns)
          .eq('user_id', _uid)
          .order('created_at', ascending: false)
          .limit(transactionLimit);
      return rows.map((dynamic row) => WalletTransaction.fromMap(Json.map(row))).toList();
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل الحركات المالية.');
    }
  }

  /// The transfer numbers from the `payments` row and the withdrawal minimum
  /// from `app_settings.min_withdrawal` — the two rows the panel owns. The
  /// payments row no longer carries a `min_withdrawal` of its own.
  ///
  /// Throws instead of returning a substitute: the panel's enabled methods, its
  /// minimums and its transfer numbers are facts only this read can supply.
  Future<PaymentSettings> settings() async {
    if (_demo) return DemoStore.instance.paymentSettings;
    try {
      final Map<String, dynamic>? row = await _client!
          .from('app_settings')
          .select('value')
          .eq('key', 'payments')
          .maybeSingle();
      final Map<String, dynamic>? withdrawal = await _client
          .from('app_settings')
          .select('value')
          .eq('key', 'min_withdrawal')
          .maybeSingle();
      return PaymentSettings.fromJson(
        Json.map(row?['value']),
        minWithdrawal: Json.dbl(withdrawal?['value'], AppSettings.defaults.minWithdrawal),
      );
    } catch (error, stack) {
      // This used to return `const PaymentSettings()`: the built-in three
      // methods, the 50/200 minimums and an empty transfer number then stood in
      // for the panel's real configuration. `submitTopUp` and `submitWithdrawal`
      // decide from that object, so a failed read told the person their transfer
      // number was never registered, or that a method is switched off, when in
      // fact the read had failed. Say what failed; do not invent the settings.
      throw AppException.from(error, stack: stack, operation: 'payment_settings_read');
    }
  }

  Future<PayoutDetails?> payoutDetails() async {
    if (_demo) return DemoStore.instance.payoutFor(_uid);
    try {
      final Map<String, dynamic>? row = await _client!
          .from('users')
          .select('payout_method, payout_number')
          .eq('id', _uid)
          .maybeSingle();
      if (row == null || Json.strOrNull(row['payout_number']) == null) return null;
      return PayoutDetails.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل بيانات المحفظة.');
    }
  }

  Future<void> savePayoutDetails(PayoutDetails details) async {
    final String? error = PayoutDetails.validate(details.provider, details.number);
    if (error != null) throw AppException(error);
    if (_demo) {
      DemoStore.instance.savePayout(_uid, details);
      return;
    }
    try {
      await _client!
          .from('users')
          .update(details.toMap())
          .eq('id', _uid);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر حفظ رقم المحفظة.');
    }
  }

  Future<List<TopUpRequest>> topUps() async {
    if (_demo) return DemoStore.instance.topUpsFor(_uid);
    try {
      final List<dynamic> rows = await _client!
          .from('topup_requests')
          .select(_topUpColumns)
          .eq('user_id', _uid)
          .order('created_at', ascending: false)
          .limit(50);
      return rows.map((dynamic row) => TopUpRequest.fromMap(Json.map(row))).toList();
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل طلبات الإيداع.');
    }
  }

  Future<List<WithdrawalRequest>> withdrawals() async {
    if (_demo) return DemoStore.instance.withdrawalsFor(_uid);
    try {
      final List<dynamic> rows = await _client!
          .from('withdrawal_requests')
          .select(_withdrawalColumns)
          .eq('user_id', _uid)
          .order('created_at', ascending: false)
          .limit(50);
      return rows.map((dynamic row) => WithdrawalRequest.fromMap(Json.map(row))).toList();
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل طلبات السحب.');
    }
  }

  /// Uploads the transfer screenshot (when connected) then records a pending
  /// deposit. Nothing is credited until an admin approves it.
  Future<TopUpRequest> submitTopUp({
    required CashProvider provider,
    required double amount,
    required String senderNumber,
    required Uint8List proofBytes,
    String extension = 'webp',
  }) async {
    final PaymentSettings settings = await this.settings();
    if (!settings.isEnabled(provider)) {
      throw AppException('${provider.label} غير مفعّل حاليًا. اختر طريقة أخرى.');
    }
    if (!settings.hasTransferTarget(provider)) {
      throw AppException(
        'رقم التحويل لـ${provider.label} مش متسجّل عند الإدارة بعد — تواصل مع الدعم.',
      );
    }
    if (amount < settings.minTopUp) {
      throw AppException('الحد الأدنى للإيداع ${settings.minTopUp.fmt(0)} ج.م.');
    }
    final String? numberError = PayoutDetails.validate(provider, senderNumber);
    if (numberError != null) throw AppException(numberError);
    if (proofBytes.isEmpty) throw const AppException('', code: 'wallet_attach_proof');

    if (_demo) {
      return DemoStore.instance.submitTopUp(
        userId: _uid,
        userName: DemoStore.instance.sessionUser?.name ?? 'مستخدم',
        provider: provider,
        amount: amount,
        senderNumber: senderNumber,
        proofUrl: 'demo/proof-${DateTime.now().millisecondsSinceEpoch}.$extension',
      );
    }

    try {
      final String path = '$_uid/${const Uuid().v4()}.$extension';
      await _client!.storage.from('payment-proofs').uploadBinary(
            path,
            proofBytes,
            fileOptions: sb.FileOptions(upsert: false, contentType: compressor.mimeTypeForExtension(extension)),
          );
      final Map<String, dynamic> row = await _client
          .from('topup_requests')
          .insert(<String, dynamic>{
            'user_id': _uid,
            'provider': provider.key,
            'amount': amount,
            'sender_number': senderNumber,
            'proof_url': path,
          })
          .select(_topUpColumns)
          .single();
      return TopUpRequest.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إرسال طلب الإيداع.');
    }
  }

  Future<WithdrawalRequest> submitWithdrawal({
    required CashProvider provider,
    required String accountNumber,
    required double amount,
  }) async {
    final PaymentSettings settings = await this.settings();
    if (!settings.isEnabled(provider)) {
      throw AppException('${provider.label} غير مفعّل حاليًا.');
    }
    if (amount < settings.minWithdrawal) {
      throw AppException('الحد الأدنى للسحب ${settings.minWithdrawal.fmt(0)} ج.م.');
    }
    final String? numberError = PayoutDetails.validate(provider, accountNumber);
    if (numberError != null) throw AppException(numberError);
    final WalletSummary current = await summary();
    if (amount > current.balance) throw const AppException('الرصيد غير كافٍ لهذا السحب.');

    if (_demo) {
      return DemoStore.instance.requestWithdrawal(
        userId: _uid,
        userName: DemoStore.instance.sessionUser?.name ?? 'مستخدم',
        provider: provider,
        accountNumber: accountNumber,
        amount: amount,
      );
    }
    try {
      final Map<String, dynamic> row = await _client!
          .from('withdrawal_requests')
          .insert(<String, dynamic>{
            'user_id': _uid,
            'provider': provider.key,
            'account_number': accountNumber,
            'amount': amount,
          })
          .select(_withdrawalColumns)
          .single();
      return WithdrawalRequest.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إرسال طلب السحب.');
    }
  }

  Future<WalletReport> report({required DateTime from, required DateTime to}) async {
    if (_demo) return DemoStore.instance.reportFor(_uid, from, to);
    try {
      final List<dynamic> rows = await _client!.rpc(
        'wallet_report',
        params: <String, dynamic>{
          'p_user': _uid,
          'p_from': from.toIso8601String(),
          'p_to': to.toIso8601String(),
        },
      ) as List<dynamic>;
      final List<WalletReportDay> days = rows.map((dynamic raw) {
        final Map<String, dynamic> row = Json.map(raw);
        return WalletReportDay(
          day: Json.date(row['day']),
          trips: Json.integer(row['trips']),
          distanceKm: Json.dbl(row['distance_km']),
          gross: Json.dbl(row['gross']),
          commission: Json.dbl(row['commission']),
          topUps: Json.dbl(row['top_ups']),
          withdrawals: Json.dbl(row['withdrawals']),
        );
      }).toList();
      return WalletReport(from: from, to: to, days: days);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل التقرير.');
    }
  }

  /// The captain's cash in hand, from the function the accept screen gates on.
  ///
  /// `p_due = 0` asks the gate nothing about a particular order, so it answers
  /// with the position alone: what he holds, what he has already committed on
  /// orders he accepted, the cap, and the line he has to settle at. Anything
  /// computed here instead would be a second arithmetic that can drift from the
  /// one that refuses an accept.
  Future<CashPosition> cashPosition() async {
    if (_demo) {
      return const CashPosition(
        inHand: 450,
        committed: 120,
        cap: 2000,
        settleNowAt: 1000,
      );
    }
    try {
      final dynamic raw = await _client!.rpc(
        'captain_can_take_cash_order',
        params: <String, dynamic>{'p_captain': _uid, 'p_due': 0},
      );
      final Map<String, dynamic> row = Json.map(raw);
      return CashPosition(
        inHand: Json.dbl(row['cash_in_hand']),
        committed: Json.dbl(row['committed']),
        cap: row['cap'] == null ? null : Json.dbl(row['cap']),
        settleNowAt:
            row['settle_now_at'] == null ? null : Json.dbl(row['settle_now_at']),
        blocked: row['ok'] == false,
      );
    } catch (error) {
      // A refusal is still a position and comes back as data; a throw here is
      // the function or the column being absent, which the card says out loud
      // rather than printing 0 on a captain's phone.
      // No message here on purpose: the card owns the sentence a person reads,
      // and a second Arabic string in a data file is a second place for it to
      // drift.
      throw AppException.backend(error);
    }
  }

  /// Money in from the customer and money out, summed by the server.
  ///
  /// Two aggregates rather than one, because they answer two questions: top-ups
  /// that moved his balance, and debits — a ride, a grocery order, a kitchen
  /// order all land as `adjustment` with a negative amount.
  Future<CustomerTotals> customerTotals() async {
    if (_demo) return const CustomerTotals(toppedUp: 1200, spent: 735);
    try {
      final sb.SupabaseClient client = _client!;
      // `select('amount.sum()')` was the obvious call, and it is the one that
      // broke: this project's PostgREST answers
      // `PGRST123 - Use of aggregate functions is not allowed` with HTTP 400
      // (verified against production), so the summary card printed
      // «مش قادرين نحسب الشحن والمصروف دلوقتي» on every signed-in rider's
      // wallet, not only on one with no history. Two plain reads and one
      // addition in Dart answer the same question without depending on a
      // server setting this repo does not own.
      final List<dynamic> inRows = await client
          .from('transactions')
          .select('amount')
          .eq('user_id', _uid)
          .eq('type', 'topup')
          .eq('affects_balance', true);
      final List<dynamic> outRows = await client
          .from('transactions')
          .select('amount')
          .eq('user_id', _uid)
          .eq('type', 'adjustment')
          .lt('amount', 0);
      return CustomerTotals(
        toppedUp: _sum(inRows),
        spent: _sum(outRows).abs(),
      );
    } catch (error) {
      throw AppException.backend(error);
    }
  }

  /// Adds the `amount` column of the rows a plain select returned.
  static double _sum(List<dynamic> rows) {
    double total = 0;
    for (final dynamic raw in rows) {
      total += Json.dbl(Json.map(raw)['amount']);
    }
    return total;
  }
}
