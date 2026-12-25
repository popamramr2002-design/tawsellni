import '../../order_chat/domain/order_chat_models.dart';

/// One call between two parties of an order.
///
/// The record is the fact, never the content: who called whom, on which order,
/// when, and how long. `20270180_masked_call_seam.sql` created the table and
/// said so itself, including that there is no column for audio and that
/// recording a call is a separate decision nobody has made.
class OrderCall {
  const OrderCall({
    required this.id,
    required this.kind,
    required this.orderId,
    required this.callerId,
    required this.calleeId,
    required this.callerRole,
    required this.status,
    this.startedAt,
    this.endedAt,
    this.durationSeconds,
  });

  final String id;
  final OrderChatKind kind;
  final String orderId;
  final String? callerId;
  final String? calleeId;
  final OrderChatRole? callerRole;
  final OrderCallStatus status;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final int? durationSeconds;

  bool isMine(String? myId) => calleeId != null && calleeId == myId;

  bool isFromMe(String? myId) => callerId != null && callerId == myId;

  /// Still worth showing: a call that rings, or one that is connected.
  bool get isLive => status == OrderCallStatus.ringing || status == OrderCallStatus.answered;

  factory OrderCall.fromMap(Map<String, dynamic> row) => OrderCall(
        id: '${row['id']}',
        kind: OrderChatKind.fromDb(row['order_kind'] as String?) ?? OrderChatKind.kitchen,
        orderId: '${row['order_id']}',
        callerId: row['caller_id'] as String?,
        calleeId: row['callee_id'] as String?,
        callerRole: OrderChatRole.fromDb(row['caller_role'] as String?),
        status: OrderCallStatus.fromDb(row['status'] as String?),
        startedAt: DateTime.tryParse('${row['started_at']}')?.toLocal(),
        endedAt: DateTime.tryParse('${row['ended_at']}')?.toLocal(),
        durationSeconds: (row['duration_seconds'] as num?)?.toInt(),
      );
}

/// The states `call_records.status` accepts, in the order they can happen.
enum OrderCallStatus {
  requested('requested'),
  ringing('ringing'),
  answered('answered'),
  declined('declined'),
  missed('missed'),
  ended('ended'),
  failed('failed'),
  noProvider('no_provider');

  const OrderCallStatus(this.db);

  final String db;

  static OrderCallStatus fromDb(String? value) {
    for (final OrderCallStatus status in OrderCallStatus.values) {
      if (status.db == value) return status;
    }
    return OrderCallStatus.failed;
  }

  /// Over. Nothing more happens to this row.
  bool get isOver =>
      this == OrderCallStatus.ended ||
      this == OrderCallStatus.declined ||
      this == OrderCallStatus.missed ||
      this == OrderCallStatus.failed ||
      this == OrderCallStatus.noProvider;
}
