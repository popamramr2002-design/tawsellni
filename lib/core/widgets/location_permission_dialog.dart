import 'package:geolocator/geolocator.dart' show LocationPermission;
import 'package:material_ui/material_ui.dart';

import '../errors/app_exception.dart';
import '../l10n/locale_controller.dart';
import '../services/location_service.dart';
import 'app_widgets.dart';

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
  try {
    return await _ensureLocationAccess(context, service);
  } catch (error, stack) {
    // The permission could not be read. Saying "refused" would send the rider to
    // a settings screen for a permission they may already have granted, so the
    // cause is what the rider gets.
    final AppException failure =
        AppException.from(error, stack: stack, operation: 'location_permission_read');
    if (context.mounted) {
      showAppSnack(context, AppErrors.message(failure, context.l10n), error: true);
    }
    return false;
  }
}

Future<bool> _ensureLocationAccess(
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
            ? 'صلاحية الموقع مرفوضة لهذا التطبيق. افتح الإعدادات وامنح «عمهم» '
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
