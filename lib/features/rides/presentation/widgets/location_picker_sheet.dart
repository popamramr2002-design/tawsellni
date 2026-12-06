import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/ux_strings.dart';
import '../../../../core/network/supabase_providers.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/saved_places_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/buttons.dart';
import '../../../../core/widgets/location_permission_dialog.dart';
import '../../../auth/presentation/providers/auth_controller.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../../data/address_search_service.dart';
import '../../domain/entities/ride_models.dart';
import '../../providers/ride_providers.dart';

/// Kept so existing call sites (`mode:`) keep compiling.
///
/// The picker is map-only now: the tier is detected from the chosen
/// coordinates, so the rider no longer picks «داخل/خارج المدينة» up front.
enum LocationPickerMode { any, intra, inter }

/// Opens the map picker and returns the chosen place, or `null` on dismiss.
///
/// One surface: a search field that focuses on open and suggests addresses
/// after three letters, a full map whose centre pin is dragged to adjust the
/// spot, the rider's saved places as shortcuts, and one confirm button.
Future<RidePlace?> showRideLocationPicker(
  BuildContext context, {
  required String title,
  LocationPickerMode mode = LocationPickerMode.any,
  RidePlace? origin,
}) {
  return showModalBottomSheet<RidePlace>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => _LocationPickerSheet(title: title, origin: origin),
  );
}

class _LocationPickerSheet extends ConsumerStatefulWidget {
  const _LocationPickerSheet({required this.title, this.origin});

  final String title;
  final RidePlace? origin;

  @override
  ConsumerState<_LocationPickerSheet> createState() => _LocationPickerSheetState();
}

class _LocationPickerSheetState extends ConsumerState<_LocationPickerSheet> {
  final MapController _mapController = MapController();
  final TextEditingController _search = TextEditingController();
  final AddressSearchService _searchService = AddressSearchService();

  /// Bound to the signed-in rider so favourites live in `saved_places`; the
  /// device cache inside the service keeps them usable offline.
  SavedPlacesService get _savedPlaces => SavedPlacesService(
        client: ref.read(supabaseClientProvider),
        userId: ref.read(currentUserProvider)?.id,
      );

  Timer? _searchDebounce;
  Timer? _pinDebounce;

  List<SearchResult> _results = const <SearchResult>[];
  List<SavedPlace> _favorites = const <SavedPlace>[];

  GeoPoint? _pinned;
  String _address = '';
  bool _searching = false;
  bool _locating = false;
  bool _mapReady = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    final RidePlace? origin = widget.origin;
    if (origin != null && !origin.isEmpty) {
      _pinned = GeoPoint(lat: origin.lat, lng: origin.lng, address: origin.label);
      _address = origin.label;
    }
    _loadFavorites();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _pinDebounce?.cancel();
    _search.dispose();
    _searchService.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    final List<SavedPlace> places = await _savedPlaces.load();
    if (!mounted) return;
    setState(() => _favorites = places);
  }

  LatLng get _initialCenter {
    final GeoPoint? pin = _pinned;
    if (pin != null) return LatLng(pin.lat, pin.lng);
    return const LatLng(30.0444, 31.2357);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('location-picker-sheet'),
      height: MediaQuery.sizeOf(context).height * 0.92,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppSpacing.s24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.s20,
            right: AppSpacing.s20,
            top: AppSpacing.s12,
            bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.s12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              AppSpacing.h8,
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      widget.title.isEmpty
                          ? UxStrings.of(context, 'picker_title')
                          : widget.title,
                      key: const ValueKey<String>('picker-title'),
                      style: AppTextStyles.h3(AppColors.textPrimary),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('picker-close'),
                    tooltip: UxStrings.of(context, 'picker_close'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              _searchField(),
              if (_results.isNotEmpty) ..._resultsList(),
              if (_results.isEmpty && _notice != null) ...<Widget>[
                AppSpacing.h8,
                Text(
                  _notice!,
                  key: const ValueKey<String>('picker-notice'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
              AppSpacing.h8,
              _favoritesBar(),
              AppSpacing.h8,
              Expanded(child: _mapStack()),
              AppSpacing.h8,
              _pinLabel(),
              AppSpacing.h8,
              PrimaryButton(
                label: UxStrings.of(context, 'picker_confirm'),
                icon: Icons.check_rounded,
                enabled: _pinned != null,
                loading: _locating,
                onPressed: _confirm,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      key: const ValueKey<String>('picker-search'),
      controller: _search,
      autofocus: true,
      textInputAction: TextInputAction.search,
      onChanged: _onQueryChanged,
      onSubmitted: (String value) {
        if (value.trim().length >= 3) _runSearch(value.trim());
      },
      decoration: InputDecoration(
        hintText: UxStrings.of(context, 'picker_search_hint'),
        helperText: _results.isEmpty ? UxStrings.of(context, 'picker_search_help') : null,
        helperMaxLines: 2,
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _searching
            ? const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : (_search.text.isEmpty
                ? null
                : IconButton(
                    key: const ValueKey<String>('picker-search-clear'),
                    onPressed: () {
                      _search.clear();
                      _onQueryChanged('');
                    },
                    icon: const Icon(Icons.close_rounded, size: 18),
                  )),
        filled: true,
        fillColor: AppColors.surfaceMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }

  List<Widget> _resultsList() => <Widget>[
        AppSpacing.h8,
        Container(
          constraints: const BoxConstraints(maxHeight: 168),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(12),
          ),
          child: ListView.separated(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: _results.length,
            separatorBuilder: (BuildContext context, int index) => const Divider(height: 1),
            itemBuilder: (BuildContext context, int index) {
              final SearchResult result = _results[index];
              final String title = result.displayName.isEmpty
                  ? '${result.lat.toStringAsFixed(4)}, ${result.lng.toStringAsFixed(4)}'
                  : result.displayName;
              return ListTile(
                key: ValueKey<String>('picker-result-$index'),
                dense: true,
                leading: const Icon(Icons.place_rounded, size: 18),
                title: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body13(AppColors.textPrimary),
                ),
                onTap: () => _selectResult(result),
              );
            },
          ),
        ),
      ];

  Widget _favoritesBar() {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: ActionChip(
              key: const ValueKey<String>('picker-add-favorite'),
              avatar: const Icon(Icons.bookmark_add_outlined, size: 16),
              label: Text(UxStrings.of(context, 'picker_add_favorite')),
              onPressed: _addFavorite,
            ),
          ),
          for (final SavedPlace place in _favorites)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ActionChip(
                key: ValueKey<String>('picker-favorite-${place.label}'),
                avatar: Icon(
                  place.label == SavedPlacesService.homeLabel
                      ? Icons.home_rounded
                      : Icons.work_rounded,
                  size: 16,
                ),
                label: Text(place.label),
                onPressed: () => _useSavedPlace(place),
              ),
            ),
        ],
      ),
    );
  }

  Widget _mapStack() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        children: <Widget>[
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _initialCenter,
              initialZoom: _pinned == null ? 13 : 16,
              minZoom: 3,
              maxZoom: 19,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all),
              onMapReady: () => _mapReady = true,
              onPositionChanged: (MapCamera camera, bool hasGesture) {
                if (hasGesture) _onMapMoved(camera.center);
              },
            ),
            children: <Widget>[
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.tawsila.app',
                maxNativeZoom: 19,
              ),
            ],
          ),
          const IgnorePointer(child: Center(child: _CenterPin())),
          Positioned(
            right: 10,
            bottom: 10,
            child: FloatingActionButton.small(
              key: const ValueKey<String>('picker-my-location'),
              heroTag: 'picker-my-location',
              tooltip: UxStrings.of(context, 'picker_my_location'),
              onPressed: _locating ? null : _useCurrentLocation,
              child: _locating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pinLabel() {
    final GeoPoint? pin = _pinned;
    final String text = pin == null
        ? UxStrings.of(context, 'picker_pin_hint')
        : (_address.trim().isEmpty
            ? '${pin.lat.toStringAsFixed(5)}, ${pin.lng.toStringAsFixed(5)}'
            : _address.trim());
    return Row(
      children: <Widget>[
        Icon(
          Icons.push_pin_rounded,
          size: 16,
          color: pin == null ? AppColors.textTertiary : AppColors.primary,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            key: const ValueKey<String>('picker-pin-label'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
        ),
      ],
    );
  }

  void _onQueryChanged(String value) {
    _searchDebounce?.cancel();
    final String query = value.trim();
    if (query.length < 3) {
      setState(() {
        _results = const <SearchResult>[];
        _searching = false;
        _notice = null;
      });
      return;
    }
    setState(() => _notice = null);
    _searchDebounce = Timer(const Duration(milliseconds: 450), () => _runSearch(query));
  }

  Future<void> _runSearch(String query) async {
    if (!mounted) return;
    setState(() {
      _searching = true;
      _notice = null;
    });
    List<SearchResult> results = const <SearchResult>[];
    try {
      results = await _searchService.searchOnce(query);
    } catch (_) {
      results = const <SearchResult>[];
    }
    if (!mounted) return;
    setState(() {
      _searching = false;
      _results = results;
      if (results.isEmpty) _notice = UxStrings.of(context, 'picker_no_results');
    });
  }

  void _selectResult(SearchResult result) {
    FocusScope.of(context).unfocus();
    final String label = result.displayName.isEmpty
        ? '${result.lat.toStringAsFixed(5)}, ${result.lng.toStringAsFixed(5)}'
        : result.displayName;
    setState(() {
      _results = const <SearchResult>[];
      _notice = null;
      _pinned = GeoPoint(lat: result.lat, lng: result.lng, address: label);
      _address = label;
    });
    _search.text = label;
    _search.selection = TextSelection.collapsed(offset: label.length);
    if (_mapReady) _mapController.move(LatLng(result.lat, result.lng), 16);
  }

  void _useSavedPlace(SavedPlace place) {
    FocusScope.of(context).unfocus();
    final String label = place.address.trim().isEmpty ? place.label : place.address;
    setState(() {
      _pinned = GeoPoint(lat: place.lat, lng: place.lng, address: label);
      _address = label;
      _results = const <SearchResult>[];
      _notice = null;
    });
    _search.text = label;
    if (_mapReady) _mapController.move(LatLng(place.lat, place.lng), 16);
  }

  void _onMapMoved(LatLng center) {
    final GeoPoint point = GeoPoint(lat: center.latitude, lng: center.longitude, address: _address);
    setState(() {
      _pinned = point;
      _notice = null;
    });
    _pinDebounce?.cancel();
    _pinDebounce = Timer(const Duration(milliseconds: 700), () => _describe(point));
  }

  Future<void> _describe(GeoPoint point) async {
    try {
      final String address =
          await ref.read(locationServiceProvider).reverseGeocode(point.lat, point.lng);
      if (!mounted || address.trim().isEmpty) return;
      setState(() {
        _address = address;
        final GeoPoint? pinned = _pinned;
        if (pinned != null) {
          _pinned = GeoPoint(lat: pinned.lat, lng: pinned.lng, address: address);
        }
      });
    } catch (_) {
      // Coordinates are still a valid pick when reverse geocoding fails.
    }
  }

  Future<void> _useCurrentLocation() async {
    setState(() {
      _locating = true;
      _notice = null;
    });
    final LocationService service = ref.read(locationServiceProvider);
    final bool allowed = await ensureLocationAccess(context, service);
    if (!mounted) return;
    if (!allowed) {
      setState(() {
        _locating = false;
        _notice = UxStrings.of(context, 'picker_location_failed');
      });
      return;
    }
    try {
      final GeoPoint point = await service.currentPosition();
      if (!mounted) return;
      setState(() {
        _locating = false;
        _pinned = point;
        _address = point.address;
        _notice = null;
      });
      _search.text = point.address;
      if (_mapReady) _mapController.move(LatLng(point.lat, point.lng), 16);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locating = false;
        _notice = UxStrings.of(context, 'picker_location_failed');
      });
    }
  }

  Future<void> _addFavorite() async {
    final GeoPoint? point = _pinned;
    if (point == null) {
      setState(() => _notice = UxStrings.of(context, 'picker_pin_hint'));
      return;
    }
    final TextEditingController controller = TextEditingController();
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const ValueKey<String>('picker-favorite-dialog'),
        title: Text(UxStrings.of(context, 'picker_favorite_name')),
        content: TextField(
          key: const ValueKey<String>('picker-favorite-name'),
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText:
                '${UxStrings.of(context, 'picker_home')} / ${UxStrings.of(context, 'picker_work')}',
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('picker-favorite-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(UxStrings.of(context, 'picker_cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('picker-favorite-save'),
            onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(UxStrings.of(context, 'picker_save')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || name == null) return;
    final String label = name.isEmpty ? UxStrings.of(context, 'picker_favorite_new') : name;
    final List<SavedPlace> places = await _savedPlaces.upsert(
      SavedPlace(label: label, lat: point.lat, lng: point.lng, address: _address),
    );
    if (!mounted) return;
    setState(() {
      _favorites = places;
      _notice = UxStrings.of(context, 'picker_favorite_saved');
    });
  }

  void _confirm() {
    final GeoPoint? point = _pinned;
    if (point == null) return;
    final String label = _address.trim().isEmpty
        ? '${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}'
        : _address.trim();
    Navigator.of(context).pop(RidePlace(label: label, lat: point.lat, lng: point.lng));
  }
}

/// The pin that sits under the centre of the map: the rider pans the map, not
/// the pin, so the chosen point is always exactly what the crosshair covers.
class _CenterPin extends StatelessWidget {
  const _CenterPin();

  @override
  Widget build(BuildContext context) {
    return FractionalTranslation(
      translation: const Offset(0, -0.5),
      child: Icon(
        Icons.location_on_rounded,
        size: 44,
        color: AppColors.primary,
        shadows: const <Shadow>[
          Shadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
    );
  }
}
