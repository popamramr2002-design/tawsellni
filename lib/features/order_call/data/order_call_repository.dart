import '../../order_chat/domain/order_chat_models.dart';
import '../domain/order_call_models.dart';

/// The call between two parties of one order, whichever backend answers.
abstract class OrderCallRepository {
  /// Starts a call, or returns the one already ringing between these two on
  /// this order. Null when the server refuses: not a party, order closed.
  Future<OrderCall?> start({
    required OrderChatKind kind,
    required String orderId,
    required String calleeId,
  });

  /// The callee picks up. Only the callee can, and only while it rings.
  Future<bool> answer(String callId);

  /// Hangs up, declines, or reports a missed call. [status] is one of `ended`,
  /// `declined`, `missed`; the server refuses `declined`/`missed` from the
  /// caller, because the person who rang cannot say the other side refused.
  Future<bool> end(String callId, {String status = 'ended'});

  /// The call ringing at me right now, on any order, or null.
  ///
  /// A stream of its own rather than a filter over [watch]: a ring has to reach
  /// the person wherever they are in the app, not only on the order they happen
  /// to have open.
  Stream<OrderCall?> watchIncoming();

  /// Every call on this order that the caller may read, newest last.
  Stream<List<OrderCall>> watch(OrderChatKind kind, String orderId);
}
