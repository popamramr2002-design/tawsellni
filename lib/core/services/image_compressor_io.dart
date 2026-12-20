import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';

import 'image_compressor.dart' show CompressedImage;

/// JPEG/WebP compression with a hard cap on the long edge. Re-encoding strips
/// EXIF/location metadata, which is the privacy goal. Returns the original
/// bytes only when every compression attempt fails, reporting their real
/// extension/mime so the upload content-type always matches the bytes.
Future<CompressedImage> compressImage(XFile file) async {
  // Primary pass: WebP (smaller, keeps quality).
  try {
    final XFile? compressed = await FlutterImageCompress.compressAndGetFile(
      file.path,
      '${Directory.systemTemp.path}/tawsellni-${DateTime.now().millisecondsSinceEpoch}.webp',
      format: CompressFormat.webp,
      quality: 75,
      minWidth: 1600,
      minHeight: 1600,
    );
    if (compressed != null) {
      return CompressedImage(
        bytes: await compressed.readAsBytes(),
        extension: 'webp',
        mimeType: 'image/webp',
      );
    }
  } catch (_) {
    // Compression is an optimisation; try the next format.
  }

  // Second pass: JPEG re-encode. This still strips EXIF metadata even when
  // the WebP encoder is unavailable on the device.
  try {
    final XFile? compressed = await FlutterImageCompress.compressAndGetFile(
      file.path,
      '${Directory.systemTemp.path}/tawsellni-${DateTime.now().millisecondsSinceEpoch}.jpg',
      format: CompressFormat.jpeg,
      quality: 80,
      minWidth: 1600,
      minHeight: 1600,
    );
    if (compressed != null) {
      return CompressedImage(
        bytes: await compressed.readAsBytes(),
        extension: 'jpg',
        mimeType: 'image/jpeg',
      );
    }
  } catch (_) {
    // Fall through to the original bytes below.
  }

  // Last resort: keep the original bytes so an upload never blocks a captain.
  // These bytes may still carry EXIF metadata; the two passes above are what
  // strip it in the normal case.
  final String ext = _originalExtension(file);
  return CompressedImage(
    bytes: await file.readAsBytes(),
    extension: ext,
    mimeType: _mimeTypeForExtension(ext, file.mimeType),
  );
}

String _originalExtension(XFile file) {
  final String name = file.name;
  final int dot = name.lastIndexOf('.');
  if (dot >= 0 && dot < name.length - 1) {
    return name.substring(dot + 1).toLowerCase();
  }
  final String? mime = file.mimeType;
  if (mime != null && mime.contains('/')) {
    return mime.split('/').last.toLowerCase();
  }
  return 'jpg';
}

String _mimeTypeForExtension(String ext, String? fallbackMime) {
  if (fallbackMime != null && fallbackMime.isNotEmpty) return fallbackMime;
  switch (ext) {
    case 'png':
      return 'image/png';
    case 'gif':
      return 'image/gif';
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