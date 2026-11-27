import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

// Web by default; native implementations replace it when dart:io is available.
import 'image_compressor_web.dart' if (dart.library.io) 'image_compressor_io.dart' as impl;

/// Compresses a picked image before upload (quality 70, max 1600px) on native,
/// and returns the picked bytes unchanged on web where the browser already
/// hands over a reasonably sized file.
Future<Uint8List> compressForUpload(XFile file) => impl.compressImage(file);
