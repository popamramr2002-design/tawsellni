import '../domain/order_chat_models.dart';

/// One order's conversation, whichever backend answers.
///
/// Two implementations, the same split every other feature makes: Supabase in
/// a real build, an in-memory one when there is no project, so the screen has
/// something to render in demo mode instead of an empty state that looks like
/// a bug.
abstract class OrderChatRepository {
  /// Who is on this order, including the caller. Empty when the caller is not
  /// a party — the server decides that, not the screen.
  Future<List<OrderChatParty>> parties(OrderChatKind kind, String orderId);

  /// Every message on this order that the caller may read, newest last. RLS
  /// narrows this to the pairs the caller is in, so the screen never filters
  /// for privacy: it only groups by counterpart.
  Stream<List<OrderChatMessage>> watchMessages(OrderChatKind kind, String orderId);

  /// Send one message to one counterpart.
  ///
  /// [role] is what the caller is on this order. The database re-checks it
  /// against the order and refuses the row if it disagrees, so a stale client
  /// cannot write as somebody else — it fails loudly instead.
  Future<void> send({
    required OrderChatKind kind,
    required String orderId,
    required String toUserId,
    required OrderChatRole role,
    required String body,
  });

  /// Whether the parties may still write on this order.
  ///
  /// Read never depends on it: a delivered order keeps its conversation, which
  /// is the whole point of it being part of the record. This only decides
  /// whether the screen offers an input box or a sentence saying it is closed.
  Future<bool> isOpen(OrderChatKind kind, String orderId);

  /// Mark everything [peerId] sent on this order as read by the caller.
  Future<void> markRead({
    required OrderChatKind kind,
    required String orderId,
    required String peerId,
  });
}
