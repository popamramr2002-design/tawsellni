import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';

/// JPEG compression with a hard cap on the long edge; returns the original
/// bytes if compression fails so an upload never blocks a captain.
Future<Uint8List> compressImage(XFile file) async {
  try {
    final XFile? compressed = await FlutterImageCompress.compressAndGetFile(
      file.path,
      '${Directory.systemTemp.path}/tawsellni-${DateTime.now().millisecondsSinceEpoch}.webp',
      format: CompressFormat.webp,
      quality: 75,
      minWidth: 1600,
      minHeight: 1600,
    );
    if (compressed != null) return await compressed.readAsBytes();
  } catch (_) {
    // Compression is an optimisation; fall back to the original file.
  }
  return file.readAsBytes();
}

String imageExtension(XFile file) => 'webp';

String imageMimeType(XFile file) => 'image/webp';
