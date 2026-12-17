import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

// Web by default; native implementations replace it when dart:io is available.
import 'image_compressor_web.dart' if (dart.library.io) 'image_compressor_io.dart' as impl;

/// Compresses a picked image before upload (quality 70, max 1600px) on native,
/// and returns the picked bytes unchanged on web where the browser already
/// hands over a reasonably sized file.
Future<Uint8List> compressForUpload(XFile file) => impl.compressImage(file);

/// File extension to use for the uploaded bytes (webp on native, original on web).
String imageExtension(XFile file) => impl.imageExtension(file);

/// Mime type to use for the uploaded bytes.
String imageMimeType(XFile file) => impl.imageMimeType(file);

/// Maps a file extension to a mime type.
String mimeTypeForExtension(String ext) {
  switch (ext.toLowerCase()) {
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
