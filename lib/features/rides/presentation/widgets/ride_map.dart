import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/map_canvas.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../../domain/entities/ride_models.dart';
import '../../providers/ride_providers.dart';

/// The booking/tracking map.
///
/// Real OpenStreetMap tiles through the shared [MapCanvas] when
/// [mapTilesEnabledProvider] is on; a schematic fallback (pins + car glyph on
/// the brand gradient) when tiles are switched off — offline, no data budget, or
/// a widget test, where a tile request would only ever fail.
class RideMap extends ConsumerWidget {
  const RideMap({
    super.key,
    required this.from,
    this.to,
    this.captain,
    this.height = 200,
    this.vehicleIcon = Icons.local_taxi_rounded,
    this.interactive = false,
  });

  static const String fallbackKey = 'ride-map-fallback';

  final RidePlace from;
  final RidePlace? to;
  final RideCaptain? captain;
  final double height;
  final IconData vehicleIcon;
  final bool interactive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool tiles = ref.watch(mapTilesEnabledProvider);
    final GeoPoint? origin = from.isEmpty ? null : GeoPoint(lat: from.lat, lng: from.lng, address: from.label);
    final GeoPoint? destination =
        to == null || to!.isEmpty ? null : GeoPoint(lat: to!.lat, lng: to!.lng, address: to!.label);
    final ({double lat, double lng})? driver =
        captain != null && captain!.hasPosition ? (lat: captain!.lat!, lng: captain!.lng!) : null;

    if (tiles) {
      return Semantics(
        label: 'خريطة الرحلة',
        child: ClipRRect(
          borderRadius: AppRadius.lgAll,
          child: MapCanvas(
            key: const ValueKey<String>('ride-map'),
            pickup: origin,
            dropoff: destination,
            captain: driver,
            height: height,
            interactive: interactive,
            vehicleIcon: vehicleIcon,
          ),
        ),
      );
    }

    return Semantics(
      label: 'خريطة الرحلة',
      child: Container(
        key: const ValueKey<String>(fallbackKey),
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: AppRadius.lgAll,
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: <Color>[
              AppColors.primary.withValues(alpha: 0.92),
              AppColors.primaryDeep,
            ],
          ),
        ),
        child: Stack(
          children: <Widget>[
            PositionedDirectional(
              start: AppSpacing.s20,
              top: AppSpacing.s20,
              child: _Pin(icon: Icons.trip_origin_rounded, label: from.isEmpty ? 'من' : from.label),
            ),
            PositionedDirectional(
              end: AppSpacing.s20,
              bottom: AppSpacing.s20,
              child: _Pin(
                icon: Icons.place_rounded,
                label: to == null || to!.isEmpty ? 'إلى' : to!.label,
                alignEnd: true,
              ),
            ),
            if (captain != null)
              Center(
                child: Icon(vehicleIcon, color: Colors.white.withValues(alpha: 0.9), size: 34),
              ),
          ],
        ),
      ),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({required this.icon, required this.label, this.alignEnd = false});

  final IconData icon;
  final String label;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (alignEnd) const SizedBox(width: 4),
        Container(
          padding: const EdgeInsets.all(6),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: AppRadius.pillAll,
          ),
          child: Icon(icon, size: 16, color: AppColors.primary),
        ),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 160),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption11(Colors.white),
          ),
        ),
      ],
    );
  }
}
