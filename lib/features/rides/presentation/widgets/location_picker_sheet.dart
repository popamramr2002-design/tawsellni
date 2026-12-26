import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show LocationPermission;
import 'package:material_ui/material_ui.dart';

import '../../../../core/errors/app_exception.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/lifecycle/resume_listener.dart';
import '../../../../core/logic/tier_detector.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/widgets/tier_badge.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/buttons.dart';
import '../../../../core/widgets/map_canvas.dart';
import 'package:tawsellni/features/rides/data/address_search_service.dart';
import '../../../profile/data/address_book_store.dart';
import '../../../profile/domain/entities/delivery_address.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../../data/ride_zone_settings.dart';
import '../../domain/entities/ride_models.dart';
import '../../providers/ride_providers.dart';
import '../../../../core/format/numbers.dart';

/// The sentence the picker shows when it has no name for a point.
///
/// It is a display fallback for a pin line, **not an address**. The address form
/// reads it back and must treat it as nothing: a street field holding this
/// sentence is a lie the customer saves and a captain drives to. Kept here so
/// both screens compare against one value instead of two literals.
const String kUnnamedPlaceLabel = 'موقع على الخريطة';

/// What the picker may offer.
///
/// Kept so existing callers (rides, shipping) compile unchanged; the picker is
/// map-only now, so the mode no longer hides any part of the screen.
enum LocationPickerMode { any, intra, inter }

/// Opens the location picker and returns the chosen place, or `null` on dismiss.
///
/// One view: a search field that looks up what the customer asks for when they
/// ask (no suggestions while typing — the public Nominatim forbids client-side
/// autocomplete), the OpenStreetMap canvas, the pin, and the saved addresses the
/// rider already stored (one tap drops the pin on them).
Future<RidePlace?> showRideLocationPicker(
  BuildContext context, {
  required String title,
  LocationPickerMode mode = LocationPickerMode.any,
  RidePlace? origin,
  AddressSearchService? searchService,
}) {
  return showModalBottomSheet<RidePlace>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => _LocationPickerSheet(
        title: title, mode: mode, origin: origin, searchService: searchService),
  );
}

class _LocationPickerSheet extends ConsumerStatefulWidget {
  const _LocationPickerSheet({
    required this.title,
    required this.mode,
    this.origin,
    this.searchService,
  });

  final String title;
  final LocationPickerMode mode;
  final RidePlace? origin;
  final AddressSearchService? searchService;

  @override
  ConsumerState<_LocationPickerSheet> createState() =>
      _LocationPickerSheetState();
}

class _LocationPickerSheetState extends ConsumerState<_LocationPickerSheet> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  late final AddressSearchService _searchService;
  late final ResumeListener _resume;

  /// The pin dropped on the map (or picked from a search result).
  GeoPoint? _pinned;
  String _pinnedAddress = '';
  bool _approximate = false;
  bool _searching = false;
  bool _locating = false;
  String? _error;
  List<SearchResult> _results = const <SearchResult>[];

  /// `true` while waiting for the rider to come back from system Settings.
  bool _awaitingSettings = false;

  @override
  void initState() {
    super.initState();
    _searchService = widget.searchService ?? AddressSearchService();
    // Returning from Settings must re-check the permission instead of leaving
    // the rider on a stale «مرفوض» message: `_onResumed` continues the flow.
    _resume = ResumeListener(onResume: _onResumed).attach();
  }

  @override
  void dispose() {
    _resume.detach();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onResumed() {
    if (!mounted || !_awaitingSettings) return;
    _awaitingSettings = false;
    unawaited(_resumeAfterSettings());
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('location-picker-sheet'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(AppSpacing.s24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.s20,
            right: AppSpacing.s20,
            bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.s20,
            top: AppSpacing.s12,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                AppSpacing.h16,
                Text(
                  widget.title,
                  key: const ValueKey<String>('picker-title'),
                  style: AppTextStyles.h3(AppColors.textPrimary),
                ),
                AppSpacing.h12,
                _searchField(),
                if (_searching) ...<Widget>[
                  AppSpacing.h8,
                  const LinearProgressIndicator(minHeight: 2),
                ],
                if (_results.isNotEmpty) ...<Widget>[
                  AppSpacing.h8,
                  _resultsList(),
                ],
                AppSpacing.h12,
                MapCanvas(
                  key: const ValueKey<String>('picker-map'),
                  pickup: _pinned,
                  height: 300,
                  zoom: _pinned == null ? 12 : 16,
                  onTap: _pinPoint,
                ),
                AppSpacing.h8,
                _pinLine(),
                if (_pinned != null && widget.origin != null && !widget.origin!.isEmpty) ...<Widget>[
                  AppSpacing.h8,
                  _zoneHint(widget.origin!, _pinned!),
                ],
                if (_error != null) ...<Widget>[
                  AppSpacing.h8,
                  Text(
                    _error!,
                    key: const ValueKey<String>('picker-location-error'),
                    style: AppTextStyles.caption11(AppColors.danger),
                  ),
                ],
                AppSpacing.h12,
                SecondaryButton(
                  label: 'استخدام موقعي الحالي',
                  icon: Icons.my_location_rounded,
                  onPressed: _locating ? null : _useCurrentLocation,
                ),
                AppSpacing.h8,
                SecondaryButton(
                  key: const ValueKey<String>('picker-saved-places'),
                  label: 'عرض المواقع المحفوظة',
                  icon: Icons.bookmark_rounded,
                  onPressed: _openSavedPlaces,
                ),
                AppSpacing.h12,
                PrimaryButton(
                  label: 'تأكيد الموقع',
                  icon: Icons.check_rounded,
                  enabled: _pinned != null,
                  loading: _locating,
                  onPressed: _pinned == null ? null : _confirmPin,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _searchField() => AppTextField(
        fieldKey: const ValueKey<String>('picker-map-search'),
        controller: _search,
        focusNode: _searchFocus,
        autofocus: true,
        hint: 'ابحث عن شارع أو مكان…',
        prefixIcon: Icons.search_rounded,
        textInputAction: TextInputAction.search,
        onChanged: _onQueryChanged,
        onSubmitted: _submitSearch,
      );

  Widget _resultsList() => Column(
        children: <Widget>[
          for (int i = 0; i < _results.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: AppCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                onTap: () => _pinResult(_results[i]),
                child: Row(
                  key: ValueKey<String>('picker-map-result-nominatim-$i'),
                  children: <Widget>[
                    const Icon(Icons.place_rounded, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _labelOf(_results[i]),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body13(),
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded, size: 18),
                  ],
                ),
              ),
            ),
        ],
      );

  /// Shows how far the pinned point is from the trip's other end, and which
  /// zone it falls in (inside the city / between neighbourhoods / between
  /// governorates). The wording and distance limits come from the admin's
  /// `ride_zones` row, so the rider sees the same rule the fare uses.
  Widget _zoneHint(RidePlace origin, GeoPoint pinned) {
    final RidePlace target = RidePlace(
      label: _pinnedAddress.isEmpty ? origin.label : _pinnedAddress,
      lat: pinned.lat,
      lng: pinned.lng,
    );
    final RideTier tier = detectTier(origin.asLocation, target.asLocation);
    final double km = distanceKm(origin.asLocation, target.asLocation);
    return Container(
      key: const ValueKey<String>('picker-zone'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: AppRadius.mdAll,
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.straighten_rounded, size: 16, color: AppColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              context.l10n.t('rideDistanceKm', <String, Object?>{
                'km': km.fmt(1),
              }),
              style: AppTextStyles.caption11(AppColors.primaryDeep),
            ),
          ),
          TierBadge.tier(
            tier,
            label: RideZoneSettings.labelFor(tier),
            compact: true,
            animate: false,
          ),
        ],
      ),
    );
  }

  Widget _pinLine() {
    final GeoPoint? point = _pinned;
    return Row(
      children: <Widget>[
        Icon(
          Icons.push_pin_rounded,
          size: 16,
          color: point == null ? AppColors.textTertiary : AppColors.primary,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            point == null
                ? 'لم يتم وضع الدبوس بعد — ابحث أو اضغط على الخريطة.'
                : (_pinnedAddress.isEmpty
                    ? kUnnamedPlaceLabel
                    : (_approximate ? '$_pinnedAddress (تقديري)' : _pinnedAddress)),
            key: const ValueKey<String>('picker-map-pin-label'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
        ),
      ],
    );
  }

  String _labelOf(SearchResult result) => result.displayName.isEmpty
      ? kUnnamedPlaceLabel
      : result.displayName;

  /// Typing does nothing but clear a stale list.
  ///
  /// The search used to fire 700 ms after the third character — autocomplete
  /// against a donated server whose usage policy forbids it outright: «Auto-
  /// complete search... you must not implement such a service on the client side
  /// using the API». The penalty is not the search box; it is the block, which
  /// would take the reverse lookups with it and put every saved address back to
  /// no text and no pin. So the customer asks: type, then the keyboard's search
  /// key, one request, results.
  void _onQueryChanged(String value) {
    final String query = value.trim();
    if (query.length < 3 && (_results.isNotEmpty || _searching)) {
      setState(() {
        _results = const <SearchResult>[];
        _searching = false;
      });
    }
  }

  void _submitSearch(String value) {
    final String query = value.trim();
    if (query.length < 3) return;
    unawaited(_runSearch(query));
  }

  Future<void> _runSearch(String query) async {
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final List<SearchResult> found = await _searchService.searchOnce(query);
      if (!mounted) return;
      setState(() {
        _searching = false;
        _results = found.take(6).toList(growable: false);
        if (found.isEmpty) {
          _error = 'لا نتائج لهذا البحث — حرّك الخريطة واضغط على المكان.';
        }
      });
    } catch (error, stack) {
      if (!mounted) return;
      final AppException failure =
          AppException.from(error, stack: stack, operation: 'address_search');
      setState(() {
        _searching = false;
        _results = const <SearchResult>[];
        // Name the cause when there is one; keep the instruction when the
        // failure is one we cannot classify.
        _error = failure.code == 'unknown'
            ? 'تعذّر البحث الآن — حرّك الخريطة واضغط على المكان.'
            : AppErrors.message(failure, context.l10n);
      });
    }
  }

  Future<void> _pinResult(SearchResult result) async {
    _searchFocus.unfocus();
    final String label = _labelOf(result);
    setState(() {
      _results = const <SearchResult>[];
      _error = null;
      _pinned = GeoPoint(lat: result.lat, lng: result.lng, address: label);
      _pinnedAddress = label;
      _approximate = false;
    });
    if (result.displayName.isNotEmpty) _search.text = result.displayName;
    await _describe(GeoPoint(lat: result.lat, lng: result.lng));
  }

  Future<void> _pinPoint(GeoPoint point) async {
    _searchFocus.unfocus();
    setState(() {
      _results = const <SearchResult>[];
      _error = null;
      _pinned = point;
      _pinnedAddress = point.address;
      _approximate = false;
    });
    await _describe(point);
  }

  /// Opens the saved addresses («العناوين المحفوظة») and drops the pin on the
  /// chosen one. See [_pinSavedAddress].
  ///
  /// The list is the account's address book — the same one «العناوين المحفوظة»
  /// edits and the checkout preselects from. It used to read
  /// `savedAddressesProvider`, a local-only list that nothing has written since
  /// the address book moved to `AddressBookController`, so this sheet told a
  /// rider with saved addresses that they had none.
  Future<void> _openSavedPlaces() async {
    List<DeliveryAddress> saved = ref.read(addressBookProvider);
    if (saved.isEmpty) {
      // The first load may still be in flight, or it failed while the device was
      // offline. Ask once more before deciding the book is empty.
      await ref.read(addressBookProvider.notifier).reload();
      if (!mounted) return;
      saved = ref.read(addressBookProvider);
    }
    if (saved.isEmpty) {
      setState(() {
        _error =
            'لا توجد عناوين محفوظة — أضفها من «العناوين المحفوظة» في حسابك.';
      });
      return;
    }
    _searchFocus.unfocus();
    final DeliveryAddress? choice = await showModalBottomSheet<DeliveryAddress>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) =>
          _SavedPlacesSheet(addresses: saved),
    );
    if (choice == null || !mounted) return;
    await _pinSavedAddress(choice);
  }

  /// Drops the pin on a saved address.
  ///
  /// The stored coordinates go straight to the map, so the pin lands where the
  /// rider saved it and no network call is needed. Only an entry written by an
  /// older build has no coordinates; its text is then geocoded as a fallback.
  Future<void> _pinSavedAddress(DeliveryAddress address) async {
    final double? lat = address.lat;
    final double? lng = address.lng;
    final String savedLabel =
        address.oneLine.trim().isEmpty ? address.label : address.oneLine;

    if (lat != null && lng != null) {
      setState(() {
        _searching = false;
        _results = const <SearchResult>[];
        _error = null;
        _pinned = GeoPoint(lat: lat, lng: lng, address: savedLabel);
        _pinnedAddress = savedLabel;
        _approximate = false;
        _search.text = savedLabel;
      });
      return;
    }

    final String query = savedLabel.trim().isEmpty ? address.label : savedLabel;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final List<SearchResult> found = await _searchService.searchOnce(query);
      if (!mounted) return;
      if (found.isEmpty) {
        setState(() {
          _searching = false;
          _error =
              'تعذّر تحديد «${address.label}» على الخريطة — حرّك الدبوس يدويًا.';
        });
        return;
      }
      final SearchResult first = found.first;
      final String label =
          first.displayName.isEmpty ? savedLabel : first.displayName;
      setState(() {
        _searching = false;
        _results = const <SearchResult>[];
        _pinned = GeoPoint(lat: first.lat, lng: first.lng, address: label);
        _pinnedAddress = label;
        _approximate = false;
        _search.text = label;
      });
    } catch (error, stack) {
      if (!mounted) return;
      final AppException failure =
          AppException.from(error, stack: stack, operation: 'saved_address_load');
      setState(() {
        _searching = false;
        _error = failure.code == 'unknown'
            ? 'تعذّر تحميل «${address.label}» الآن — حرّك الدبوس على الخريطة.'
            : AppErrors.message(failure, context.l10n);
      });
    }
  }

  /// Reverse-geocodes the pin so the booking shows a street, not a pair of
  /// numbers. A failed lookup keeps the coordinates and the label already on
  /// screen, and never blocks the pick.
  ///
  /// It asks [LocationService.reverseGeocodeOrNull], not `reverseGeocode`:
  /// that one answers «موقع على الخريطة» when the lookup fails, which then
  /// overwrote the address the rider had just picked from the search list.
  Future<void> _describe(GeoPoint point) async {
    // OpenStreetMap first: it needs no key and works in a browser, and on the
    // served build the device geocoder answered nothing at all. The device
    // geocoder is the fallback — it knows local names Nominatim sometimes does
    // not, and it is the only one of the two that works with no network.
    String? address = await _searchService.reverseOnce(point.lat, point.lng);
    address ??= await ref
        .read(locationServiceProvider)
        .reverseGeocodeOrNull(point.lat, point.lng);
    if (!mounted || address == null || address.trim().isEmpty) return;
    setState(() {
      _pinnedAddress = address!.trim();
      _approximate = false;
    });
  }

  void _confirmPin() {
    final GeoPoint point = _pinned!;
    Navigator.of(context).pop(
      RidePlace(
        label: _pinnedAddress.isEmpty ? kUnnamedPlaceLabel : _pinnedAddress,
        lat: point.lat,
        lng: point.lng,
      ),
    );
  }

  void _useCurrentLocation() {
    setState(() {
      _locating = true;
      _error = null;
    });
    unawaited(_locate());
  }

  /// Asks for the location permission and pins the device position.
  ///
  /// Each refusal state needs its own screen, and sending all of them to the
  /// app's settings page is what left the rider on a page with no location
  /// option: the GPS switch is not there. See [_explainRefusal].
  Future<void> _locate({bool recheck = false}) async {
    final LocationService service = ref.read(locationServiceProvider);
    bool allowed;
    try {
      allowed =
          recheck ? await service.isReady() : await service.hasPermission();
    } catch (error, stack) {
      // The permission could not be read at all. Guessing "not allowed" and then
      // explaining a refusal is how a rider ends up in Settings for a permission
      // she already gave, so the cause is what she gets.
      if (!mounted) return;
      setState(() {
        _locating = false;
        _error = AppErrors.message(
          AppException.from(error, stack: stack, operation: 'location_permission_read'),
          context.l10n,
        );
      });
      return;
    }
    if (!mounted) return;

    if (!allowed) {
      setState(() {
        _locating = false;
        _error = null;
      });
      await _explainRefusal(service);
      return;
    }

    setState(() => _locating = true);
    try {
      final GeoPoint position = await service.currentPosition();
      String address = position.address;
      try {
        address = await service.reverseGeocode(position.lat, position.lng);
      } catch (_) {
        address = position.address;
      }
      if (!mounted) return;
      setState(() {
        _locating = false;
        _pinned =
            GeoPoint(lat: position.lat, lng: position.lng, address: address);
        _pinnedAddress = address;
      });
    } catch (error, stack) {
      if (!mounted) return;
      final AppException failure =
          AppException.from(error, stack: stack, operation: 'current_position');
      setState(() {
        _locating = false;
        _error = failure.code == 'unknown'
            ? 'تعذّر تحديد موقعك الآن. ابحث عن المكان أو حرّك الخريطة.'
            : AppErrors.message(failure, context.l10n);
      });
    }
  }

  /// Picks the screen that can actually fix the refusal:
  ///  * GPS switch off → the system location settings, which hold that switch;
  ///  * permanently denied → the app's own settings page;
  ///  * merely denied → nothing to open, because the system prompt answers the
  ///    next tap. Opening Settings here is what produced the request → Settings
  ///    → request loop.
  Future<void> _explainRefusal(LocationService service) async {
    final bool serviceOn;
    final LocationPermission permission;
    try {
      serviceOn = await service.isServiceEnabled();
      permission = await service.permission();
    } catch (error, stack) {
      // Neither "the GPS switch is off" nor "the permission is refused" can be
      // claimed without these two answers, and both are wrong advice.
      if (!mounted) return;
      setState(() {
        _locating = false;
        _error = AppErrors.message(
          AppException.from(error, stack: stack, operation: 'location_state_read'),
          context.l10n,
        );
      });
      return;
    }
    if (!mounted) return;

    // On the web the permission belongs to the browser, not to the app: there is
    // no settings page to open (`openAppSettings` is a no-op there), so the
    // «فتح الإعدادات» advice below lands the rider back on «لم يتم تفعيل الموقع
    // بعد» with nothing changed. The browser's own site permission is the only
    // thing that can be changed, so that is what the sentence names.
    if (kIsWeb) {
      await _showWebPermissionNotice();
      if (!mounted) return;
      setState(() {
        _locating = false;
        _error = 'المتصفح يمنع الموقع لهذا الموقع. اسمح بالموقع من رمز القفل '
            'أو إعدادات الموقع بجوار العنوان، ثم اضغط «استخدام موقعي الحالي».';
      });
      return;
    }

    if (!serviceOn) {
      final bool open = await _askForSettings(
        title: 'خدمة الموقع مغلقة',
        message: 'خدمة الموقع (GPS) مغلقة على هاتفك. اضغط «فتح إعدادات الموقع» '
            'وفعّلها، وسنكمل تلقائيًا بعد عودتك.',
        action: 'فتح إعدادات الموقع',
      );
      if (!mounted || !open) return;
      await _openSettings(service, locationSettings: true);
      return;
    }

    if (permission == LocationPermission.deniedForever) {
      final bool open = await _askForSettings(
        title: 'صلاحية الموقع مرفوضة',
        message: 'صلاحية الموقع مرفوضة لهذا التطبيق. اضغط «فتح الإعدادات» '
            'وامنح «عمهم» صلاحية الموقع، وسنكمل تلقائيًا بعد عودتك.',
        action: 'فتح الإعدادات',
      );
      if (!mounted || !open) return;
      await _openSettings(service, locationSettings: false);
      return;
    }

    final bool? allow = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const ValueKey<String>('picker-location-permission-dialog'),
        title: const Text('نحتاج إذن الموقع'),
        content: const Text(
          'نحتاج إذن الموقع لتحديد موقعك الحالي. اضغط «السماح» لمنح الإذن.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: const ValueKey<String>('picker-location-permission-allow'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('السماح'),
          ),
        ],
      ),
    );
    if (allow != true || !mounted) return;
    // Request the permission now; the system prompt shows on the first tap.
    try {
      await service.hasPermission();
    } catch (_) {
      // Ignore — the re-check below decides what happens next.
    }
    if (!mounted) return;
    final bool granted = await service.isGranted();
    if (granted) {
      await _locate(recheck: true);
    } else {
      setState(() {
        _locating = false;
        _error =
            'لم يُمنح إذن الموقع بعد. اضغط «استخدام موقعي الحالي» لإظهار نافذة الإذن.';
      });
    }
  }

  Future<void> _openSettings(
    LocationService service, {
    required bool locationSettings,
  }) async {
    _awaitingSettings = true;
    bool opened = false;
    try {
      opened = locationSettings
          ? await service.openLocationSettings()
          : await service.openAppSettings();
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      // Nothing to open: re-check straight away instead of waiting forever.
      _awaitingSettings = false;
      unawaited(_resumeAfterSettings());
    }
  }

  /// Runs when the rider is back from Settings: re-checks the permission *and*
  /// the GPS switch, and pins the position when both are on. When they are not,
  /// the rider gets a message — the dialog is not reopened, so there is no loop.
  Future<void> _resumeAfterSettings() async {
    final LocationService service = ref.read(locationServiceProvider);
    bool ready = false;
    Object? readFailure;
    StackTrace? readStack;
    try {
      ready = await service.isReady();
    } catch (error, stack) {
      readFailure = error;
      readStack = stack;
    }
    if (!mounted) return;
    if (!ready && readFailure == null) {
      // One silent re-check: the GPS switch may have been the only problem.
      try {
        ready = await service.hasPermission();
      } catch (error, stack) {
        readFailure = error;
        readStack = stack;
      }
      if (!mounted) return;
    }
    if (ready) {
      await _locate(recheck: true);
      return;
    }
    // "الموقع لم يتفعّل بعد" is only true when we actually read the state.
    final Object? failure = readFailure;
    setState(() {
      _locating = false;
      _error = failure == null
          ? 'لم يتم تفعيل الموقع بعد. اضغط «استخدام موقعي الحالي» للمحاولة مجددًا.'
          : AppErrors.message(
              AppException.from(failure, stack: readStack, operation: 'location_state_read'),
              context.l10n,
            );
    });
  }

  /// The web has no app settings page, so the refusal is explained once and the
  /// rider is sent to the one place that can change it.
  Future<void> _showWebPermissionNotice() async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const ValueKey<String>('picker-location-web-permission-dialog'),
        title: const Text('المتصفح يمنع الموقع'),
        content: const Text(
          'المتصفح يمنع الموقع لهذا الموقع الإلكتروني. اضغط رمز القفل أو '
          '«إعدادات الموقع» بجوار العنوان في شريط المتصفح، واسمح بالموقع، '
          'ثم اضغط «استخدام موقعي الحالي» مرة أخرى.',
        ),
        actions: <Widget>[
          FilledButton(
            key: const ValueKey<String>('picker-location-web-permission-ok'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('حسنًا'),
          ),
        ],
      ),
    );
  }

  Future<bool> _askForSettings({
    required String title,
    required String message,
    required String action,
  }) async {
    final bool? open = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const ValueKey<String>('picker-location-permission-dialog'),
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('picker-location-permission-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: const ValueKey<String>('picker-location-permission-settings'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return open ?? false;
  }
}

/// The saved addresses as a short list; tapping one returns it to the picker.
class _SavedPlacesSheet extends StatelessWidget {
  const _SavedPlacesSheet({required this.addresses});

  final List<DeliveryAddress> addresses;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('saved-places-sheet'),
      height: MediaQuery.sizeOf(context).height * 0.55,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppSpacing.s24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.s16),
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
              AppSpacing.h12,
              Text(
                'المواقع المحفوظة',
                key: const ValueKey<String>('saved-places-title'),
                style: AppTextStyles.h3(AppColors.textPrimary),
              ),
              AppSpacing.h12,
              Expanded(
                child: ListView.separated(
                  itemCount: addresses.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const Divider(height: 1),
                  itemBuilder: (BuildContext context, int index) {
                    final DeliveryAddress address = addresses[index];
                    return ListTile(
                      key: ValueKey<String>('saved-place-$index'),
                      leading: Icon(Icons.bookmark_rounded,
                          color: AppColors.primary),
                      title: Text(
                        address.label,
                        style: AppTextStyles.body13(),
                      ),
                      subtitle: Text(
                        address.oneLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                      trailing:
                          const Icon(Icons.chevron_left_rounded, size: 18),
                      onTap: () => Navigator.of(context).pop(address),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
