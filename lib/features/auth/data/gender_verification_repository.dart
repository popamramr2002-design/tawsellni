import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/image_compressor.dart' as compressor;
import '../../../core/utils/json_utils.dart';
import '../domain/entities/app_user.dart';

/// The signed-in user's gender verification request (`gender_verifications`).
class GenderVerification {
  const GenderVerification({
    this.declaredGender,
    this.status = 'none',
    this.rejectReason,
    this.idFrontPath,
    this.idBackPath,
    this.selfiePath,
  });

  final String? declaredGender;

  /// `none` (no request yet) | `pending` | `approved` | `rejected`.
  final String status;
  final String? rejectReason;
  final String? idFrontPath;
  final String? idBackPath;

  /// The face photo. Optional in the table, required by the screen since
  /// 2026-12-25: the gender verification he promises asks for the ID front, the
  /// ID back **and** a selfie.
  final String? selfiePath;

  bool get exists => status != 'none';
  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';

  factory GenderVerification.fromMap(Map<String, dynamic> map) => GenderVerification(
        declaredGender: Json.strOrNull(map['declared_gender']),
        status: Json.str(map['status'], 'pending'),
        rejectReason: Json.strOrNull(map['reject_reason']),
        idFrontPath: Json.strOrNull(map['id_front_path']),
        idBackPath: Json.strOrNull(map['id_back_path']),
        selfiePath: Json.strOrNull(map['selfie_path']),
      );
}

/// Picks the national ID images, uploads them to the private `documents`
/// bucket under the user's own folder, and submits them for admin review.
class GenderVerificationRepository {
  GenderVerificationRepository({
    required sb.SupabaseClient? client,
    required bool demo,
    required String? userId,
  })  : _client = client,
        _demo = demo,
        _userId = userId;

  final sb.SupabaseClient? _client;
  final bool _demo;
  final String? _userId;

  static const String _columns =
      'id, user_id, role, declared_gender, id_front_path, id_back_path, selfie_path, status, reject_reason, created_at';

  sb.SupabaseClient get _db {
    final sb.SupabaseClient? client = _client;
    if (client == null) throw AppException.unauthorized();
    return client;
  }

  String get _uid {
    final String? id = _userId;
    if (id == null) throw AppException.unauthorized();
    return id;
  }

  Future<GenderVerification> mine() async {
    if (_demo || _client == null || _userId == null) {
      return const GenderVerification();
    }
    try {
      final Map<String, dynamic>? row = await _db
          .from('gender_verifications')
          .select(_columns)
          .eq('user_id', _uid)
          .maybeSingle();
      if (row == null) return const GenderVerification();
      return GenderVerification.fromMap(row);
    } catch (_) {
      // Table not applied yet: treat as no request.
      return const GenderVerification();
    }
  }

  Future<String> uploadIdImage({required XFile file, required String side}) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return 'demo/gender-$side.webp';
    }
    final compressor.CompressedImage compressed = await compressor.compressForUpload(file);
    final Uint8List bytes = compressed.bytes;
    final String ext = compressed.extension;
    final String mime = compressed.mimeType;
    final String path = '$_uid/gender-$side-${DateTime.now().millisecondsSinceEpoch}.$ext';
    try {
      await _db.storage.from('documents').uploadBinary(
            path,
            bytes,
            fileOptions: sb.FileOptions(contentType: mime, upsert: true),
          );
      return path;
    } catch (error, stack) {
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }

  Future<void> submit({
    required String gender,
    required String idFrontPath,
    String? idBackPath,
    String? selfiePath,
  }) async {
    if (_demo) {
      final AppUser? user = DemoStore.instance.sessionUser;
      if (user != null) {
        DemoStore.instance.sessionUser = user.copyWith(gender: gender);
      }
      return;
    }
    try {
      await _db.rpc('submit_gender_verification', params: <String, dynamic>{
        'p_gender': gender,
        'p_id_front': idFrontPath,
        'p_id_back': idBackPath,
        'p_selfie': selfiePath,
      });
    } catch (error, stack) {
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }
}
