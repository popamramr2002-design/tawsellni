import 'dart:async';

import '../../../core/l10n/app_ar_strings.dart';
import '../domain/order_chat_models.dart';
import 'order_chat_repository.dart';

/// Demo mode: the same conversation, held in memory.
///
/// It exists so the screen renders with content when no project is configured,
/// and so a widget test can drive a thread without a backend. It invents two
/// parties — the caller and one counterpart — because demo mode has no order.
class DemoOrderChatRepository implements OrderChatRepository {
  DemoOrderChatRepository({this.userId = 'demo-me'});

  final String userId;

  final Map<String, List<OrderChatMessage>> _messages = <String, List<OrderChatMessage>>{};
  final Map<String, StreamController<List<OrderChatMessage>>> _controllers =
      <String, StreamController<List<OrderChatMessage>>>{};
  int _counter = 0;

  static const String counterpartId = 'demo-other';

  String _key(OrderChatKind kind, String orderId) => '${kind.db}:$orderId';

  @override
  Future<List<OrderChatParty>> parties(OrderChatKind kind, String orderId) async =>
      <OrderChatParty>[
        // Demo names, not copy, and still from the ARB: the guard that keeps
        // Arabic out of the code does not care that a fixture wrote it.
        OrderChatParty(
          userId: userId,
          role: OrderChatRole.customer,
          name: kArabicStrings['orderChatDemoMe'] ?? '',
        ),
        OrderChatParty(
          userId: counterpartId,
          role: OrderChatRole.cook,
          name: kArabicStrings['orderChatDemoCook'] ?? '',
        ),
      ];

  @override
  Stream<List<OrderChatMessage>> watchMessages(OrderChatKind kind, String orderId) {
    final String key = _key(kind, orderId);
    final StreamController<List<OrderChatMessage>> controller = _controllers.putIfAbsent(
      key,
      () => StreamController<List<OrderChatMessage>>.broadcast(),
    );
    return Stream<List<OrderChatMessage>>.multi((StreamController<List<OrderChatMessage>> sink) {
      sink.add(List<OrderChatMessage>.unmodifiable(_messages[key] ?? const <OrderChatMessage>[]));
      final StreamSubscription<List<OrderChatMessage>> sub = controller.stream.listen(sink.add);
      sink.onCancel = sub.cancel;
    });
  }

  @override
  Future<void> send({
    required OrderChatKind kind,
    required String orderId,
    required String toUserId,
    required OrderChatRole role,
    required String body,
  }) async {
    final String text = body.trim();
    if (text.isEmpty) return;
    _append(
      kind,
      orderId,
      OrderChatMessage(
        id: 'demo-${_counter++}',
        fromUser: userId,
        toUser: toUserId,
        role: role,
        body: text,
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<bool> isOpen(OrderChatKind kind, String orderId) async => true;

  @override
  Future<void> markRead({
    required OrderChatKind kind,
    required String orderId,
    required String peerId,
  }) async {
    final String key = _key(kind, orderId);
    final List<OrderChatMessage>? list = _messages[key];
    if (list == null) return;
    for (int i = 0; i < list.length; i++) {
      final OrderChatMessage m = list[i];
      if (m.toUser == userId && m.fromUser == peerId && m.readAt == null) {
        list[i] = OrderChatMessage(
          id: m.id,
          fromUser: m.fromUser,
          toUser: m.toUser,
          role: m.role,
          body: m.body,
          createdAt: m.createdAt,
          kind: m.kind,
          mediaPath: m.mediaPath,
          durationSeconds: m.durationSeconds,
          readAt: DateTime.now(),
        );
      }
    }
    _controllers[key]?.add(List<OrderChatMessage>.unmodifiable(list));
  }

  void _append(OrderChatKind kind, String orderId, OrderChatMessage message) {
    final String key = _key(kind, orderId);
    final List<OrderChatMessage> list = _messages.putIfAbsent(key, () => <OrderChatMessage>[]);
    list.add(message);
    _controllers[key]?.add(List<OrderChatMessage>.unmodifiable(list));
  }
}
