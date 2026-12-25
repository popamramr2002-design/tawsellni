import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/realtime.dart';
import '../../order_chat/domain/order_chat_models.dart';
import '../domain/order_call_models.dart';
import 'order_call_repository.dart';

/// The real backend: `call_records` and the three functions around it.
///
/// Every write goes through a server function. `call_records` has no insert
/// policy on purpose: a client that could insert its own rows could invent a
/// record of a call that never happened, and the whole value of the log is that
/// it is the server's account of what it allowed.
class SupabaseOrderCallRepository implements OrderCallRepository {
  SupabaseOrderCallRepository({required this.client, required this.userId});

  final SupabaseClient client;
  final String? userId;

  @override
  Future<OrderCall?> start({
    required OrderChatKind kind,
    required String orderId,
    required String calleeId,
  }) async {
    final dynamic answer = await client.rpc(
      'start_order_call',
      params: <String, dynamic>{
        'p_order_kind': kind.db,
        'p_order_id': orderId,
        'p_callee': calleeId,
      },
    );
    if (answer is! Map) return null;
    final Map<String, dynamic> result = Map<String, dynamic>.from(answer);
    if (result['ok'] != true) return null;
    final String? callId = result['call_id']?.toString();
    if (callId == null) return null;
    final dynamic row = await client
        .from('call_records')
        .select()
        .eq('id', callId)
        .maybeSingle();
    if (row is! Map) return null;
    return OrderCall.fromMap(Map<String, dynamic>.from(row));
  }

  @override
  Future<bool> answer(String callId) async {
    final dynamic answer = await client.rpc(
      'answer_order_call',
      params: <String, dynamic>{'p_call_id': callId},
    );
    return answer is Map && answer['ok'] == true;
  }

  @override
  Future<bool> end(String callId, {String status = 'ended'}) async {
    final dynamic answer = await client.rpc(
      'end_order_call',
      params: <String, dynamic>{'p_call_id': callId, 'p_status': status},
    );
    return answer is Map && answer['ok'] == true;
  }

  @override
  Stream<OrderCall?> watchIncoming() {
    final String? me = userId;
    if (me == null) return Stream<OrderCall?>.value(null);
    return client
        .from('call_records')
        .stream(primaryKey: <String>['id'])
        .eq('callee_id', me)
        .keepOnChannelFailure()
        .map((List<Map<String, dynamic>> rows) {
          final List<OrderCall> ringing = <OrderCall>[
            for (final Map<String, dynamic> row in rows) OrderCall.fromMap(row),
          ]..removeWhere((OrderCall call) => call.status != OrderCallStatus.ringing);
          if (ringing.isEmpty) return null;
          ringing.sort((OrderCall a, OrderCall b) =>
              (b.startedAt ?? DateTime(0)).compareTo(a.startedAt ?? DateTime(0)));
          return ringing.first;
        });
  }

  @override
  Stream<List<OrderCall>> watch(OrderChatKind kind, String orderId) => client
      .from('call_records')
      .stream(primaryKey: <String>['id'])
      .eq('order_kind', kind.db)
      .eq('order_id', orderId)
      .keepOnChannelFailure()
      .map((List<Map<String, dynamic>> rows) {
        final List<OrderCall> calls = <OrderCall>[
          for (final Map<String, dynamic> row in rows) OrderCall.fromMap(row),
        ]..sort((OrderCall a, OrderCall b) => (a.startedAt ?? DateTime(0))
            .compareTo(b.startedAt ?? DateTime(0)));
        return List<OrderCall>.unmodifiable(calls);
      });
}
