import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_text_styles.dart';

import '../../features/rider_orders/domain/entities/ride_request.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Marker glyph for a vehicle label, shared by the map and the tracking card.
IconData vehicleIconFor(String? label) {
  final String value = (label ?? '').toLowerCase();
  if (value.contains('موتوسيكل') ||
      value.contains('سكوتر') ||
      value.contains('دراجة')) {
    return Icons.two_wheeler_rounded;
  }
  if (value.contains('تروسيكل') || value.contains('توك توك')) {
    return Icons.electric_rickshaw_rounded;
  }
  if (value.contains('نقل') || value.contains('شاحنة') || value.contains('فان')) {
    return Icons.local_shipping_rounded;
  }
  return Icons.local_taxi_rounded;
}

/// Real, interactive map built on OpenStreetMap tiles with flutter_map.
///
/// Free and key-less: works on web, Android and iOS with pan/zoom and tap-to-pick
/// coordinates. Tiles are © OpenStreetMap contributors.
class MapCanvas extends StatefulWidget {
  /// Whether the tile layer keeps its own on-disk cache.
  ///
  /// On a phone it does, and that is what makes a map load on a bad line.
  /// A widget test has no platform, so the cache's first `path_provider` call
  /// throws `MissingPluginException` from an async gap and takes the whole
  /// suite down with it — which is why every golden turns it off before it
  /// pumps a screen with a map on it.
  static bool tileCaching = true;

  const MapCanvas({
    super.key,
    this.pickup,
    this.dropoff,
    this.captain,
    this.stops = const <GeoPoint>[],
    this.route = const <GeoPoint>[],
    this.height = 220,
    this.interactive = true,
    this.onTap,
    this.borderRadius = AppRadius.mdAll,
    this.vehicleIcon = Icons.local_taxi_rounded,
    this.zoom = 13,
  });

  final GeoPoint? pickup;
  final GeoPoint? dropoff;
  final ({double lat, double lng})? captain;
  final List<GeoPoint> stops;

  /// Decoded Directions polyline; when empty the pickup → stops → drop chain is
  /// used.
  final List<GeoPoint> route;
  final double height;
  final bool interactive;
  final ValueChanged<GeoPoint>? onTap;
  final BorderRadius borderRadius;
  final IconData vehicleIcon;

  /// Zoom used when there is nothing to fit (for example a single pickup pin).
  final double zoom;

  @override
  State<MapCanvas> createState() => _MapCanvasState();
}

class _MapCanvasState extends State<MapCanvas> {
  final MapController _controller = MapController();
  bool _ready = false;

  LatLng get _center {
    final GeoPoint? p = widget.pickup;
    if (p == null) return const LatLng(30.0444, 31.2357);
    final GeoPoint? d = widget.dropoff;
    if (d == null) return LatLng(p.lat, p.lng);
    return LatLng((p.lat + d.lat) / 2, (p.lng + d.lng) / 2);
  }

  List<LatLng> get _routePoints {
    final List<GeoPoint> points = <GeoPoint>[
      if (widget.pickup != null) widget.pickup!,
      ...widget.stops,
      if (widget.dropoff != null) widget.dropoff!,
    ];
    final List<GeoPoint> source =
        widget.route.isNotEmpty ? widget.route : points;
    return source
        .where((GeoPoint point) => point.isValid)
        .map((GeoPoint point) => LatLng(point.lat, point.lng))
        .toList();
  }

  void _fit() {
    if (!_ready) return;
    final List<LatLng> points = _routePoints;
    if (points.length < 2) return;
    final LatLngBounds bounds = LatLngBounds.fromPoints(points);
    _controller.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        // A marker is 64 tall and anchored *above* its point, so a 48px pad
        // left the far pin hanging out of the top edge — on the finished-trip
        // record the destination was a red sliver cut by the card. The top pad
        // is the marker's own height plus a breath; the bottom only has to
        // clear the label under the dot.
        padding: const EdgeInsets.fromLTRB(48, 72, 48, 28),
        maxZoom: 16,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant MapCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool changed = oldWidget.pickup != widget.pickup ||
        oldWidget.dropoff != widget.dropoff ||
        oldWidget.stops.length != widget.stops.length ||
        oldWidget.route.length != widget.route.length;
    if (changed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
    }
    // A single moving pin (the picker's search result or tap) is not a route:
    // `_fit` has nothing to fit, so centre the camera on it instead of leaving
    // the rider staring at a different part of the city.
    final GeoPoint? pin = widget.pickup;
    if (oldWidget.pickup != widget.pickup &&
        widget.dropoff == null &&
        pin != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_ready) return;
        _controller.move(LatLng(pin.lat, pin.lng), widget.zoom);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Marker> markers = <Marker>[
      if (widget.pickup != null)
        _marker(
          widget.pickup!,
          _MapDot(
            color: AppColors.primary,
            icon: Icons.trip_origin_rounded,
            label: 'الالتقاء',
          ),
        ),
      for (int i = 0; i < widget.stops.length; i++)
        _marker(
          widget.stops[i],
          _MapDot(
            color: AppColors.warning,
            label: '${i + 1}',
            child: Text(
              '${i + 1}',
              style: const TextStyle(
                fontFamily: AppTextStyles.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      if (widget.dropoff != null)
        _marker(
          widget.dropoff!,
          _MapDot(color: AppColors.danger, icon: Icons.place_rounded),
        ),
      if (widget.captain != null && widget.captain!.lat != 0)
        _marker(
          GeoPoint(lat: widget.captain!.lat, lng: widget.captain!.lng),
          _MapDot(color: AppColors.accent, icon: widget.vehicleIcon),
        ),
    ];

    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: Stack(
          children: <Widget>[
            FlutterMap(
              mapController: _controller,
              options: MapOptions(
                initialCenter: _center,
                initialZoom: widget.zoom,
                minZoom: 3,
                maxZoom: 19,
                onMapReady: () {
                  _ready = true;
                  WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
                },
                interactionOptions: InteractionOptions(
                  flags: widget.interactive
                      ? InteractiveFlag.all
                      : InteractiveFlag.none,
                ),
                onTap: widget.onTap == null
                    ? null
                    : (TapPosition position, LatLng point) => widget.onTap!(
                          GeoPoint(
                            lat: point.latitude,
                            lng: point.longitude,
                          ),
                        ),
              ),
              children: <Widget>[
                TileLayer(
                  // Key-less tiles. CARTO's raster basemaps now require an API
                  // key and answer keyless requests with an «API KEY REQUIRED»
                  // watermark, which is what the rider saw instead of streets.
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.tawsellni.app',
                  maxNativeZoom: 19,
                  tileProvider: NetworkTileProvider(
                    cachingProvider: MapCanvas.tileCaching
                        ? null
                        : const DisabledMapCachingProvider(),
                  ),
                ),
                if (_routePoints.length >= 2)
                  PolylineLayer(
                    polylines: <Polyline>[
                      Polyline(
                        points: _routePoints,
                        strokeWidth: 5,
                        color: AppColors.primary,
                        borderStrokeWidth: 1.5,
                        borderColor: Colors.white70,
                      ),
                    ],
                  ),
                MarkerLayer(markers: markers),
              ],
            ),
            if (widget.interactive)
              Positioned(
                left: 8,
                bottom: 26,
                child: Column(
                  children: <Widget>[
                    _ZoomButton(
                      icon: Icons.add_rounded,
                      onTap: () => _controller.move(
                        _controller.camera.center,
                        _controller.camera.zoom + 1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _ZoomButton(
                      icon: Icons.remove_rounded,
                      onTap: () => _controller.move(
                        _controller.camera.center,
                        _controller.camera.zoom - 1,
                      ),
                    ),
                  ],
                ),
              ),
            Positioned(
              bottom: 4,
              right: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.92),
                  borderRadius: AppRadius.pillAll,
                ),
                child: Text(
                  '© OpenStreetMap contributors',
                  // Attribution is a licence requirement, so it has to be
                  // readable: light label text on a white pill was 1.15:1.
                  style: theme.textTheme.labelSmall
                      ?.copyWith(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Marker _marker(GeoPoint point, Widget child) => Marker(
        point: LatLng(point.lat, point.lng),
        // Wider and taller than the old 46×60: the label under the dot is Arabic
        // at the 12px floor now, and at 46 wide it wrapped onto three lines and
        // pushed the marker out of its own box. One line, ellipsis, and a box
        // measured for it.
        width: 120,
        height: 64,
        alignment: Alignment.topCenter,
        // `alignment` puts the whole 120×64 box above the point, and the box is
        // taller than the dot: a Column of `mainAxisSize.min` then sat at the
        // *top* of it and left 32 empty pixels between the pin and its own
        // coordinate. On the finished-trip record that read as a red pin
        // floating above the end of the route line. Hugging the bottom puts the
        // pin (or the label under it) on the point.
        child: Align(alignment: Alignment.bottomCenter, child: child),
      );
}

class _MapDot extends StatelessWidget {
  const _MapDot({required this.color, this.icon, this.label, this.child});

  final Color color;
  final IconData? icon;
  final String? label;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Colors.black26,
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: child ??
              Icon(icon ?? Icons.place_rounded, color: Colors.white, size: 18),
        ),
        if (label != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: AppRadius.pillAll,
            ),
            child: Text(
              label!,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 12),
            ),
          ),
      ],
    );
  }
}

class _ZoomButton extends StatelessWidget {
  const _ZoomButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 32, height: 32, child: Icon(icon, size: 18)),
      ),
    );
  }
}
