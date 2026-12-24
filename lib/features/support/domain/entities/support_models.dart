import '../../../../core/utils/json_utils.dart';

class Complaint {
  const Complaint({
    required this.id,
    required this.subject,
    required this.body,
    this.tripId,
    this.status = 'open',
    this.adminReply,
    required this.createdAt,
  });

  final String id;
  final String subject;
  final String body;
  final String? tripId;
  final String status;
  final String? adminReply;
  final DateTime createdAt;

  String get statusLabel => switch (status) {
        'open' => 'مفتوحة',
        'under_review' => 'قيد المراجعة',
        'resolved' => 'تم الحل',
        'rejected' => 'مرفوضة',
        _ => status,
      };

  factory Complaint.fromMap(Map<String, dynamic> map) => Complaint(
        id: Json.str(map['id']),
        subject: Json.str(map['subject']),
        body: Json.str(map['body']),
        tripId: Json.strOrNull(map['trip_id']),
        status: Json.str(map['status'], 'open'),
        adminReply: Json.strOrNull(map['admin_reply']),
        createdAt: Json.date(map['created_at']),
      );
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    this.readAt,
    this.payload = const <String, dynamic>{},
  });

  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime? readAt;
  final Map<String, dynamic> payload;

  bool get isUnread => readAt == null;

  factory AppNotification.fromMap(Map<String, dynamic> map) => AppNotification(
        id: Json.str(map['id']),
        title: Json.str(map['title']),
        body: Json.str(map['body']),
        createdAt: Json.date(map['created_at']),
        readAt: Json.dateOrNull(map['read_at']),
        payload: Json.map(map['payload']),
      );
}

/// One message in the person's single support conversation with the admin.
///
/// There is one conversation per account, for every role. A message may point
/// at the order it is about (`orderKind`/`orderId`); that is a reference inside
/// the thread, not a second thread.
class SupportMessage {
  const SupportMessage({
    required this.id,
    required this.body,
    required this.createdAt,
    required this.fromAdmin,
    this.orderKind,
    this.orderId,
  });

  final String id;
  final String body;
  final DateTime createdAt;
  final bool fromAdmin;
  final String? orderKind;
  final String? orderId;

  String? get orderLabel {
    final String? kind = orderKind;
    final String? id = orderId;
    if (kind == null || id == null || id.isEmpty) return null;
    final String name = switch (kind) {
      'ride' => 'مشوار',
      'shipment' => 'شحنة',
      'grocery' => 'طازة',
      'school' => 'مدرسة',
      _ => kind,
    };
    return '$name ${id.length > 8 ? id.substring(0, 8) : id}';
  }

  factory SupportMessage.fromMap(Map<String, dynamic> map) => SupportMessage(
        id: Json.str(map['id']),
        body: Json.str(map['body']),
        createdAt: Json.date(map['created_at']),
        fromAdmin: Json.str(map['sender_role']) == 'admin',
        orderKind: Json.strOrNull(map['order_kind']),
        orderId: Json.strOrNull(map['order_id']),
      );
}

/// The person's support thread header.
class SupportThread {
  const SupportThread({required this.id, this.status = 'open'});

  final String id;
  final String status;

  bool get isOpen => status == 'open';

  factory SupportThread.fromMap(Map<String, dynamic> map) => SupportThread(
        id: Json.str(map['id']),
        status: Json.str(map['status'], 'open'),
      );
}
