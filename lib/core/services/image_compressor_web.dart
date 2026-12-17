import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// On web the browser hands over the picked bytes unchanged (it already
/// resized). We keep the original format and report its real mime type so the
/// upload path and content-type agree with the bytes.
Future<Uint8List> compressImage(XFile file) => file.readAsBytes();

String imageExtension(XFile file) {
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

String imageMimeType(XFile file) {
  final String? mime = file.mimeType;
  if (mime != null && mime.isNotEmpty) return mime;
  return 'image/jpeg';
}
