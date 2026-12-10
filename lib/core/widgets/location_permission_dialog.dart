import 'package:geolocator/geolocator.dart' show LocationPermission;
import 'package:material_ui/material_ui.dart';

import '../services/location_service.dart';

/// Makes sure the app may read the device location, and sends the rider to the
/// screen that can actually fix a refusal.
///
/// * granted → returns `true`;
/// * GPS switch off → offers the system location settings;
/// * permanently denied → offers the app's own settings page;
/// * merely denied → returns `false`; the next tap shows the system prompt.
Future<bool> ensureLocationAccess(
  BuildContext context,
  LocationService service,
) async {
  if (await service.hasPermission()) return true;

  final bool serviceOn = await service.isServiceEnabled();
  final bool permanentlyDenied =
      await service.permission() == LocationPermission.deniedForever;
  if (!context.mounted) return false;
  if (serviceOn && !permanentlyDenied) return false;

  final bool? open = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      key: const ValueKey<String>('location-permission-dialog'),
      title: Text(serviceOn ? 'صلاحية الموقع مرفوضة' : 'خدمة الموقع مغلقة'),
      content: Text(
        serviceOn
            ? 'صلاحية الموقع مرفوضة لهذا التطبيق. افتح الإعدادات وامنح «توصّلني» '
                'صلاحية الموقع، وسنكمل بعد عودتك.'
            : 'خدمة الموقع (GPS) مغلقة على هاتفك. فعّلها من إعدادات الموقع، '
                'وسنكمل بعد عودتك.',
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('location-permission-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey<String>('location-permission-settings'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(serviceOn ? 'فتح الإعدادات' : 'فتح إعدادات الموقع'),
        ),
      ],
    ),
  );
  if (open != true || !context.mounted) return false;

  final bool opened = serviceOn
      ? await service.openAppSettings()
      : await service.openLocationSettings();
  if (!opened) return false;
  return service.isGranted();
}
