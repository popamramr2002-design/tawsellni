import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

// Web by default; native implementations replace it when dart:io is available.
import 'image_compressor_web.dart' if (dart.library.io) 'image_compressor_io.dart' as impl;

/// The bytes produced by [compressForUpload] together with the extension and
/// mime type that actually describe those bytes. Keeping the three together
/// prevents the "webp label on jpeg bytes" mismatch that the old split
/// functions could produce on the compression-fallback path.
class CompressedImage {
  const CompressedImage({
    required this.bytes,
    required this.extension,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String extension;
  final String mimeType;
}

/// Compresses a picked image before upload. On native targets this re-encodes
/// to WebP (stripping EXIF metadata in the process); on web the browser bytes
/// are kept as-is. The returned [CompressedImage] always reports an
/// extension/mime pair that matches [CompressedImage.bytes].
Future<CompressedImage> compressForUpload(XFile file) => impl.compressImage(file);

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