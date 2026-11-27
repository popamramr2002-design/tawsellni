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
