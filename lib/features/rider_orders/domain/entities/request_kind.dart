import '../../../../core/l10n/app_localizations.dart';
import 'ride_request.dart';

/// What a captain is being asked to carry, decided once and read by every card.
///
/// The three kinds do not share a layout, because they do not share a question.
/// A rider wants to know the fare and how far; a sender wants to know what he is
/// handing over and what the kilometre pays; a cook wants the captain to collect
/// food from her door and take the cash to a customer's. One template with flags
/// in it produced the card he photographed — a kitchen order with a rider's fare
/// on it, and «بدون وجهة» where a customer's address should be.
///
/// The type is not a new column: `requests.variant` already carries `'kitchen'`
/// (written by `dispatch_kitchen_order_internal`), and the service says the rest.
enum RequestKind { ride, shipment, kitchen }

extension RequestKindX on RequestKind {
  /// The ARB key for this kind's name. A key, not a word: the copy lives in the
  /// ARB with the rest of it, and a domain enum has no `BuildContext` to read a
  /// translation with.
  String get labelKey => switch (this) {
        RequestKind.ride => 'requestKindRide',
        RequestKind.shipment => 'requestKindShipment',
        RequestKind.kitchen => 'requestKindKitchen',
      };

  /// What the money on the card is called. The captain collects it in every
  /// case, but it is a fare for a passenger, a price for a parcel and cash for a
  /// customer's food.
  String get priceLabelKey => switch (this) {
        RequestKind.ride => 'requestKindPriceRide',
        RequestKind.shipment => 'requestKindPriceShipment',
        RequestKind.kitchen => 'requestKindPriceKitchen',
      };

  String label(AppLocalizations l10n) => l10n.t(labelKey);

  String priceLabel(AppLocalizations l10n) => l10n.t(priceLabelKey);

  bool get isKitchen => this == RequestKind.kitchen;
}

extension RideRequestKindX on RideRequest {
  /// Services that move goods rather than people. `freight` and `parcel` are
  /// the shipping service, `market` is طازة (groceries) and `pickup` is the
  /// truck service — every one of them is a thing in the back, not a passenger.
  static const Set<String> _goodsServices = <String>{
    'freight',
    'parcel',
    'market',
    'pickup',
  };

  RequestKind get kind {
    if (variant == 'kitchen') return RequestKind.kitchen;
    if (_goodsServices.contains(serviceTypeId)) return RequestKind.shipment;
    return RequestKind.ride;
  }

  /// A drop address with a point behind it. The map and the distance both need
  /// the point; an address carried as text alone is a destination the captain
  /// can read and cannot drive to.
  bool get hasDropoffPin => dropoff != null && dropoff!.isValid;
}
