import 'dart:async';

import '../../order_chat/domain/order_chat_models.dart';
import '../domain/order_call_models.dart';
import 'order_call_repository.dart';

/// Demo mode: the call log in memory, and a call that rings for ever.
///
/// It exists so the call screen renders with no project configured and so a
/// widget test can drive the ringing, answered and failed states without a
/// network or a microphone.
class DemoOrderCallRepository implements OrderCallRepository {
  DemoOrderCallRepository({this.userId = 'demo-me'});

  final String userId;

  final Map<String, List<OrderCall>> _calls = <String, List<OrderCall>>{};
  final Map<String, StreamController<List<OrderCall>>> _controllers =
      <String, StreamController<List<OrderCall>>>{};
  int _counter = 0;

  String _key(OrderChatKind kind, String orderId) => '${kind.db}:$orderId';

  @override
  Future<OrderCall?> start({
    required OrderChatKind kind,
    required String orderId,
    required String calleeId,
  }) async {
    final OrderCall call = OrderCall(
      id: 'demo-call-${_counter++}',
      kind: kind,
      orderId: orderId,
      callerId: userId,
      calleeId: calleeId,
      callerRole: OrderChatRole.customer,
      status: OrderCallStatus.ringing,
    );
    _append(kind, orderId, call);
    return call;
  }

  @override
  Future<bool> answer(String callId) async {
    _setStatus(callId, OrderCallStatus.answered, startedAt: DateTime.now());
    return true;
  }

  @override
  Future<bool> end(String callId, {String status = 'ended'}) async {
    _setStatus(callId, OrderCallStatus.fromDb(status), endedAt: DateTime.now());
    return true;
  }

  @override
  Stream<OrderCall?> watchIncoming() => const Stream<OrderCall?>.empty();

  @override
  Stream<List<OrderCall>> watch(OrderChatKind kind, String orderId) {
    final String key = _key(kind, orderId);
    final StreamController<List<OrderCall>> controller = _controllers.putIfAbsent(
      key,
      () => StreamController<List<OrderCall>>.broadcast(),
    );
    return Stream<List<OrderCall>>.multi((StreamController<List<OrderCall>> sink) {
      sink.add(List<OrderCall>.unmodifiable(_calls[key] ?? const <OrderCall>[]));
      final StreamSubscription<List<OrderCall>> sub = controller.stream.listen(sink.add);
      sink.onCancel = sub.cancel;
    });
  }

  void _append(OrderChatKind kind, String orderId, OrderCall call) {
    final String key = _key(kind, orderId);
    _calls.putIfAbsent(key, () => <OrderCall>[]).add(call);
    _controllers[key]?.add(List<OrderCall>.unmodifiable(_calls[key]!));
  }

  void _setStatus(
    String callId,
    OrderCallStatus status, {
    DateTime? startedAt,
    DateTime? endedAt,
  }) {
    for (final MapEntry<String, List<OrderCall>> entry in _calls.entries) {
      final List<OrderCall> list = entry.value;
      for (int i = 0; i < list.length; i++) {
        final OrderCall c = list[i];
        if (c.id != callId) continue;
        list[i] = OrderCall(
          id: c.id,
          kind: c.kind,
          orderId: c.orderId,
          callerId: c.callerId,
          calleeId: c.calleeId,
          callerRole: c.callerRole,
          status: status,
          startedAt: startedAt ?? c.startedAt,
          endedAt: endedAt ?? c.endedAt,
          durationSeconds: c.durationSeconds,
        );
      }
      _controllers[entry.key]?.add(List<OrderCall>.unmodifiable(list));
    }
  }
}
