import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../domain/entities/ride_request.dart';

/// Route planner for the rider home: only the launch point and the hand-over
/// point are shown until the rider asks for more. Each extra stop then becomes
/// its own numbered row (3rd, 4th …) that can be re-picked or removed, instead
/// of being hidden behind a counter.
class RoutePlannerCard extends StatelessWidget {
  const RoutePlannerCard({
    super.key,
    required this.pickup,
    required this.dropoff,
    required this.stops,
    required this.onPickup,
    required this.onDropoff,
    required this.onEditStop,
    required this.onRemoveStop,
    required this.onAddStop,
    required this.onClearDropoff,
    required this.onFavourite,
    required this.favourite,
    this.maxStops = 4,
  });

  final String pickup;
  final String? dropoff;

  /// Extra stops after the hand-over point: index 0 is the 3rd point of the
  /// route, index 1 the 4th, and so on.
  final List<GeoPoint> stops;

  final VoidCallback onPickup;
  final VoidCallback onDropoff;
  final ValueChanged<int> onEditStop;
  final ValueChanged<int> onRemoveStop;
  final VoidCallback onAddStop;
  final VoidCallback onClearDropoff;
  final VoidCallback onFavourite;
  final bool favourite;

  /// Upper bound on the extra stops a single ride can carry.
  final int maxStops;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool hasDropoff = dropoff?.isNotEmpty == true;
    final int nextSlot = stops.length + 3;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.alt_route_rounded, size: 17, color: AppColors.primary),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  'مسار الرحلة',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (stops.isNotEmpty)
                StatusBadge(
                  label: '${stops.length + 2} نقاط',
                  icon: Icons.pin_drop_outlined,
                  color: AppColors.info,
                ),
            ],
          ),
          AppSpacing.h4,
          _RoutePoint(
            color: AppColors.accent,
            icon: Icons.trip_origin_rounded,
            label: 'نقطة الانطلاق',
            value: pickup.isEmpty ? 'جارٍ تحديد موقعك…' : pickup,
            muted: pickup.isEmpty,
            onTap: onPickup,
            trailing: IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onFavourite,
              tooltip: 'المفضلة',
              icon: Icon(
                favourite ? Icons.star_rounded : Icons.star_border_rounded,
                color: AppColors.warning,
              ),
            ),
          ),
          for (int index = 0; index < stops.length; index++) ...<Widget>[
            _RouteConnector(color: theme.dividerColor),
            _RoutePoint(
              color: AppColors.info,
              index: index + 3,
              label: 'المحطة ${routePointOrdinal(index + 3)}',
              value: stops[index].address,
              onTap: () => onEditStop(index),
              trailing: IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => onRemoveStop(index),
                tooltip: 'حذف المحطة',
                icon: Icon(Icons.close_rounded, size: 18, color: theme.hintColor),
              ),
            ),
          ],
          _RouteConnector(color: theme.dividerColor),
          _RoutePoint(
            color: AppColors.danger,
            icon: Icons.flag_rounded,
            label: 'نقطة التسليم',
            value: hasDropoff ? dropoff! : 'اختر نقطة التسليم',
            muted: !hasDropoff,
            onTap: onDropoff,
            trailing: hasDropoff
                ? IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: onClearDropoff,
                    tooltip: 'مسح نقطة التسليم',
                    icon: Icon(Icons.close_rounded, size: 18, color: theme.hintColor),
                  )
                : Icon(Icons.chevron_left_rounded, color: theme.hintColor),
          ),
          if (stops.length < maxStops) ...<Widget>[
            AppSpacing.h8,
            OutlinedButton(
              onPressed: hasDropoff ? onAddStop : null,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(42),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                side: BorderSide(
                  color: hasDropoff
                      ? AppColors.primary.withValues(alpha: 0.45)
                      : theme.dividerColor,
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.add_location_alt_outlined, size: 18),
                  AppSpacing.w8,
                  Flexible(
                    child: Text(
                      'إضافة وجهة أخرى',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            AppSpacing.h4,
            Text(
              hasDropoff
                  ? 'تُضاف كتوقف ${routePointOrdinal(nextSlot)} في نفس الرحلة.'
                  : 'حدّد نقطة التسليم أولًا لتتمكن من إضافة توقفات.',
              maxLines: 2,
              style: theme.textTheme.labelSmall?.copyWith(color: theme.hintColor),
            ),
          ],
        ],
      ),
    );
  }
}

/// One row of the route timeline: a colored dot (or the stop's number) on the
/// leading edge, the address in the middle, and the row action at the end.
class _RoutePoint extends StatelessWidget {
  const _RoutePoint({
    required this.color,
    required this.label,
    required this.value,
    required this.onTap,
    required this.trailing,
    this.icon,
    this.index,
    this.muted = false,
  });

  final Color color;
  final String label;
  final String value;
  final VoidCallback onTap;
  final Widget trailing;
  final IconData? icon;

  /// Position of an extra stop on the route (3 = the third point).
  final int? index;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int? index = this.index;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: <Widget>[
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Center(
                child: index == null
                    ? Icon(icon, size: 15, color: color)
                    : Text(
                        '$index',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
              ),
            ),
            AppSpacing.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: theme.hintColor),
                  ),
                  Text(
                    value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: muted ? theme.hintColor : null,
                    ),
                  ),
                ],
              ),
            ),
            trailing,
          ],
        ),
      ),
    );
  }
}

/// Vertical line between two route points, aligned with the dot column.
class _RouteConnector extends StatelessWidget {
  const _RouteConnector({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 13),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(width: 2, height: 10, color: color),
      ),
    );
  }
}

/// Arabic ordinal of a route point: 3 → الثالثة (used for stops 3, 4 …).
String routePointOrdinal(int number) {
  const List<String> ordinals = <String>[
    '',
    'الأولى',
    'الثانية',
    'الثالثة',
    'الرابعة',
    'الخامسة',
    'السادسة',
    'السابعة',
    'الثامنة',
    'التاسعة',
    'العاشرة',
  ];
  if (number >= 1 && number < ordinals.length) return ordinals[number];
  return '$number';
}
