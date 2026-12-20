import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import 'image_compressor.dart' show CompressedImage;

/// On web the browser hands over the picked bytes unchanged (it already
/// resized). We keep the original format and report its real mime type so the
/// upload path and content-type agree with the bytes.
Future<CompressedImage> compressImage(XFile file) async {
  final Uint8List bytes = await file.readAsBytes();
  final String ext = _extension(file);
  return CompressedImage(
    bytes: bytes,
    extension: ext,
    mimeType: _mime(file, ext),
  );
}

String _extension(XFile file) {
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

String _mime(XFile file, String ext) {
  final String? mime = file.mimeType;
  if (mime != null && mime.isNotEmpty) return mime;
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