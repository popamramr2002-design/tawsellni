import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/environment.dart';
import '../../../core/network/supabase_providers.dart';
import 'photo_upload.dart';

/// Picks one photo from the gallery and stores it as two copies, returning the
/// public URL every screen reads — or null if she cancelled, or the app is
/// running without a backend.
///
/// The photo is picked at full size and nothing shrinks it on the way in: the
/// original goes to the private `kitchen-originals` bucket with its EXIF and its
/// position intact, and the copy customers see is the 1600 px JPEG made from it.
/// See `photo_upload.dart` for both halves.
///
/// A random name, never the file's own: the public bucket is readable, and a
/// photo called `sanaa-kitchen.jpg` would carry her name into a URL that anyone
/// can open.
///
/// [folder] is a storage path that a policy already allows: `applications/`
/// for the form she fills before she has an account, and `kitchens/<id>/` for a
/// photo she swaps in later from her settings.
Future<String?> pickAndUploadKitchenPhoto(
  WidgetRef ref, {
  required String folder,
  String ownerKind = 'kitchen',
  String? ownerId,
}) async {
  final XFile? picked = await ImagePicker().pickImage(
    source: ImageSource.gallery,
  );
  if (picked == null) return null;
  final Uint8List bytes = await picked.readAsBytes();
  if (!EnvironmentConfig.useBackend) return null;
  final SupabaseClient? client = ref.read(supabaseClientProvider);
  if (client == null) return null;
  final String extension =
      originalPhotoExtension(picked.name, mimeType: picked.mimeType);
  final UploadedPhoto uploaded = await uploadPhotoWithOriginal(
    client: client,
    originalBytes: bytes,
    extension: extension,
    contentType: originalPhotoContentType(extension),
    folder: folder,
    ownerKind: ownerKind,
    ownerId: ownerId,
  );
  return uploaded.publicUrl;
}
