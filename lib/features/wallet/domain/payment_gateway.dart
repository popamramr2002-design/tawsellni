import '../../../core/config/app_config.dart';

enum PaymentMethod { cash, wallet, card }

extension PaymentMethodX on PaymentMethod {
  String get label => switch (this) {
        PaymentMethod.cash => 'كاش',
        PaymentMethod.wallet => 'المحفظة',
        PaymentMethod.card => 'بطاقة بنكية',
      };

  String get description => switch (this) {
        PaymentMethod.cash => 'ادفع نقدًا للكابتن بعد التسليم',
        PaymentMethod.wallet => 'يُخصم من رصيد محفظتك',
        PaymentMethod.card => 'عبر بوابة دفع مصرية آمنة',
      };

  /// The catalog codes that all mean "a bank card".
  ///
  /// The picker offers them as three separate rows (فيزا / ماستركارد / ميزة)
  /// because that is how a rider thinks about them, but they are one method to
  /// settle, and they are the ones `card_payments_enabled` switches.
  static const Set<String> cardCodes = <String>{
    'card',
    'visa',
    'mastercard',
    'meeza',
  };

  /// Reads the value stored on the request/draft back into the enum.
  ///
  /// Every card code becomes [PaymentMethod.card]; anything unknown stays cash,
  /// which is the app's default and the only method that always settles.
  static PaymentMethod fromName(String? name) {
    final String code = (name ?? '').trim().toLowerCase();
    if (code == 'wallet') return PaymentMethod.wallet;
    if (cardCodes.contains(code)) return PaymentMethod.card;
    return PaymentMethod.cash;
  }
}

class PaymentResult {
  const PaymentResult({required this.success, this.reference, this.message});

  final bool success;
  final String? reference;
  final String? message;
}

/// Every payment provider is plugged in behind this interface, so switching from
/// cash/wallet to Paymob or Fawry never touches checkout code.
abstract class PaymentGateway {
  String get providerName;
  bool get isAvailable;
  Future<PaymentResult> charge({
    required double amount,
    required String reference,
    PaymentMethod method = PaymentMethod.cash,
    double walletBalance = 0,
  });
}

/// Default gateway: cash on delivery plus the in-app wallet. No SDK, no secrets.
class CashWalletGateway implements PaymentGateway {
  const CashWalletGateway();

  @override
  String get providerName => 'cash_wallet';

  @override
  bool get isAvailable => true;

  @override
  Future<PaymentResult> charge({
    required double amount,
    required String reference,
    PaymentMethod method = PaymentMethod.cash,
    double walletBalance = 0,
  }) async {
    if (amount <= 0) return const PaymentResult(success: false, message: 'المبلغ غير صحيح');
    switch (method) {
      case PaymentMethod.cash:
        return PaymentResult(success: true, reference: 'cash-$reference');
      case PaymentMethod.wallet:
        if (walletBalance < amount) {
          return const PaymentResult(success: false, message: 'رصيد المحفظة غير كافٍ');
        }
        return PaymentResult(success: true, reference: 'wallet-$reference');
      case PaymentMethod.card:
        return const PaymentResult(success: false, message: 'الدفع بالبطاقة غير مفعّل');
    }
  }
}

/// Paymob / Fawry integration point.
///
/// The gateway requires a server-side payment intention (API key + integration id live
/// only in Supabase secrets). Until `PAYMOB_INTENT_FUNCTION` is configured this gateway
/// reports itself unavailable and checkout falls back to cash, exactly as the spec allows.
class PaymobGateway implements PaymentGateway {
  const PaymobGateway({this.functionName = 'paymob-intent'});

  final String functionName;

  @override
  String get providerName => 'paymob';

  @override
  bool get isAvailable => AppConfig.hasSupabase;

  @override
  Future<PaymentResult> charge({
    required double amount,
    required String reference,
    PaymentMethod method = PaymentMethod.cash,
    double walletBalance = 0,
  }) async {
    if (!isAvailable) {
      return const PaymentResult(
        success: false,
        message: 'بوابة الدفع غير مفعّلة على هذا المشروع بعد',
      );
    }
    // Resolution of the payment key is intentionally left to the Edge Function:
    // the mobile client must never hold Paymob/Fawry credentials.
    return const PaymentResult(
      success: false,
      message: 'أكمل إعداد بوابة الدفع من لوحة التحكم',
    );
  }
}
