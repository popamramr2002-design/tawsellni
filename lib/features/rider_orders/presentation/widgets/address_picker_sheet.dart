import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/map_canvas.dart';
import '../../domain/entities/ride_request.dart';

/// Address search + map tap picker shared by the home route card, the extra
/// stops and the طازة delivery point.
Future<GeoPoint?> showAddressPicker(
  BuildContext context, {
  bool isPickup = false,
  String? title,
  GeoPoint? initial,
}) {
  return showModalBottomSheet<GeoPoint>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) => AddressPickerSheet(
      isPickup: isPickup,
      title: title,
      initial: initial,
    ),
  );
}

class AddressPickerSheet extends ConsumerStatefulWidget {
  const AddressPickerSheet({super.key, this.isPickup = false, this.title, this.initial});

  final bool isPickup;

  /// Overrides the header, e.g. «حدد المحطة الثالثة» for an extra stop.
  final String? title;

  /// Address already stored for the point being edited.
  final GeoPoint? initial;

  @override
  ConsumerState<AddressPickerSheet> createState() => _AddressPickerSheetState();
}

class _AddressPickerSheetState extends ConsumerState<AddressPickerSheet> {
  final TextEditingController _query = TextEditingController();
  List<GeoPoint> _results = const <GeoPoint>[];
  bool _searching = false;
  bool _resolving = false;

  static const List<GeoPoint> _popular = <GeoPoint>[
    GeoPoint(lat: 30.0444, lng: 31.2357, address: 'التحرير، وسط البلد'),
    GeoPoint(lat: 30.0626, lng: 31.2497, address: 'العتبة، القاهرة'),
    GeoPoint(lat: 30.0131, lng: 31.2089, address: 'المهندسين، الجيزة'),
    GeoPoint(lat: 30.0815, lng: 31.2876, address: 'مصر الجديدة، القاهرة'),
    GeoPoint(lat: 30.0059, lng: 31.2304, address: 'المعادي، القاهرة'),
    GeoPoint(lat: 30.1092, lng: 31.3138, address: 'مدينة نصر، القاهرة'),
    GeoPoint(lat: 30.0067, lng: 31.1746, address: 'فيصل، الجيزة'),
    GeoPoint(lat: 30.0616, lng: 31.3309, address: 'العباسية، القاهرة'),
    GeoPoint(lat: 29.9792, lng: 31.1342, address: 'الهرم، الجيزة'),
  ];

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// A map tap only knows coordinates. Resolve them to a street address before
  /// the sheet hands the point back, so the order — and every screen that reads
  /// it, tracking included — carries words instead of a placeholder.
  Future<void> _pickOnMap(GeoPoint point) async {
    setState(() => _resolving = true);
    String address = point.address;
    try {
      address = await const LocationService().reverseGeocode(point.lat, point.lng);
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
    if (!mounted) return;
    Navigator.of(context).pop(
      GeoPoint(lat: point.lat, lng: point.lng, address: address),
    );
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    try {
      final List<GeoPoint> results = await const LocationService().searchAddress(_query.text);
      if (!mounted) return;
      setState(() {
        _results = results.isEmpty
            ? _popular.where((GeoPoint p) => p.address.contains(_query.text)).toList()
            : results.map((GeoPoint p) => p.copyWith(address: _query.text)).toList();
      });
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.sheet,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                widget.title ?? (widget.isPickup ? 'حدّد نقطة الالتقاء' : 'حدّد الوجهة'),
                style: theme.textTheme.titleLarge,
              ),
              if (widget.initial != null) ...<Widget>[
                AppSpacing.h4,
                Text(
                  'الموقع الحالي: ${widget.initial!.address}',
                  style: theme.textTheme.labelSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              AppSpacing.h12,
              MapCanvas(
                height: 170,
                pickup: widget.initial ?? _popular.first,
                zoom: 12,
                borderRadius: AppRadius.mdAll,
                onTap: _pickOnMap,
              ),
              Text(
                'اضغط على أي مكان في الخريطة لاختياره، أو ابحث بالأسفل.',
                style: theme.textTheme.labelSmall,
              ),
              AppSpacing.h12,
              TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'ابحث عن شارع أو منطقة',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searching || _resolving
                      ? const Padding(
                          padding: EdgeInsets.all(AppSpacing.s12),
                          child: SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                ),
              ),
              AppSpacing.h12,
              MapCanvas(
                pickup: widget.isPickup ? null : const GeoPoint(lat: 30.0444, lng: 31.2357),
                height: 160,
                onTap: _pickOnMap,
              ),
              AppSpacing.h8,
              Text('اضغط على الخريطة لتحديد نقطة دقيقة', style: theme.textTheme.labelSmall),
              AppSpacing.h16,
              ...(_results.isEmpty ? _popular : _results).take(7).map(
                    (GeoPoint point) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.location_on_outlined, color: AppColors.primary),
                      title: Text(point.address, style: theme.textTheme.bodyMedium),
                      subtitle: point.address.isEmpty
                          ? Text('موقع على الخريطة', style: theme.textTheme.labelSmall)
                          : null,
                      onTap: () => Navigator.of(context).pop(point),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
