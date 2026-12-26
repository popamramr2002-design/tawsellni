import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/media/photo_metadata.dart';

/// The bucket only an admin can read: the photo exactly as the phone wrote it.
const String kOriginalPhotoBucket = 'kitchen-originals';

/// The bucket every screen reads: the smaller copy with no metadata in it.
const String kPublicPhotoBucket = 'kitchen-photos';

/// Long edge of the copy a customer sees.
const int kPublicCopyLongestEdge = 1600;

/// JPEG quality of that copy. It is a fresh encode, so the EXIF — and with it the
/// position — is gone by construction.
const int kPublicCopyQuality = 80;

/// One photo, both copies, and what the phone said about it.
class UploadedPhoto {
  const UploadedPhoto({
    required this.publicUrl,
    required this.originalPath,
    this.lat,
    this.lon,
  });

  /// The public copy's URL — what a screen shows and what the row stores.
  final String publicUrl;

  /// The object path inside [kOriginalPhotoBucket]. Never a URL: the original is
  /// private and only an admin mints a short-lived link to it.
  final String originalPath;

  final double? lat;
  final double? lon;
}

/// Builds the copy customers see: [kPublicCopyLongestEdge] px on the long edge,
/// JPEG, no EXIF.
///
/// The long edge is what is capped, not the width: a portrait photo capped by
/// width alone stays 2133 px tall on a 4:3 camera.
Future<Uint8List> buildPublicCopy(
  Uint8List original, {
  PhotoMetadata? metadata,
}) async {
  final PhotoMetadata meta = metadata ?? readPhotoMetadata(original);
  final int? width = meta.width;
  final int? height = meta.height;

  int minWidth = kPublicCopyLongestEdge;
  int minHeight = kPublicCopyLongestEdge;
  if (width != null && height != null && width > 0 && height > 0) {
    final int longest = math.max(width, height);
    if (longest > kPublicCopyLongestEdge) {
      final double scale = kPublicCopyLongestEdge / longest;
      minWidth = math.max(1, (width * scale).round());
      minHeight = math.max(1, (height * scale).round());
    } else {
      // Already small enough: keep its own size rather than upscaling it.
      minWidth = width;
      minHeight = height;
    }
  }

  final Uint8List copy = await FlutterImageCompress.compressWithList(
    original,
    minWidth: minWidth,
    minHeight: minHeight,
    quality: kPublicCopyQuality,
    format: CompressFormat.jpeg,
    keepExif: false,
  );
  if (copy.isEmpty) {
    throw StateError('public_copy_failed');
  }
  return copy;
}

/// Uploads a photo twice and records where both copies are.
///
/// 1. the original, untouched, to the private bucket;
/// 2. a 1600 px JPEG with no metadata to the public bucket every screen reads;
/// 3. one row naming both, with the position the phone recorded.
///
/// The public copy is made once, here. No screen ever builds it again.
Future<UploadedPhoto> uploadPhotoWithOriginal({
  required SupabaseClient client,
  required Uint8List originalBytes,
  required String extension,
  required String contentType,
  required String folder,
  required String ownerKind,
  String? ownerId,
}) async {
  if (originalBytes.isEmpty) {
    throw StateError('empty_photo');
  }

  final PhotoMetadata metadata = readPhotoMetadata(originalBytes);
  final Uint8List publicCopy = await buildPublicCopy(
    originalBytes,
    metadata: metadata,
  );

  final String originalPath = '$folder/${const Uuid().v4()}.$extension';
  await client.storage.from(kOriginalPhotoBucket).uploadBinary(
        originalPath,
        originalBytes,
        fileOptions: FileOptions(upsert: false, contentType: contentType),
      );

  final String publicPath = '$folder/${const Uuid().v4()}.jpg';
  await client.storage.from(kPublicPhotoBucket).uploadBinary(
        publicPath,
        publicCopy,
        fileOptions: const FileOptions(upsert: false, contentType: 'image/jpeg'),
      );
  final String publicUrl =
      client.storage.from(kPublicPhotoBucket).getPublicUrl(publicPath);

  try {
    await client.rpc('record_photo_original', params: <String, dynamic>{
      'p_public_url': publicUrl,
      'p_original_path': originalPath,
      'p_owner_kind': ownerKind,
      'p_owner_id': ownerId,
      'p_lat': metadata.lat,
      'p_lon': metadata.lon,
      'p_taken_at': metadata.takenAt?.toIso8601String(),
      'p_width': metadata.width,
      'p_height': metadata.height,
      'p_bytes': originalBytes.length,
    });
  } catch (error, stack) {
    // The photo is uploaded and usable; only its record is missing. That is
    // shown to the admin as "no original recorded", never guessed at.
    debugPrint('record_photo_original failed: $error\n$stack');
  }

  return UploadedPhoto(
    publicUrl: publicUrl,
    originalPath: originalPath,
    lat: metadata.lat,
    lon: metadata.lon,
  );
}

/// The file's own extension, clamped to the image types both buckets accept.
String originalPhotoExtension(String name, {String? mimeType}) {
  final int dot = name.lastIndexOf('.');
  if (dot >= 0 && dot < name.length - 1) {
    final String ext = name.substring(dot + 1).toLowerCase();
    if (const <String>['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'].contains(ext)) {
      return ext == 'jpeg' ? 'jpg' : ext;
    }
  }
  if (mimeType != null && mimeType.contains('/')) {
    final String fromMime = mimeType.split('/').last.toLowerCase();
    if (const <String>['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif']
        .contains(fromMime)) {
      return fromMime == 'jpeg' ? 'jpg' : fromMime;
    }
  }
  return 'jpg';
}

/// The content type that matches [extension].
String originalPhotoContentType(String extension) {
  switch (extension.toLowerCase()) {
    case 'png':
      return 'image/png';
    case 'webp':
      return 'image/webp';
    case 'heic':
      return 'image/heic';
    case 'heif':
      return 'image/heif';
    default:
      return 'image/jpeg';
  }
}
