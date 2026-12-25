import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/realtime.dart';

/// One signalling message: what one side of a call needs the other to know.
///
/// Only three kinds exist, and the names are WebRTC's own: an offer, an answer,
/// and a candidate. The words in the payload are opaque here on purpose; this
/// layer moves them, it does not read them.
class CallSignal {
  const CallSignal({
    required this.id,
    required this.callId,
    required this.fromUser,
    required this.kind,
    required this.payload,
    required this.createdAt,
  });

  final String id;
  final String callId;
  final String? fromUser;

  /// `offer`, `answer` or `candidate`.
  final String kind;
  final String payload;
  final DateTime createdAt;

  factory CallSignal.fromMap(Map<String, dynamic> row) => CallSignal(
        id: '${row['id']}',
        callId: '${row['call_id']}',
        fromUser: row['from_user'] as String?,
        kind: (row['kind'] as String?) ?? '',
        payload: (row['payload'] as String?) ?? '',
        createdAt: DateTime.tryParse('${row['created_at']}')?.toLocal() ?? DateTime.now(),
      );
}

/// Carries the three messages a WebRTC call needs between two people.
///
/// A table rather than a broadcast channel: the rest of this app talks to
/// Supabase through `postgres_changes`, which is subject to row-level security,
/// so the same rule that keeps a stranger out of a conversation keeps them out
/// of its signalling. A public broadcast channel would have been a second
/// permission system to get right, on the one path where getting it wrong means
/// somebody else's call.
abstract class CallSignaling {
  Future<void> send({
    required String callId,
    required String fromUser,
    required String kind,
    required String payload,
  });

  /// Everything the other side sent, including what was sent before this side
  /// subscribed: a candidate that arrives before the subscription exists is the
  /// most common way a call connects on one phone and not the other.
  Stream<CallSignal> watch(String callId);
}

class SupabaseCallSignaling implements CallSignaling {
  SupabaseCallSignaling({required this.client});

  final SupabaseClient client;

  @override
  Future<void> send({
    required String callId,
    required String fromUser,
    required String kind,
    required String payload,
  }) async {
    await client.from('call_signals').insert(<String, dynamic>{
      'call_id': callId,
      'from_user': fromUser,
      'kind': kind,
      'payload': payload,
    });
  }

  @override
  Stream<CallSignal> watch(String callId) => client
      .from('call_signals')
      .stream(primaryKey: <String>['id'])
      .eq('call_id', callId)
      .keepOnChannelFailure()
      .map((List<Map<String, dynamic>> rows) => rows)
      .expand((List<Map<String, dynamic>> rows) => rows)
      .map(CallSignal.fromMap);
}
