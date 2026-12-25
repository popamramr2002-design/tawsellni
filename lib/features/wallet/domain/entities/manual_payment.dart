import '../../../../core/utils/json_utils.dart';

/// Egyptian cash wallets used for manual top-ups, withdrawals and rewards.
///
/// The platform never talks to the wallet APIs: the user transfers the amount to
/// the number shown in the app, attaches a screenshot, and an admin reviews it
/// before any balance moves. The admin decides which of them appear in the app.
enum CashProvider { vodafoneCash, etisalatCash, instaPay }

extension CashProviderX on CashProvider {
  String get key => switch (this) {
        CashProvider.vodafoneCash => 'vodafone_cash',
        CashProvider.etisalatCash => 'etisalat_cash',
        CashProvider.instaPay => 'instapay',
      };

  String get label => switch (this) {
        CashProvider.vodafoneCash => 'فودافون كاش',
        CashProvider.etisalatCash => 'اتصالات كاش',
        CashProvider.instaPay => 'إنستا باي',
      };

  /// Egyptian mobile prefix that must match the wallet network. InstaPay has no
  /// prefix: it accepts a mobile number or an address such as `name@instapay`.
  String get prefix => switch (this) {
        CashProvider.vodafoneCash => '010',
        CashProvider.etisalatCash => '011',
        CashProvider.instaPay => '',
      };

  bool get isInstaPay => this == CashProvider.instaPay;

  /// Placeholder shown inside the wallet-number field.
  String get hint => switch (this) {
        CashProvider.instaPay => 'name@instapay أو 010xxxxxxxx',
        _ => '${prefix}xxxxxxxx',
      };

  /// Label of the field where the user enters their wallet destination.
  String get fieldLabel => switch (this) {
        CashProvider.instaPay => 'عنوان أو رقم إنستا باي',
        _ => 'رقم $label',
      };

  static CashProvider fromKey(String? value) => switch (value) {
        'etisalat_cash' => CashProvider.etisalatCash,
        'instapay' => CashProvider.instaPay,
        _ => CashProvider.vodafoneCash,
      };
}

/// The wallet number a user (rider or captain) wants rewards/refunds sent to.
class PayoutDetails {
  const PayoutDetails({required this.provider, required this.number});

  final CashProvider provider;
  final String number;

  bool get isValid => PayoutDetails.validate(provider, number) == null;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'payout_method': provider.key,
        'payout_number': number,
      };

  factory PayoutDetails.fromMap(Map<String, dynamic> map) => PayoutDetails(
        provider: CashProviderX.fromKey(Json.strOrNull(map['payout_method'])),
        number: Json.str(map['payout_number']),
      );

  /// Returns an Arabic error, or null when the number belongs to the network.
  static String? validate(CashProvider provider, String number) {
    final String value = number.replaceAll(RegExp(r'\s+'), '');
    if (value.isEmpty) return 'اكتب رقم أو عنوان المحفظة.';
    if (provider.isInstaPay) {
      if (RegExp(r'^01[0-9]{9}$').hasMatch(value)) return null;
      final bool address = RegExp(
        r'^[A-Za-z0-9._-]{3,}@instapay$',
        caseSensitive: false,
      ).hasMatch(value);
      if (address) return null;
      return 'اكتب رقم موبايل 11 رقم أو عنوان إنستا باي مثل name@instapay.';
    }
    if (value.length != 11) return 'رقم المحفظة لازم يكون 11 رقم.';
    if (!value.startsWith(provider.prefix)) {
      return 'رقم ${provider.label} لازم يبدأ بـ ${provider.prefix}.';
    }
    if (!RegExp(r'^[0-9]+$').hasMatch(value)) return 'الرقم لازم يكون أرقام فقط.';
    return null;
  }
}

/// Admin-managed transfer numbers and limits (stored in app_settings.payments).
///
/// The transfer numbers start **empty** on purpose: the app used to ship the
/// placeholders `01012345678` / `platform@instapay`, so a panel that had never
/// been saved still showed a rider a number to transfer money to. An empty value
/// now reads as "not configured" and the screen refuses the transfer instead.
///
/// `minWithdrawal` is not in this row: it is `app_settings.min_withdrawal`, the
/// structured row the settings page owns, and [WalletRepository.settings] fills
/// it from there. The payments form no longer carries a second copy.
class PaymentSettings {
  const PaymentSettings({
    this.vodafoneNumber = '',
    this.etisalatNumber = '',
    this.instaPayAddress = '',
    this.minTopUp = 50,
    this.minWithdrawal = 200,
    this.enabled = const <CashProvider>{
      CashProvider.vodafoneCash,
      CashProvider.etisalatCash,
      CashProvider.instaPay,
    },
  });

  final String vodafoneNumber;
  final String etisalatNumber;

  /// Platform InstaPay address (IPA) or mobile number that receives transfers.
  final String instaPayAddress;
  final double minTopUp;
  final double minWithdrawal;
  final Set<CashProvider> enabled;

  String numberFor(CashProvider provider) => switch (provider) {
        CashProvider.vodafoneCash => vodafoneNumber,
        CashProvider.etisalatCash => etisalatNumber,
        CashProvider.instaPay => instaPayAddress,
      };

  bool isEnabled(CashProvider provider) => enabled.contains(provider);

  /// Whether the panel saved a destination for this provider. A transfer to an
  /// empty number must never be offered.
  bool hasTransferTarget(CashProvider provider) => numberFor(provider).trim().isNotEmpty;

  /// The providers a person may actually pay through: the owner enabled them
  /// **and** there is somewhere to send the money.
  ///
  /// The second half is not decoration. A provider that is switched on with an
  /// empty number paints a card with no destination under a button, and a
  /// transfer to nothing is money sent to nobody. `hasTransferTarget` was
  /// written for this and never applied, so an unset address still reached the
  /// screen — which is exactly how the placeholder 'platform@instapay' would
  /// have kept reaching a customer after it was cleared.
  List<CashProvider> get activeProviders => CashProvider.values
      .where(isEnabled)
      .where(hasTransferTarget)
      .toList(growable: false);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vodafone_number': vodafoneNumber,
        'etisalat_number': etisalatNumber,
        'instapay_address': instaPayAddress,
        'min_topup': minTopUp,
        'min_withdrawal': minWithdrawal,
        'enabled': enabled.map((CashProvider p) => p.key).toList(),
      };

  /// [minWithdrawal] comes from `app_settings.min_withdrawal`; the value in the
  /// payments row is ignored so only one place can set it.
  factory PaymentSettings.fromJson(Map<String, dynamic> json, {double? minWithdrawal}) {
    final List<CashProvider> enabled = (json['enabled'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic value) => CashProviderX.fromKey(value?.toString()))
        .toList();
    return PaymentSettings(
      vodafoneNumber: Json.str(json['vodafone_number'], ''),
      etisalatNumber: Json.str(json['etisalat_number'], ''),
      instaPayAddress: Json.str(json['instapay_address'], ''),
      minTopUp: Json.dbl(json['min_topup'], 50),
      minWithdrawal: minWithdrawal ?? 200,
      enabled: enabled.isEmpty ? const <CashProvider>{
        CashProvider.vodafoneCash,
        CashProvider.etisalatCash,
        CashProvider.instaPay,
      } : enabled.toSet(),
    );
  }
}

enum PaymentRequestStatus { pending, approved, rejected }

extension PaymentRequestStatusX on PaymentRequestStatus {
  String get label => switch (this) {
        PaymentRequestStatus.pending => 'قيد المراجعة',
        PaymentRequestStatus.approved => 'تمت الموافقة',
        PaymentRequestStatus.rejected => 'مرفوض',
      };

  static PaymentRequestStatus fromName(String? name) => switch (name) {
        'approved' => PaymentRequestStatus.approved,
        'rejected' => PaymentRequestStatus.rejected,
        _ => PaymentRequestStatus.pending,
      };
}

/// A manual deposit: user transferred [amount] from [senderNumber] and attached
/// [proofUrl] (a storage path or a local demo reference).
class TopUpRequest {
  const TopUpRequest({
    required this.id,
    required this.userId,
    required this.userName,
    required this.provider,
    required this.amount,
    required this.senderNumber,
    required this.proofUrl,
    required this.createdAt,
    this.status = PaymentRequestStatus.pending,
    this.reviewNote,
    this.reviewedAt,
  });

  final String id;
  final String userId;
  final String userName;
  final CashProvider provider;
  final double amount;
  final String senderNumber;
  final String proofUrl;
  final DateTime createdAt;
  final PaymentRequestStatus status;
  final String? reviewNote;
  final DateTime? reviewedAt;

  TopUpRequest copyWith({
    PaymentRequestStatus? status,
    String? reviewNote,
    DateTime? reviewedAt,
  }) =>
      TopUpRequest(
        id: id,
        userId: userId,
        userName: userName,
        provider: provider,
        amount: amount,
        senderNumber: senderNumber,
        proofUrl: proofUrl,
        createdAt: createdAt,
        status: status ?? this.status,
        reviewNote: reviewNote ?? this.reviewNote,
        reviewedAt: reviewedAt ?? this.reviewedAt,
      );

  factory TopUpRequest.fromMap(Map<String, dynamic> map) => TopUpRequest(
        id: Json.str(map['id']),
        userId: Json.str(map['user_id']),
        userName: Json.str(map['user_name'], 'مستخدم'),
        provider: CashProviderX.fromKey(Json.strOrNull(map['provider'])),
        amount: Json.dbl(map['amount']),
        senderNumber: Json.str(map['sender_number']),
        proofUrl: Json.str(map['proof_url']),
        createdAt: Json.date(map['created_at']),
        status: PaymentRequestStatusX.fromName(Json.strOrNull(map['status'])),
        reviewNote: Json.strOrNull(map['review_note']),
        reviewedAt: Json.dateOrNull(map['reviewed_at']),
      );
}

/// A captain/rider withdrawal to their cash wallet. Approved requests debit the
/// wallet and record a withdraw transaction.
class WithdrawalRequest {
  const WithdrawalRequest({
    required this.id,
    required this.userId,
    required this.userName,
    required this.provider,
    required this.accountNumber,
    required this.amount,
    required this.createdAt,
    this.status = PaymentRequestStatus.pending,
    this.reviewNote,
    this.reviewedAt,
  });

  final String id;
  final String userId;
  final String userName;
  final CashProvider provider;
  final String accountNumber;
  final double amount;
  final DateTime createdAt;
  final PaymentRequestStatus status;
  final String? reviewNote;
  final DateTime? reviewedAt;

  WithdrawalRequest copyWith({
    PaymentRequestStatus? status,
    String? reviewNote,
    DateTime? reviewedAt,
  }) =>
      WithdrawalRequest(
        id: id,
        userId: userId,
        userName: userName,
        provider: provider,
        accountNumber: accountNumber,
        amount: amount,
        createdAt: createdAt,
        status: status ?? this.status,
        reviewNote: reviewNote ?? this.reviewNote,
        reviewedAt: reviewedAt ?? this.reviewedAt,
      );

  factory WithdrawalRequest.fromMap(Map<String, dynamic> map) => WithdrawalRequest(
        id: Json.str(map['id']),
        userId: Json.str(map['user_id']),
        userName: Json.str(map['user_name'], 'مستخدم'),
        provider: CashProviderX.fromKey(Json.strOrNull(map['provider'])),
        accountNumber: Json.str(map['account_number']),
        amount: Json.dbl(map['amount']),
        createdAt: Json.date(map['created_at']),
        status: PaymentRequestStatusX.fromName(Json.strOrNull(map['status'])),
        reviewNote: Json.strOrNull(map['review_note']),
        reviewedAt: Json.dateOrNull(map['reviewed_at']),
      );
}
