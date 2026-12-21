import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/di/app_providers.dart';
import '../../../../core/errors/app_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../domain/entities/captain_models.dart';
import '../providers/captain_providers.dart';

/// Before a captain goes online, one verified vehicle must be active.
///
/// - no vehicle -> a clear message and no switch;
/// - one verified vehicle -> it becomes active automatically;
/// - several -> the captain picks the one to work with now.
Future<bool> ensureActiveVehicle(BuildContext context, WidgetRef ref) async {
  try {
    final List<VehicleInfo> vehicles =
        await ref.read(documentsRepositoryProvider).vehicles();
    if (!context.mounted) return false;
    final List<VehicleInfo> verified =
        vehicles.where((VehicleInfo vehicle) => vehicle.verified).toList();
    if (vehicles.isEmpty) {
      showAppSnack(context, 'أضف مركبة أولاً من «بيانات المركبة» ثم انتظر اعتمادها.', error: true);
      return false;
    }
    if (verified.isEmpty) {
      showAppSnack(context, 'لا توجد مركبة معتمدة. انتظر مراجعة الإدارة أولاً.', error: true);
      return false;
    }

    VehicleInfo selected = verified.firstWhere(
      (VehicleInfo vehicle) => vehicle.isActive,
      orElse: () => verified.first,
    );

    if (verified.length > 1) {
      final VehicleInfo? picked = await showModalBottomSheet<VehicleInfo>(
        context: context,
        showDragHandle: true,
        builder: (BuildContext sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: AppSpacing.page,
                child: Text(
                  'اختر المركبة التي تعمل بها الآن',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              for (final VehicleInfo vehicle in verified)
                ListTile(
                  key: ValueKey<String>('active-vehicle-${vehicle.id}'),
                  leading: Icon(
                    vehicle.type == 'scooter'
                        ? Icons.two_wheeler_rounded
                        : Icons.directions_car_rounded,
                    color: AppColors.primary,
                  ),
                  title: Text(vehicle.summary),
                  subtitle: Text('${vehicle.typeLabel} • ${vehicle.color}'),
                  trailing: vehicle.isActive
                      ? Icon(Icons.check_circle_rounded, color: AppColors.accent)
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(vehicle),
                ),
              AppSpacing.h8,
            ],
          ),
        ),
      );
      if (!context.mounted || picked == null) return false;
      selected = picked;
    }

    await ref.read(documentsRepositoryProvider).setActiveVehicle(selected.id);
    ref.invalidate(captainVehiclesProvider);
    ref.invalidate(captainProfileProvider);
    if (context.mounted) {
      showAppSnack(context, 'المركبة النشطة: ${selected.summary}');
    }
    return true;
  } catch (error) {
    if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
    return false;
  }
}
