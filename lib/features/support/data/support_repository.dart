import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/json_utils.dart';
import '../domain/entities/support_models.dart';

class SupportRepository {
  SupportRepository({
    required sb.SupabaseClient? client,
    required bool demo,
    required String? userId,
  })  : _client = client,
        _demo = demo,
        _userId = userId;

  final sb.SupabaseClient? _client;
  final bool _demo;
  final String? _userId;

  /// Explicit column lists (DEBT-042) — shared const per table.
  static const String _complaintColumns =
      'id, trip_id, subject, body, status, admin_reply, created_at';
  static const String _notificationColumns =
      'id, title, body, payload, read_at, created_at';

  sb.SupabaseClient get _db {
    final sb.SupabaseClient? client = _client;
    if (client == null) throw AppException.unauthorized();
    return client;
  }

  Future<List<Complaint>> complaints() async {
    if (_demo) return List<Complaint>.of(DemoStore.instance.complaints);
    final List<dynamic> rows = await _db
        .from('complaints')
        .select(_complaintColumns)
        .eq('from_user', _userId ?? '')
        .order('created_at', ascending: false);
    return rows.map((dynamic row) => Complaint.fromMap(Json.map(row))).toList();
  }

  Future<void> createComplaint({
    required String subject,
    required String body,
    String? tripId,
  }) async {
    if (_demo) {
      DemoStore.instance.addComplaint(
        Complaint(
          id: 'c-${DateTime.now().millisecondsSinceEpoch}',
          subject: subject,
          body: body,
          tripId: tripId,
          createdAt: DateTime.now(),
        ),
      );
      return;
    }
    try {
      await _db.from('complaints').insert(<String, dynamic>{
        'from_user': _userId,
        'subject': subject,
        'body': body,
        'trip_id': tripId,
      });
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إرسال الشكوى.');
    }
  }

  Future<List<AppNotification>> notifications() async {
    if (_demo) return List<AppNotification>.of(DemoStore.instance.notifications);
    final List<dynamic> rows = await _db
        .from('notifications')
        .select(_notificationColumns)
        .eq('user_id', _userId ?? '')
        .order('created_at', ascending: false)
        .limit(50);
    return rows.map((dynamic row) => AppNotification.fromMap(Json.map(row))).toList();
  }

  Future<void> markRead(String id) async {
    if (_demo) {
      DemoStore.instance.markNotificationRead(id);
      return;
    }
    await _db.from('notifications').update(<String, dynamic>{
      'read_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }
}
