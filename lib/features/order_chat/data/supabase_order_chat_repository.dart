import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/realtime.dart';
import '../domain/order_chat_models.dart';
import 'order_chat_repository.dart';

/// The real backend: `order_messages`, the parties function, and the channel.
class SupabaseOrderChatRepository implements OrderChatRepository {
  SupabaseOrderChatRepository({required this.client, required this.userId});

  final SupabaseClient client;
  final String? userId;

  @override
  Future<List<OrderChatParty>> parties(OrderChatKind kind, String orderId) async {
    final dynamic answer = await client.rpc(
      'order_chat_parties',
      params: <String, dynamic>{'p_order_kind': kind.db, 'p_order_id': orderId},
    );
    if (answer is! List) return const <OrderChatParty>[];
    return <OrderChatParty>[
      for (final dynamic row in answer)
        if (row is Map)
          OrderChatParty.fromJson(Map<String, dynamic>.from(row)),
    ];
  }

  @override
  Stream<List<OrderChatMessage>> watchMessages(OrderChatKind kind, String orderId) => client
      .from('order_messages')
      .stream(primaryKey: <String>['id'])
      .eq('order_kind', kind.db)
      .eq('order_id', orderId)
      .keepOnChannelFailure()
      .map((List<Map<String, dynamic>> rows) {
        final List<OrderChatMessage> list = <OrderChatMessage>[
          for (final Map<String, dynamic> row in rows) OrderChatMessage.fromMap(row),
        ]..sort((OrderChatMessage a, OrderChatMessage b) => a.createdAt.compareTo(b.createdAt));
        return List<OrderChatMessage>.unmodifiable(list);
      });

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
    final String? me = userId;
    if (me == null) {
      throw StateError('not signed in');
    }
    await client.from('order_messages').insert(<String, dynamic>{
      'order_kind': kind.db,
      'order_id': orderId,
      'from_user': me,
      'to_user': toUserId,
      'sender_role': role.db,
      'body': text,
    });
  }

  @override
  Future<bool> isOpen(OrderChatKind kind, String orderId) async {
    final dynamic answer = await client.rpc(
      'order_chat_open',
      params: <String, dynamic>{'p_order_kind': kind.db, 'p_order_id': orderId},
    );
    return answer == true;
  }

  @override
  Future<void> markRead({
    required OrderChatKind kind,
    required String orderId,
    required String peerId,
  }) async {
    final String? me = userId;
    if (me == null) return;
    await client
        .from('order_messages')
        .update(<String, dynamic>{'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('order_kind', kind.db)
        .eq('order_id', orderId)
        .eq('to_user', me)
        .eq('from_user', peerId)
        .isFilter('read_at', null);
  }
}
