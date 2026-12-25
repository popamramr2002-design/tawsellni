import 'package:material_ui/material_ui.dart';

import '../../order_chat/domain/order_chat_models.dart';
import '../../order_chat/presentation/order_chat_screen.dart';

/// `/ride/chat/:id`, the rider and the captain of one ride.
///
/// It used to read `public.messages`, which gave a ride a second conversation:
/// the app read one table and the admin panel read `order_messages`, so the
/// operator could see neither the chat the rider used nor whether anything was
/// said in it. Two tables for one conversation is the same defect as a value
/// written in two places.
///
/// The screen is now the one every other order uses, pointed at the ride, so a
/// ride has one conversation, on one table, readable from the panel. The old
/// table keeps its rows until a release has passed; nothing reads it from here.
class RideChatScreen extends StatelessWidget {
  const RideChatScreen({super.key, required this.rideId});

  static const String screenKey = OrderChatScreen.screenKey;

  final String rideId;

  @override
  Widget build(BuildContext context) =>
      OrderChatScreen(kind: OrderChatKind.ride, orderId: rideId);
}
