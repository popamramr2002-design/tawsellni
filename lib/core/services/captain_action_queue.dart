import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A captain action that could not be sent (weak signal) and is waiting to be
/// retried. Stored in SharedPreferences so it survives an app restart.
class PendingCaptainAction {
  const PendingCaptainAction({
    required this.id,
    required this.op,
    required this.shipmentId,
    this.proofLocalPath,
    required this.createdAt,
  });

  /// `pickup` | `deliver` | `collect_cod`
  final String op;
  final String shipmentId;

  /// Local file path of a proof photo to upload before delivering. Null when
  /// the delivery has no photo (demo) or the photo is already uploaded.
  final String? proofLocalPath;
  final String id;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'op': op,
        'shipmentId': shipmentId,
        'proofLocalPath': proofLocalPath,
        'createdAt': createdAt.toIso8601String(),
      };

  static PendingCaptainAction fromJson(Map<String, dynamic> json) =>
      PendingCaptainAction(
        id: json['id'] as String,
        op: json['op'] as String,
        shipmentId: json['shipmentId'] as String,
        proofLocalPath: json['proofLocalPath'] as String?,
        createdAt: DateTime.parse(json['createdAt'] as String),
      );
}

/// SharedPreferences-backed queue of pending captain actions.
class CaptainActionQueue {
  CaptainActionQueue._();
  static final CaptainActionQueue instance = CaptainActionQueue._();

  static const String _key = 'captain_pending_actions';

  Future<List<PendingCaptainAction>> all() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_key) ?? const <String>[];
    final out = <PendingCaptainAction>[];
    for (final s in list) {
      try {
        out.add(PendingCaptainAction.fromJson(
            Map<String, dynamic>.from(jsonDecode(s) as Map)));
      } catch (_) {}
    }
    return out;
  }

  Future<int> count() async => (await all()).length;

  Future<void> enqueue(PendingCaptainAction action) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_key) ?? <String>[];
    list.add(jsonEncode(action.toJson()));
    await prefs.setStringList(_key, list);
  }

  Future<void> remove(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_key) ?? <String>[];
    final filtered = <String>[];
    for (final s in list) {
      try {
        final m = Map<String, dynamic>.from(jsonDecode(s) as Map);
        if (m['id'] == id) continue;
      } catch (_) {}
      filtered.add(s);
    }
    await prefs.setStringList(_key, filtered);
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}