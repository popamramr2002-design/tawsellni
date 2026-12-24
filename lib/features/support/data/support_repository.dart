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

  // ── The one support conversation with the admin ────────────────────────────
  //
  // One thread per account, for every role. Messages may reference an order;
  // that is a reference inside the thread, never a second thread. Reads are a
  // plain select and the screen polls: no dependency on the realtime
  // publication, which is what keeps this working on a bad connection.

  static final List<SupportMessage> _demoMessages = <SupportMessage>[];
  static const SupportThread _demoThread = SupportThread(id: 'demo-support');

  static const String _supportMessageColumns =
      'id, thread_id, sender_role, body, order_kind, order_id, read_at, created_at';

  /// The caller's thread, or null when the conversation has not started yet.
  Future<SupportThread?> supportThread() async {
    if (_demo) return _demoMessages.isEmpty ? null : _demoThread;
    try {
      final Map<String, dynamic>? row = await _db
          .from('support_threads')
          .select('id, status')
          .eq('user_id', _userId ?? '')
          .maybeSingle();
      return row == null ? null : SupportThread.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر فتح محادثة الدعم.');
    }
  }

  /// Opens the thread if this is the first message. Idempotent: a second call
  /// finds the row that already exists.
  Future<SupportThread> openSupportThread() async {
    final SupportThread? existing = await supportThread();
    if (existing != null) return existing;
    if (_demo) return _demoThread;
    try {
      final Map<String, dynamic> row = await _db
          .from('support_threads')
          .insert(<String, dynamic>{'user_id': _userId})
          .select('id, status')
          .single();
      return SupportThread.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر فتح محادثة الدعم.');
    }
  }

  Future<List<SupportMessage>> supportMessages(String threadId) async {
    if (_demo) return List<SupportMessage>.unmodifiable(_demoMessages);
    try {
      final List<dynamic> rows = await _db
          .from('support_messages')
          .select(_supportMessageColumns)
          .eq('thread_id', threadId)
          .order('created_at', ascending: true)
          .limit(300);
      return rows
          .map((dynamic row) => SupportMessage.fromMap(Json.map(row)))
          .toList(growable: false);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل المحادثة.');
    }
  }

  Future<void> sendSupportMessage(
    String body, {
    String? orderKind,
    String? orderId,
  }) async {
    final String text = body.trim();
    if (text.isEmpty) return;
    if (_demo) {
      _demoMessages.add(
        SupportMessage(
          id: 'demo-${DateTime.now().microsecondsSinceEpoch}',
          body: text,
          createdAt: DateTime.now(),
          fromAdmin: false,
        ),
      );
      return;
    }
    try {
      final SupportThread thread = await openSupportThread();
      await _db.from('support_messages').insert(<String, dynamic>{
        'thread_id': thread.id,
        'sender_id': _userId,
        'sender_role': 'user',
        'body': text,
        'order_kind': orderKind,
        'order_id': orderId,
      });
    } catch (error) {
      throw AppException.backend(error, message: 'ما اتبعتتش. جرّب تاني.');
    }
  }

  /// Marks the admin's replies read. Best effort: a failure here must never
  /// stop the conversation from rendering.
  Future<void> markSupportRead(String threadId) async {
    if (_demo) return;
    try {
      await _db
          .from('support_messages')
          .update(<String, dynamic>{'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('thread_id', threadId)
          .eq('sender_role', 'admin')
          .isFilter('read_at', null);
    } catch (_) {
      // Read receipts are cosmetic; the thread still works without them.
    }
  }
}
