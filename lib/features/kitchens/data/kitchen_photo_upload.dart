import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/environment.dart';
import '../../../core/network/supabase_providers.dart';

/// Picks one photo from the gallery and puts it in the public kitchen bucket,
/// returning its public URL — or null if she cancelled, or the app is running
/// without a backend.
///
/// A random name, never the file's own: the bucket is public to read, and a
/// photo called `sanaa-kitchen.jpg` would carry her name into a URL that anyone
/// can open. The extension is clamped to the four types the bucket accepts, so
/// the declared content type and the stored object always agree.
///
/// [folder] keeps the flows apart inside the one bucket: `applications/` for the
/// form she fills to open a kitchen, `portraits/`, and `changes/` for a photo
/// she swaps in later from her settings.
Future<String?> pickAndUploadKitchenPhoto(
  WidgetRef ref, {
  required String folder,
  double maxWidth = 1600,
}) async {
  final XFile? picked = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    imageQuality: 80,
    maxWidth: maxWidth,
  );
  if (picked == null) return null;
  final Uint8List bytes = await picked.readAsBytes();
  if (!EnvironmentConfig.useBackend) return null;
  final SupabaseClient? client = ref.read(supabaseClientProvider);
  if (client == null) return null;
  final String rawExtension =
      picked.name.contains('.') ? picked.name.split('.').last.toLowerCase() : 'jpg';
  final String extension =
      <String>['jpg', 'jpeg', 'png', 'webp'].contains(rawExtension) ? rawExtension : 'jpg';
  final String contentType = switch (extension) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    _ => 'image/jpeg',
  };
  final String path = '$folder/${const Uuid().v4()}.$extension';
  await client.storage.from('kitchen-photos').uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(upsert: false, contentType: contentType),
      );
  return client.storage.from('kitchen-photos').getPublicUrl(path);
}
