import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/format/field_validators.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../../vehicles/data/vehicle_type_cache.dart';
import '../domain/entities/captain_models.dart';
import 'providers/captain_providers.dart';
import 'providers/vehicle_type_providers.dart';

/// Vehicle data plus the three photos and the document verdicts.
///
/// Everything the captain may change is disabled once the admin approves the
/// vehicle (`vehicles.verified`): a verified plate must not be editable from the
/// app, otherwise approval means nothing. Documents are read-only here by design
/// — re-uploading them happens in the onboarding flow, which owns the review
/// queue and the reject reasons.
class CaptainVehicleScreen extends ConsumerStatefulWidget {
  const CaptainVehicleScreen({super.key});

  static const String screenKey = 'captain-vehicle-screen';

  @override
  ConsumerState<CaptainVehicleScreen> createState() => _CaptainVehicleScreenState();
}

class _CaptainVehicleScreenState extends ConsumerState<CaptainVehicleScreen> {
  static const Map<String, String> _photoSides = <String, String>{
    'front': 'أمامية',
    'back': 'خلفية',
    'plate': 'لوحة الأرقام',
  };

  final TextEditingController _brand = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _plate = TextEditingController();
  final TextEditingController _color = TextEditingController();

  /// One key per field a save can refuse on, so the refusal can take the person
  /// to the field instead of naming it from off-screen. «مطلوب» under a field
  /// nobody can see is a guess, not an error message.
  final GlobalKey _brandKey = GlobalKey();
  final GlobalKey _modelKey = GlobalKey();
  final GlobalKey _plateKey = GlobalKey();
  final GlobalKey _colorKey = GlobalKey();
  final TextEditingController _year = TextEditingController();

  final Map<String, String?> _paths = <String, String?>{
    'front': null,
    'back': null,
    'plate': null,
  };

  bool _filled = false;
  bool _saving = false;
  bool _creating = false;
  String? _editingId;
  String _type = 'private';
  String? _uploading;

  @override
  void dispose() {
    _brand.dispose();
    _model.dispose();
    _plate.dispose();
    _color.dispose();
    _year.dispose();
    super.dispose();
  }

  void _prefill(VehicleInfo? vehicle) {
    if (_filled || vehicle == null) return;
    _filled = true;
    _editingId = vehicle.id;
    _type = vehicle.type;
    _brand.text = vehicle.brand;
    _model.text = vehicle.model;
    _plate.text = vehicle.plate;
    _color.text = vehicle.color;
    _year.text = vehicle.year == null ? '' : '${vehicle.year}';
  }

  void _edit(VehicleInfo vehicle) {
    setState(() {
      _creating = false;
      _filled = true;
      _editingId = vehicle.id;
      _type = vehicle.type;
      _brand.text = vehicle.brand;
      _model.text = vehicle.model;
      _plate.text = vehicle.plate;
      _color.text = vehicle.color;
      _year.text = vehicle.year == null ? '' : '${vehicle.year}';
      _paths
        ..['front'] = null
        ..['back'] = null
        ..['plate'] = null;
    });
  }

  void _newVehicle() {
    setState(() {
      _creating = true;
      _filled = true;
      _editingId = null;
      _type = 'private';
      _brand.clear();
      _model.clear();
      _plate.clear();
      _color.clear();
      _year.clear();
      _paths
        ..['front'] = null
        ..['back'] = null
        ..['plate'] = null;
    });
  }

  Future<void> _activate(VehicleInfo vehicle) async {
    try {
      await ref.read(documentsRepositoryProvider).setActiveVehicle(vehicle.id);
      ref.invalidate(captainVehiclesProvider);
      ref.invalidate(captainProfileProvider);
      if (mounted) showAppSnack(context, 'المركبة النشطة: ${vehicle.summary}');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  Future<void> _deactivate(VehicleInfo vehicle) async {
    try {
      await ref.read(documentsRepositoryProvider).deactivateVehicle(vehicle.id);
      ref.invalidate(captainVehiclesProvider);
      ref.invalidate(captainProfileProvider);
      if (mounted) showAppSnack(context, 'تم إلغاء تفعيل ${vehicle.summary}');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  Future<void> _pickPhoto(String side) async {
    final ImagePicker picker = ImagePicker();
    try {
      final XFile? file = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 82,
        maxWidth: 2000,
      );
      if (file == null) return;
      setState(() => _uploading = side);
      final String path = await ref.read(documentsRepositoryProvider).uploadDocument(
            kind: DocumentKind.vehiclePhoto,
            side: switch (side) {
              'front' => DocumentSide.front,
              'back' => DocumentSide.back,
              _ => DocumentSide.single,
            },
            file: file,
          );
      if (!mounted) return;
      setState(() => _paths[side] = path);
      showAppSnack(context, 'تم رفع صورة ${_photoSides[side]} — تُراجع مع بيانات المركبة.');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _uploading = null);
    }
  }

  /// Names the rule and takes the person to the field that broke it.
  Future<void> _refuse(GlobalKey key, String message) async {
    final BuildContext? field = key.currentContext;
    if (field != null) {
      await Scrollable.ensureVisible(
        field,
        duration: const Duration(milliseconds: 250),
        alignment: 0.2,
      );
      if (field is Element) {
        final FocusNode? node = Focus.maybeOf(field);
        node?.requestFocus();
      }
    }
    if (mounted) showAppSnack(context, message, error: true);
  }

  Future<void> _save(VehicleInfo? vehicle) async {
    final String brand = _brand.text.trim();
    final String model = _model.text.trim();
    final String plate = _plate.text.trim();
    final String color = _color.text.trim();
    // Checked in the order they appear on the screen, and each refusal goes to
    // its own field. The reported case was colour: everything else filled, save
    // pressed from the bottom, and nothing happened at all because the only
    // thing wrong was a field above the fold.
    if (brand.isEmpty) return _refuse(_brandKey, context.l10n.t('vehicleMakeRequired'));
    if (model.isEmpty) return _refuse(_modelKey, context.l10n.t('vehicleModelRequired'));
    if (plate.isEmpty) return _refuse(_plateKey, context.l10n.t('vehiclePlateRequired'));
    if (color.isEmpty) return _refuse(_colorKey, context.l10n.t('vehicleColorRequired'));
    final bool creating = _creating || vehicle == null;
    if (creating &&
        (_paths['front'] == null || _paths['back'] == null || _paths['plate'] == null)) {
      showAppSnack(context, 'يجب رفع صور المركبة (أمامية، خلفية، ولوحة الأرقام) قبل حفظها.', error: true);
      return;
    }
    final int? year = int.tryParse(_year.text.trim());
    if (_year.text.trim().isNotEmpty && (year == null || year < 1980 || year > 2100)) {
      showAppSnack(context, 'سنة الصنع غير صحيحة.', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(documentsRepositoryProvider).saveVehicle(
        <String, dynamic>{
          'type': _type,
          'brand': brand,
          'model': model,
          'plate': plate,
          'color': color,
          'year': year,
          if (_paths['front'] != null) 'photo_front_url': _paths['front'],
          if (_paths['back'] != null) 'photo_back_url': _paths['back'],
          if (_paths['plate'] != null) 'photo_plate_url': _paths['plate'],
        },
        vehicleId: creating ? null : vehicle!.id,
        create: creating,
      );
      if (!mounted) return;
      ref.invalidate(captainVehiclesProvider);
      ref.invalidate(vehicleProvider);
      ref.invalidate(captainProfileProvider);
      setState(() {
        _creating = false;
        _filled = false;
      });
      showAppSnack(context, 'تم حفظ بيانات المركبة. أي تعديل يعيدها للمراجعة.');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<VehicleInfo>> fleet = ref.watch(captainVehiclesProvider);
    final AsyncValue<DocumentSummary> docs = ref.watch(documentsSummaryProvider);
    final List<VehicleTypeOption> vehicleTypes = ref.watch(vehicleTypesProvider);

    return Scaffold(
      key: const ValueKey<String>(CaptainVehicleScreen.screenKey),
      appBar: AppBar(
        title: const Text('بيانات المركبة'),
        actions: <Widget>[
          IconButton(
            tooltip: 'تحديث',
            onPressed: () {
              ref.invalidate(captainVehiclesProvider);
              ref.invalidate(documentsSummaryProvider);
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: fleet.when(
          loading: () => const Center(child: LoadingView(label: 'جارٍ تحميل المركبات')),
          error: (Object error, StackTrace stack) => StateViews.error(
            error: error,
            onRetry: () => ref.invalidate(captainVehiclesProvider),
          ),
          data: (List<VehicleInfo> list) {
            final VehicleInfo? selected = list
                    .where((VehicleInfo v) => v.id == _editingId)
                    .firstOrNull ??
                (list.isEmpty ? null : list.first);
            if (!_creating) _prefill(selected);
            final VehicleInfo? info = _creating ? null : selected;
            final bool locked = info?.verified ?? false;
            final bool rejected = info != null && !locked && info.rejectReason != null;
            final List<VehicleInfo> approved =
                list.where((VehicleInfo v) => v.verified).toList(growable: false);
            final List<VehicleInfo> pendingVehicles =
                list.where((VehicleInfo v) => !v.verified).toList(growable: false);
            Widget typeGroup(List<VehicleInfo> items) {
              final Map<String, List<VehicleInfo>> byType = <String, List<VehicleInfo>>{};
              for (final VehicleInfo v in items) {
                byType.putIfAbsent(v.type, () => <VehicleInfo>[]).add(v);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final MapEntry<String, List<VehicleInfo>> entry in byType.entries) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            entry.key == 'scooter' ? Icons.two_wheeler_rounded : Icons.directions_car_rounded,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                          AppSpacing.w8,
                          Text(
                            VehicleTypeCache.labelOf(entry.key),
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textSecondary,
                                ),
                          ),
                          AppSpacing.w8,
                          Text(
                            '(${entry.value.length})',
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    for (final VehicleInfo item in entry.value)
                      _FleetTile(
                        vehicle: item,
                        onEdit: () => _edit(item),
                        onActivate: item.verified && !item.isActive ? () => _activate(item) : null,
                        onDeactivate: item.verified && item.isActive ? () => _deactivate(item) : null,
                      ),
                  ],
                ],
              );
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 32),
              children: <Widget>[
                const SectionHeader(
                  title: 'مركباتي',
                  subtitle: 'أضف أكثر من مركبة، واعتمد كل واحدة، ثم فعّل مركبة واحدة للعمل',
                ),
                if (approved.isNotEmpty) ...<Widget>[
                  const SectionHeader(
                    title: 'معتمدة',
                    subtitle: 'فعّل مركبة واحدة للعمل — تفعيل واحدة يلغي تفعيل البقية',
                  ),
                  typeGroup(approved),
                ],
                if (pendingVehicles.isNotEmpty) ...<Widget>[
                  const SectionHeader(
                    title: 'قيد المراجعة / مرفوضة',
                    subtitle: 'في انتظار اعتماد الإدارة',
                  ),
                  typeGroup(pendingVehicles),
                ],
                if (list.isEmpty && !_creating)
                  AppCard(
                    child: Column(
                      children: <Widget>[
                        Icon(Icons.directions_car_outlined, color: AppColors.textSecondary),
                        AppSpacing.h8,
                        const Text('لا توجد مركبة مسجّلة'),
                        AppSpacing.h12,
                        AppButton(
                          label: 'إضافة مركبة',
                          icon: Icons.add_rounded,
                          onPressed: _newVehicle,
                        ),
                      ],
                    ),
                  ),
                if (list.isNotEmpty)
                  OutlinedButton.icon(
                    key: const ValueKey<String>('vehicle-add-new'),
                    onPressed: _newVehicle,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('إضافة مركبة جديدة'),
                  ),
                AppSpacing.h16,
                if (info != null)
                  AppCard(
                  child: Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: AppRadius.mdAll,
                        ),
                        child: Icon(Icons.directions_car_rounded, color: AppColors.primary),
                      ),
                      AppSpacing.w12,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(info.typeLabel, style: theme.textTheme.titleSmall),
                            Text(
                              '${info.color.isEmpty ? 'بدون لون' : info.color}'
                              '${info.year == null ? '' : ' • ${info.year}'}',
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                      StatusBadge(
                        label: locked
                            ? 'معتمدة'
                            : (rejected ? 'مرفوضة' : 'قيد المراجعة'),
                        color: locked
                            ? AppColors.accent
                            : (rejected ? AppColors.danger : AppColors.warning),
                        icon: locked
                            ? Icons.verified_rounded
                            : (rejected
                                ? Icons.cancel_rounded
                                : Icons.hourglass_top_rounded),
                        filled: locked,
                      ),
                    ],
                  ),
                ),
                if (rejected) ...<Widget>[
                  AppSpacing.h8,
                  AppCard(
                    color: AppColors.danger.withValues(alpha: 0.07),
                    borderColor: AppColors.danger.withValues(alpha: 0.35),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.cancel_rounded, size: 18, color: AppColors.danger),
                        AppSpacing.w8,
                        Expanded(
                          child: Text(
                            'طلبت الإدارة تعديل بيانات المركبة: ${info.rejectReason}',
                            style: theme.textTheme.labelSmall?.copyWith(color: AppColors.danger),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (locked) ...<Widget>[
                  AppSpacing.h8,
                  AppCard(
                    color: AppColors.accent.withValues(alpha: 0.07),
                    borderColor: AppColors.accent.withValues(alpha: 0.3),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.lock_rounded, size: 18, color: AppColors.accent),
                        AppSpacing.w8,
                        Expanded(
                          child: Text(
                            'المركبة معتمدة، وبياناتها للعرض فقط. لتعديلها تواصل مع الدعم.',
                            key: const ValueKey<String>('vehicle-readonly-note'),
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                AppSpacing.h16,
                const SectionHeader(title: 'بيانات المركبة', subtitle: 'تظهر للراكب قبل قبول الرحلة'),
                AppDropdown<VehicleTypeOption>(
                  fieldKey: const ValueKey<String>('vehicle-type'),
                  label: 'نوع المركبة',
                  icon: Icons.category_rounded,
                  items: vehicleTypes,
                  labelOf: (VehicleTypeOption option) => option.label,
                  value: vehicleTypes
                      .where((VehicleTypeOption option) => option.id == _type)
                      .firstOrNull,
                  enabled: !locked,
                  onChanged: (VehicleTypeOption? option) =>
                      setState(() => _type = option?.id ?? 'private'),
                ),
                AppSpacing.h8,
                AppTextField(
                  key: _brandKey,
                  fieldKey: const ValueKey<String>('vehicle-brand'),
                  label: 'الماركة',
                  controller: _brand,
                  enabled: !locked,
                  prefixIcon: Icons.factory_rounded,
                  // The same rule the save button applies, said while typing.
                  fieldValidator: (String? v) => FieldValidators.text(v, minLength: 2),
                  showSuccessState: true,
                  reserveMessageSpace: true,
                ),
                AppSpacing.h8,
                AppTextField(
                  key: _modelKey,
                  fieldKey: const ValueKey<String>('vehicle-model'),
                  label: 'الموديل',
                  controller: _model,
                  enabled: !locked,
                  prefixIcon: Icons.directions_car_filled_rounded,
                  fieldValidator: FieldValidators.text,
                  showSuccessState: true,
                  reserveMessageSpace: true,
                ),
                AppSpacing.h8,
                AppTextField(
                  key: _plateKey,
                  fieldKey: const ValueKey<String>('vehicle-plate'),
                  label: 'رقم اللوحة',
                  controller: _plate,
                  enabled: !locked,
                  prefixIcon: Icons.pin_rounded,
                  fieldValidator: (String? v) => FieldValidators.text(v, minLength: 3),
                  showSuccessState: true,
                  reserveMessageSpace: true,
                ),
                AppSpacing.h8,
                Row(
                  children: <Widget>[
                    Expanded(
                      // The GlobalKey sits on a wrapper, not on the field.
                      //
                      // It is here for `_refuse`: a refused save scrolls to the
                      // field that broke the rule. As the field's own key it was
                      // the one structural difference between «اللون» and the
                      // four fields beside it that work — a GlobalKey moves the
                      // element instead of rebuilding it in place, and on the web
                      // build the box rendered empty while its controller held
                      // what had been typed. The wrapper keeps the scroll and
                      // leaves the field built like its neighbours.
                      child: KeyedSubtree(
                        key: _colorKey,
                        child: AppTextField(
                          fieldKey: const ValueKey<String>('vehicle-color'),
                          label: 'اللون',
                          controller: _color,
                          enabled: !locked,
                          prefixIcon: Icons.palette_rounded,
                          fieldValidator: FieldValidators.text,
                          showSuccessState: true,
                          reserveMessageSpace: true,
                        ),
                      ),
                    ),
                    AppSpacing.w8,
                    Expanded(
                      child: AppTextField(
                        fieldKey: const ValueKey<String>('vehicle-year'),
                        label: 'سنة الصنع',
                        controller: _year,
                        enabled: !locked,
                        keyboardType: TextInputType.number,
                        prefixIcon: Icons.event_rounded,
                        // Four digits between 1980 and 2100, which is the range
                        // the save button already refused outside of.
                        fieldValidator: FieldValidators.year,
                        showSuccessState: true,
                        reserveMessageSpace: true,
                      ),
                    ),
                  ],
                ),
                AppSpacing.h16,
                const SectionHeader(
                  title: 'صور المركبة',
                  subtitle: 'أمامية، خلفية، ولوحة الأرقام — تُراجع مع المستندات',
                ),
                Row(
                  children: <Widget>[
                    for (final String side in _photoSides.keys) ...<Widget>[
                      Expanded(
                        child: _PhotoTile(
                          key: ValueKey<String>('vehicle-photo-$side'),
                          label: _photoSides[side]!,
                          path: _paths[side],
                          busy: _uploading == side,
                          enabled: !locked && _uploading == null,
                          onTap: () => _pickPhoto(side),
                        ),
                      ),
                      if (side != _photoSides.keys.last) AppSpacing.w8,
                    ],
                  ],
                ),
                AppSpacing.h16,
                const SectionHeader(title: 'حالة المستندات'),
                docs.when(
                  loading: () => const SkeletonList(itemCount: 2, height: 56),
                  error: (Object error, StackTrace stack) => ErrorView(
                    message: AppErrors.message(error),
                    onRetry: () => ref.invalidate(documentsSummaryProvider),
                  ),
                  data: (DocumentSummary summary) {
                    if (summary.documents.isEmpty) {
                      return const EmptyView(
                        title: 'لا توجد مستندات مرفوعة',
                        message: 'ارفع رخصة القيادة ورخصة المركبة من خطوات التسجيل.',
                        icon: Icons.folder_off_rounded,
                      );
                    }
                    return AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: <Widget>[
                          for (int i = 0; i < summary.documents.length; i++) ...<Widget>[
                            _DocumentRow(document: summary.documents[i]),
                            if (i != summary.documents.length - 1) const Divider(height: 1),
                          ],
                        ],
                      ),
                    );
                  },
                ),
                AppSpacing.h24,
                AppButton(
                  key: const ValueKey<String>('vehicle-save'),
                  label: locked ? 'المركبة معتمدة' : 'حفظ بيانات المركبة',
                  icon: Icons.save_rounded,
                  loading: _saving,
                  onPressed: locked || _saving ? null : () => _save(info),

                ),
                AppSpacing.h8,
                Text(
                  FeatureFlags.captainVehicleEnabled
                      ? 'الحفظ يرسل البيانات للمراجعة من جديد.'
                      : 'الشاشة تعمل داخل التطبيق فقط؛ لا تغييرات على المركبة.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FleetTile extends StatelessWidget {
  const _FleetTile({required this.vehicle, required this.onEdit, this.onActivate, this.onDeactivate});

  final VehicleInfo vehicle;
  final VoidCallback onEdit;
  final VoidCallback? onActivate;
  final VoidCallback? onDeactivate;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool rejected = !vehicle.verified && vehicle.rejectReason != null;
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: vehicle.isActive
                      ? AppColors.accent.withValues(alpha: 0.12)
                      : AppColors.primarySoft,
                  borderRadius: AppRadius.mdAll,
                ),
                child: Icon(
                  vehicle.type == 'scooter'
                      ? Icons.two_wheeler_rounded
                      : Icons.directions_car_rounded,
                  color: vehicle.isActive ? AppColors.accent : AppColors.primary,
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(vehicle.summary, style: theme.textTheme.titleSmall),
                    Text(
                      '${vehicle.typeLabel} • ${vehicle.color.isEmpty ? 'بدون لون' : vehicle.color}'
                      '${vehicle.year == null ? '' : ' • ${vehicle.year}'}',
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: vehicle.verified
                    ? 'معتمدة'
                    : (rejected ? 'مرفوضة' : 'قيد المراجعة'),
                color: vehicle.verified
                    ? AppColors.accent
                    : (rejected ? AppColors.danger : AppColors.warning),
                filled: vehicle.verified,
              ),
            ],
          ),
          if (vehicle.isActive) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Icon(Icons.check_circle_rounded, size: 14, color: AppColors.accent),
                AppSpacing.w4,
                Text(
                  'المركبة النشطة الآن',
                  style: theme.textTheme.labelSmall?.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ],
          if (rejected) ...<Widget>[
            AppSpacing.h8,
            Text(
              'سبب الرفض: ${vehicle.rejectReason!}',
              style: theme.textTheme.labelSmall?.copyWith(color: AppColors.danger),
            ),
          ],
          AppSpacing.h12,
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              if (onActivate != null)
                FilledButton.tonal(
                  onPressed: onActivate,
                  child: const Text('تفعيل للعمل'),
                ),
              if (onDeactivate != null)
                OutlinedButton(
                  onPressed: onDeactivate,
                  child: const Text('إلغاء التفعيل'),
                ),
              TextButton(onPressed: onEdit, child: const Text('تعديل')),
            ],
          ),
        ],
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    super.key,
    required this.label,
    required this.path,
    required this.busy,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String? path;
  final bool busy;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool uploaded = path != null && path!.isNotEmpty;
    return Semantics(
      button: true,
      label: 'صورة $label',
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: AppRadius.mdAll,
        child: Container(
          height: 120,
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: uploaded ? AppColors.accent.withValues(alpha: 0.08) : AppColors.surfaceMuted,
            borderRadius: AppRadius.mdAll,
            border: Border.all(
              color: uploaded ? AppColors.accent.withValues(alpha: 0.45) : AppColors.border,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (busy)
                const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(
                  uploaded ? Icons.check_circle_rounded : Icons.add_a_photo_rounded,
                  color: uploaded ? AppColors.accent : AppColors.primary,
                ),
              AppSpacing.h8,
              Text(label, style: theme.textTheme.labelSmall, textAlign: TextAlign.center),
              Text(
                uploaded ? 'مرفوعة' : 'لم تُرفع',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: uploaded ? AppColors.accent : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentRow extends StatelessWidget {
  const _DocumentRow({required this.document});

  final CaptainDocument document;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = switch (document.status) {
      DocumentStatus.approved => AppColors.accent,
      DocumentStatus.pending => AppColors.warning,
      DocumentStatus.rejected => AppColors.danger,
      DocumentStatus.missing => AppColors.textSecondary,
    };
    return ListTile(
      leading: Icon(
        switch (document.status) {
          DocumentStatus.approved => Icons.verified_rounded,
          DocumentStatus.pending => Icons.hourglass_top_rounded,
          DocumentStatus.rejected => Icons.cancel_rounded,
          DocumentStatus.missing => Icons.help_outline_rounded,
        },
        color: color,
      ),
      title: Text(document.kind.label, style: theme.textTheme.bodyMedium),
      subtitle: Text(
        document.status == DocumentStatus.rejected && (document.rejectReason?.isNotEmpty ?? false)
            ? '${document.status.label} — ${document.rejectReason}'
            : document.status.label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: document.status == DocumentStatus.rejected ? AppColors.danger : null,
        ),
      ),
      trailing: StatusBadge(label: document.status.label, color: color),
    );
  }
}
