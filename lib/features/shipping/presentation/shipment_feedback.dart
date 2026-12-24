import '../../../core/l10n/app_localizations.dart';

/// Turns a `{error: code}` answer from a shipment function into the sentence the
/// courier reads.
///
/// `captain_accept_shipment`, `captain_pickup_shipment`, `captain_deliver_shipment`
/// and `captain_collect_cod` answer with a code instead of raising, so
/// `outcome.ok == false` is a normal result and not a crash. Before this helper
/// every refusal on the tracking screen was flattened to «تعذّر تسجيل التسليم»,
/// which reads as "the app is broken" when the truth is «قيمة الشحنة لسه مش
/// مدفوعة» or «الشحنة دفع عند الاستلام — اقفلها من زر التحصيل».
///
/// The codes are the ones the functions actually return; anything unknown still
/// gets a sentence rather than a blank.
String shipmentRefusalMessage(AppLocalizations l10n, String? error) {
  switch (error) {
    case 'not_paid':
      return l10n.t('shipErrNotPaid');
    case 'use_cod_collect':
      return l10n.t('shipErrUseCodCollect');
    case 'not_picked_up':
      return l10n.t('shipErrNotPickedUp');
    case 'shipment_closed':
      return l10n.t('shipErrClosed');
    case 'return_already_open':
      return l10n.t('shipErrReturnAlreadyOpen');
    case 'not_returning':
      return l10n.t('shipErrNotReturning');
    case 'not_yours':
    case 'not_cod_or_not_yours':
      return l10n.t('shipErrNotYours');
    case 'invalid_status':
      return l10n.t('shipErrInvalidStatus');
    case 'shipment_not_available':
      return l10n.t('shipErrNotAvailable');
    case 'vehicle_mismatch':
      return l10n.t('shipErrVehicleMismatch');
    case 'insufficient_balance':
      return l10n.t('shipErrInsufficient');
    case 'wallet_below_limit':
      return l10n.t('shipErrWalletFloor');
    case 'not_a_captain':
      return l10n.t('shipErrNotEligible');
    case 'unauthenticated':
      return l10n.t('shipErrSession');
    case 'not_found_or_paid':
      return l10n.t('shipErrAlreadyPaid');
    default:
      return l10n.t('shipErrGeneric');
  }
}
