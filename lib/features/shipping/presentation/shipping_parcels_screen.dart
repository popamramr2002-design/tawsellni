import 'shipping_booking_screen.dart';

/// `/ship` and `/ship/parcels` — the freight booking form opened on the
/// «شحن وطرود» (large loads) tab.
class ShippingParcelsScreen extends ShippingBookingScreen {
  const ShippingParcelsScreen({super.key, super.referenceId})
      : super(initialServiceMode: 'shipping', title: 'شحن وطرود');
}