import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// Browsers already resize before handing the file to Dart, so the bytes are
/// uploaded as picked. The storage bucket still enforces the 5MB limit.
Future<Uint8List> compressImage(XFile file) => file.readAsBytes();
