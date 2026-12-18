import 'shipping_booking_screen.dart';

/// `/ship/delivery` and `/delivery-agent` — the freight booking form opened on
/// the «مندوب توصيل» (within-city delivery agent) tab.
class DeliveryAgentScreen extends ShippingBookingScreen {
  const DeliveryAgentScreen({super.key, super.referenceId})
      : super(initialServiceMode: 'delivery', title: 'مندوب توصيل');
}
