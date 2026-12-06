import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../services/location_service.dart';

/// Makes sure the app may read the device location, and gives the rider a way
/// out of every failure instead of a dead-end «لم يسمح بالوصول إلى الموقع».
///
/// * granted              → returns `true` immediately;
/// * denied               → «نحتاج إذن الموقع…» with «السماح» (asks again);
/// * permanentlyDenied    → «تم رفض إذن الموقع…» with «فتح الإعدادات»;
/// * serviceDisabled      → «خدمة الموقع مغلقة…» with «فتح الإعدادات».
///
/// Returns `true` only when the permission is actually granted afterwards.
Future<bool> ensureLocationAccess(BuildContext context, LocationService service) async {
  for (int attempt = 0; attempt < 2; attempt++) {
    final LocationAccess access = await service.requestAccess();
    if (!context.mounted) return false;
    switch (access) {
      case LocationAccess.granted:
        return true;
      case LocationAccess.permanentlyDenied:
        return _openSettings(context, service, serviceOff: false);
      case LocationAccess.serviceDisabled:
        return _openSettings(context, service, serviceOff: true);
      case LocationAccess.denied:
        final bool retry = await _askAllow(context);
        if (!retry) return false;
    }
  }
  if (!context.mounted) return false;
  return service.isGranted();
}

Future<bool> _askAllow(BuildContext context) async {
  final bool? allow = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      key: const ValueKey<String>('location-permission-dialog'),
      title: const Text('إذن الموقع مطلوب'),
      content: const Text('نحتاج إذن الموقع لتحديد موقعك على الخريطة. هل تسمح؟'),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('location-permission-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey<String>('location-permission-allow'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('السماح'),
        ),
      ],
    ),
  );
  return allow ?? false;
}

Future<bool> _openSettings(
  BuildContext context,
  LocationService service, {
  required bool serviceOff,
}) async {
  final bool? open = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      key: const ValueKey<String>('location-settings-dialog'),
      title: Text(serviceOff ? 'خدمة الموقع مغلقة' : 'تم رفض إذن الموقع'),
      content: Text(
        serviceOff
            ? 'فعّل خدمة الموقع من إعدادات الجهاز ثم أعد المحاولة.'
            : 'تم رفض إذن الموقع. يرجى فتح الإعدادات وتفعيل الموقع للتطبيق.',
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('location-settings-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey<String>('location-settings-open'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('فتح الإعدادات'),
        ),
      ],
    ),
  );
  if (open != true) return false;
  await Geolocator.openAppSettings();
  return service.isGranted();
}
