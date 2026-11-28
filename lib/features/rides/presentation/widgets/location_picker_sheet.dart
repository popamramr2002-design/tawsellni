import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_dropdown.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/buttons.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../../domain/entities/ride_models.dart';
import '../../providers/ride_providers.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/widgets/app_card.dart';

/// What the picker may offer (Part I).
///
/// `intra` lists only the other neighbourhoods of the pickup's governorate, so
/// an inside-the-city ride cannot accidentally be booked to another province;
/// `inter` keeps both levels and excludes the pickup's own area; `any` is the
/// pre-Part-I picker, unchanged.
enum LocationPickerMode { any, intra, inter }

/// Opens the three-level picker (governorate → neighborhood → confirm, or
/// «استخدام موقعي الحالي») and returns the chosen place, or `null` on dismiss.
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
    builder: (BuildContext context) =>
        _LocationPickerSheet(title: title, mode: mode, origin: origin),
  );
}

class _LocationPickerSheet extends ConsumerStatefulWidget {
  const _LocationPickerSheet({required this.title, required this.mode, this.origin});

  final String title;
  final LocationPickerMode mode;
  final RidePlace? origin;

  @override
  ConsumerState<_LocationPickerSheet> createState() => _LocationPickerSheetState();
}

class _LocationPickerSheetState extends ConsumerState<_LocationPickerSheet> {
  Governorate? _governorate;
  Neighborhood? _neighborhood;
  String _query = '';
  bool _locating = false;
  String? _locationError;

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Governorate>> governorates = ref.watch(governoratesProvider);
    final AsyncValue<List<Neighborhood>> areas = _governorate == null
        ? const AsyncValue<List<Neighborhood>>.data(<Neighborhood>[])
        : ref.watch(neighborhoodsProvider(_governorate!.id));

    return Container(
      key: const ValueKey<String>('location-picker-sheet'),
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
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
                AppSpacing.h16,
                // «داخل المدينة» lists the sibling areas of the pickup's
                // governorate — but only once there *is* a pickup. Choosing the
                // pickup itself (`origin == null`) used to hit that branch too
                // and dead-ended on «اختر نقطة الانطلاق أولًا» with no picker at
                // all, which made the whole inside-the-city flow unusable.
                // Without an origin the full governorate → area picker below is
                // the right control, so it is shown instead.
                if (widget.mode == LocationPickerMode.intra &&
                    (widget.origin?.governorateId ?? '').isNotEmpty)
                  _IntraAreas(
                    origin: widget.origin,
                    onPick: (RidePlace place) => Navigator.of(context).pop(place),
                  )
                else ...<Widget>[
                governorates.when(
                  loading: () => const LoadingSkeleton(itemCount: 2, height: 56, padding: EdgeInsets.zero),
                  error: (Object error, _) => ErrorState(
                    message: 'تعذّر تحميل المحافظات.',
                    onRetry: () => ref.invalidate(governoratesProvider),
                  ),
                  data: (List<Governorate> list) => AppDropdown<Governorate>(
                    fieldKey: const ValueKey<String>('picker-governorate'),
                    label: 'المحافظة',
                    hint: 'اختر المحافظة',
                    icon: Icons.map_rounded,
                    items: list,
                    value: _governorate,
                    labelOf: (Governorate g) => g.name,
                    onChanged: (Governorate? value) => setState(() {
                      _governorate = value;
                      _neighborhood = null;
                      _query = '';
                    }),
                  ),
                ),
                if (_governorate != null) ...<Widget>[
                  AppSpacing.h12,
                  AppTextField(
                    fieldKey: const ValueKey<String>('picker-search'),
                    hint: 'ابحث في الأحياء',
                    prefixIcon: Icons.search_rounded,
                    initialValue: _query,
                    onChanged: (String value) => setState(() => _query = value),
                  ),
                  AppSpacing.h12,
                  areas.when(
                    loading: () => const LoadingSkeleton(itemCount: 2, height: 56, padding: EdgeInsets.zero),
                    error: (Object error, _) => ErrorState(
                      message: 'تعذّر تحميل الأحياء.',
                      onRetry: () => ref.invalidate(neighborhoodsProvider(_governorate!.id)),
                    ),
                    data: (List<Neighborhood> list) {
                      final List<Neighborhood> filtered = _query.trim().isEmpty
                          ? list
                          : list
                              .where((Neighborhood n) =>
                                  n.name.contains(_query.trim()))
                              .toList();
                      if (list.isEmpty) {
                        return const EmptyState(
                          title: 'لا أحياء مسجّلة',
                          message: 'اختر محافظة أخرى أو استخدم موقعك الحالي.',
                          compact: true,
                        );
                      }
                      return AppDropdown<Neighborhood>(
                        fieldKey: const ValueKey<String>('picker-neighborhood'),
                        label: 'الحي',
                        hint: 'اختر الحي',
                        icon: Icons.location_on_rounded,
                        items: filtered,
                        value: filtered.contains(_neighborhood) ? _neighborhood : null,
                        labelOf: (Neighborhood n) => n.name,
                        onChanged: (Neighborhood? value) => setState(() => _neighborhood = value),
                      );
                    },
                  ),
                ],
                ],
                AppSpacing.h12,
                SecondaryButton(
                  label: 'استخدام موقعي الحالي',
                  icon: Icons.my_location_rounded,
                  onPressed: _locating ? null : _useCurrentLocation,
                ),
                if (_locationError != null) ...<Widget>[
                  AppSpacing.h8,
                  Text(
                    _locationError!,
                    key: const ValueKey<String>('picker-location-error'),
                    style: AppTextStyles.caption11(AppColors.danger),
                  ),
                ],
                AppSpacing.h16,
                PrimaryButton(
                  label: 'تأكيد الموقع',
                  icon: Icons.check_rounded,
                  enabled: _neighborhood != null,
                  loading: _locating,
                  onPressed: _neighborhood == null ? null : _confirmNeighborhood,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _confirmNeighborhood() {
    final Neighborhood area = _neighborhood!;
    final Governorate? governorate = _governorate;
    Navigator.of(context).pop(
      RidePlace(
        label: governorate == null ? area.name : '${area.name}، ${governorate.name}',
        lat: area.lat ?? governorate?.lat ?? 0,
        lng: area.lng ?? governorate?.lng ?? 0,
        governorateId: governorate?.id,
        governorateName: governorate?.name ?? '',
        neighborhoodId: area.id,
      ),
    );
  }

  Future<void> _useCurrentLocation() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      final LocationService service = ref.read(locationServiceProvider);
      final bool allowed = await service.hasPermission();
      if (!allowed) {
        setState(() {
          _locating = false;
          _locationError = 'لم يُسمح بالوصول إلى الموقع. اختر الحي يدويًا.';
        });
        return;
      }
      final GeoPoint point = await service.currentPosition();
      final double lat = point.lat;
      final double lng = point.lng;
      String address = '';
      try {
        address = await service.reverseGeocode(lat, lng);
      } catch (_) {
        address = '';
      }
      if (!mounted) return;
      Navigator.of(context).pop(
        RidePlace(
          label: address.isEmpty ? 'موقعي الحالي' : address,
          lat: lat,
          lng: lng,
          governorateId: _governorate?.id,
          governorateName: _governorate?.name ?? '',
          neighborhoodId: _neighborhood?.id,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locating = false;
        _locationError = 'تعذّر تحديد موقعك الآن. اختر الحي يدويًا.';
      });
    }
  }
}

/// Part I — «داخل المدينة»: the other neighbourhoods of the pickup's
/// governorate, one tap each. The pickup's own area is hidden because a trip to
/// where you already are is not a ride.
class _IntraAreas extends ConsumerWidget {
  const _IntraAreas({required this.origin, required this.onPick});

  final RidePlace? origin;
  final ValueChanged<RidePlace> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String governorateId = origin?.governorateId ?? '';
    if (governorateId.isEmpty) {
      return EmptyState(
        title: context.l10n.t('ride_intra_need_origin'),
        message: context.l10n.t('ride_intra_need_origin_hint'),
        icon: Icons.trip_origin_rounded,
        compact: true,
      );
    }
    final AsyncValue<List<Neighborhood>> areas =
        ref.watch(neighborhoodsProvider(governorateId));
    return areas.when(
      loading: () => const LoadingSkeleton(itemCount: 3, height: 52, padding: EdgeInsets.zero),
      error: (Object error, _) => ErrorState(
        message: context.l10n.t('errorGeneric'),
        onRetry: () => ref.invalidate(neighborhoodsProvider(governorateId)),
      ),
      data: (List<Neighborhood> list) {
        final List<Neighborhood> options = list
            .where((Neighborhood area) => area.id != origin?.neighborhoodId)
            .toList(growable: false);
        if (options.isEmpty) {
          return EmptyState(
            title: context.l10n.t('ride_intra_empty'),
            message: context.l10n.t('ride_intra_need_origin_hint'),
            compact: true,
          );
        }
        return Column(
          children: <Widget>[
            for (final Neighborhood area in options)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                child: AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  onTap: () => onPick(
                    RidePlace(
                      label: origin!.governorateName.isEmpty
                          ? area.name
                          : context.l10n.t('pickerLabelWithCity', <String, Object?>{
                              'area': area.name,
                              'city': origin!.governorateName,
                            }),
                      lat: area.lat ?? origin!.lat,
                      lng: area.lng ?? origin!.lng,
                      governorateId: governorateId,
                      governorateName: origin!.governorateName,
                      neighborhoodId: area.id,
                    ),
                  ),
                  child: Row(
                    key: ValueKey<String>('picker-area-${area.id}'),
                    children: <Widget>[
                      const Icon(Icons.location_on_rounded, size: 18),
                      const SizedBox(width: 10),
                      Expanded(child: Text(area.name)),
                      const Icon(Icons.chevron_left_rounded, size: 18),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
