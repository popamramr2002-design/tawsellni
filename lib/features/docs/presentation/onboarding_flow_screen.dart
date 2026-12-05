import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../captain/presentation/providers/captain_providers.dart';
import '../domain/entities/captain_document.dart';

/// Three-step captain onboarding:
///   1) basic info + identity documents
///   2) driving licence (+ expiry validation)
///   3) vehicle info + vehicle licence/photo
/// Every upload is compressed, stored in a private bucket, and registered as `pending`.
class OnboardingFlowScreen extends ConsumerStatefulWidget {
  const OnboardingFlowScreen({super.key});

  @override
  ConsumerState<OnboardingFlowScreen> createState() => _OnboardingFlowScreenState();
}


class _OnboardingFlowScreenState extends ConsumerState<OnboardingFlowScreen> {
  final ImagePicker _picker = ImagePicker();
  final Map<String, String> _uploaded = <String, String>{};
  final Set<String> _busyKeys = <String>{};
  int _step = 0;

  final TextEditingController _name = TextEditingController();
  final TextEditingController _idNumber = TextEditingController();
  final TextEditingController _experience = TextEditingController(text: '2');
  final TextEditingController _brand = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _plate = TextEditingController();
  final TextEditingController _color = TextEditingController(text: 'أبيض');
  final TextEditingController _year = TextEditingController(text: '2020');
  final TextEditingController _chassis = TextEditingController();
  final TextEditingController _motor = TextEditingController();

  String _nationality = 'مصري';
  DateTime? _birthDate = DateTime(1995, 1, 1);
  DateTime? _licenseExpiry = DateTime.now().add(const Duration(days: 365));
  DateTime? _vehicleLicenseExpiry = DateTime.now().add(const Duration(days: 365));
  String _vehicleType = 'private';
  bool _saving = false;

  static const List<String> _nationalities = <String>['مصري', 'سوداني', 'سوري', 'يمني', 'ليبي', 'أخرى'];
  static const Map<String, String> _vehicleTypes = VehicleTypeLabels.labels;

  @override
  void initState() {
    super.initState();
    final String? currentName = ref.read(currentUserProvider)?.name;
    if (currentName != null && currentName.isNotEmpty) _name.text = currentName;
  }

  @override
  void dispose() {
    _name.dispose();
    _idNumber.dispose();
    _experience.dispose();
    _brand.dispose();
    _model.dispose();
    _plate.dispose();
    _color.dispose();
    _year.dispose();
    _chassis.dispose();
    _motor.dispose();
    super.dispose();
  }

  Future<void> _pick(DocumentKind kind, DocumentSide side) async {
    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('التقاط صورة بالكاميرا'),
              onTap: () => Navigator.of(context).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('اختيار من المعرض'),
              onTap: () => Navigator.of(context).pop(ImageSource.gallery),
            ),
            AppSpacing.h16,
          ],
        ),
      ),
    );
    if (source == null) return;

    final String key = '${kind.apiValue}:${side.name}';
    setState(() => _busyKeys.add(key));
    try {
      final XFile? file = await _picker.pickImage(source: source, imageQuality: 82, maxWidth: 2000);
      if (file == null) return;
      final String path = await ref.read(documentsRepositoryProvider).uploadDocument(
            kind: kind,
            side: side,
            file: file,
          );
      _uploaded[key] = path;
      await ref.read(documentsRepositoryProvider).saveDocument(
            kind: kind,
            side: side,
            storagePath: path,
            number: kind == DocumentKind.nationalId && side == DocumentSide.front
                ? _idNumber.text.trim()
                : null,
            expiresAt: kind.hasExpiry
                ? (kind == DocumentKind.drivingLicense ? _licenseExpiry : _vehicleLicenseExpiry)
                : null,
          );
      ref.invalidate(documentsSummaryProvider);
      if (mounted) showAppSnack(context, 'تم رفع ${kind.label} — قيد المراجعة');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busyKeys.remove(key));
    }
  }

  Future<void> _pickDate({required bool license, required bool vehicle}) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: license ? _licenseExpiry : _vehicleLicenseExpiry,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
      locale: const Locale('ar', 'EG'),
    );
    if (picked == null) return;
    setState(() {
      if (license) _licenseExpiry = picked;
      if (vehicle) _vehicleLicenseExpiry = picked;
    });
  }

  Future<void> _saveBasics({bool continueFlow = true}) async {
    if (_name.text.trim().length < 3) {
      showAppSnack(context, 'اكتب الاسم بالكامل كما في البطاقة', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(authControllerProvider.notifier).updateProfile(
            name: _name.text.trim(),
            nationality: _nationality,
            birthDate: _birthDate,
          );
      await ref.read(documentsRepositoryProvider).saveCaptainBasics(
            fullName: _name.text.trim(),
            nationality: _nationality,
            birthDate: _birthDate,
            experienceYears: _experience.text,
          );
      if (!mounted) return;
      showAppSnack(context, continueFlow ? 'تم الحفظ — كمّل باقي الخطوات' : 'تم الحفظ ويمكنك الاستكمال لاحقًا');
      if (continueFlow) setState(() => _step = 1);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveLicense() async {
    final DateTime? expiry = _licenseExpiry;
    if (expiry == null) {
      showAppSnack(context, 'حدّد تاريخ انتهاء الرخصة', error: true);
      return;
    }
    if (expiry.isBefore(DateTime.now())) {
      showAppSnack(context, 'الرخصة منتهية — لا يمكن إرسال رخصة منتهية', error: true);
      return;
    }
    setState(() => _step = 2);
  }

  Future<void> _submitVehicle() async {
    if (_brand.text.trim().isEmpty || _plate.text.trim().isEmpty) {
      showAppSnack(context, 'أدخل ماركة المركبة ولوحة الأرقام', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(documentsRepositoryProvider).saveVehicle(<String, dynamic>{
        'type': _vehicleType,
        'brand': _brand.text.trim(),
        'model': _model.text.trim(),
        'plate': _plate.text.trim(),
        'color': _color.text.trim(),
        'year': int.tryParse(_year.text.trim()),
        'chassis': _chassis.text.trim(),
        'motor': _motor.text.trim(),
      });
      ref.invalidate(documentsSummaryProvider);
      ref.invalidate(captainProfileProvider);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('تم إرسال بياناتك'),
          content: const Text(
            'طلبك الآن قيد المراجعة. لا يمكنك استقبال الطلبات قبل اعتماد الوثائق، وستصلك إشعار فور المراجعة.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('حسنًا'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).maybePop();
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<DocumentSummary> summary = ref.watch(documentsSummaryProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text('تسجيل الكابتن • خطوة ${_step + 1} من 3'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 6),
            child: ClipRRect(
              borderRadius: AppRadius.pillAll,
              child: LinearProgressIndicator(
                value: (_step + 1) / 3,
                minHeight: 6,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 32),
        children: <Widget>[
          if (summary.valueOrNull != null)
            AppCard(
              color: AppColors.primarySoft,
              borderColor: AppColors.primarySoft,
              child: Row(
                children: <Widget>[
                  Icon(Icons.info_rounded, color: AppColors.primaryDark),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      'يرجى استكمال البيانات لإرسال طلبك — اكتمال ${summary.valueOrNull!.completionPercent}%',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          AppSpacing.h12,
          AppCard(
            color: AppColors.primarySoft,
            borderColor: AppColors.primarySoft,
            child: Row(
              children: <Widget>[
                Icon(Icons.info_rounded, color: AppColors.primaryDark),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    'جميع المستندات تُرفع ويُراجعها الإدارة مجمّعة تحت اسمك ككابتن (مجلد واحد)، '
                    'وليس كل مستند بمفرده، لتسهيل المراجعة.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.h12,
          if (_step == 0) ..._basicStep(theme) else if (_step == 1) ..._licenseStep(theme) else ..._vehicleStep(theme),
        ],
      ),
    );
  }

  // ---------------- step 1 ----------------
  List<Widget> _basicStep(ThemeData theme) => <Widget>[
        Text('المعلومات الأساسية', style: theme.textTheme.titleLarge),
        Text(
          'بطاقة الرقم القومي أو جواز السفر + صورة شخصية. بياناتك تُخزن في مساحة خاصة ولا تُعرض للركاب.',
          style: theme.textTheme.bodySmall,
        ),
        AppSpacing.h16,
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'الاسم بالكامل', prefixIcon: Icon(Icons.person_outline)),
        ),
        AppSpacing.h12,
        TextField(
          controller: _idNumber,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'رقم بطاقة الرقم القومي',
            prefixIcon: Icon(Icons.badge_outlined),
          ),
        ),
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _nationality,
                decoration: const InputDecoration(labelText: 'الجنسية', prefixIcon: Icon(Icons.public_rounded)),
                items: _nationalities
                    .map((String n) => DropdownMenuItem<String>(value: n, child: Text(n)))
                    .toList(),
                onChanged: (String? value) => setState(() => _nationality = value ?? 'مصري'),
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: TextField(
                controller: _experience,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'سنوات الخبرة',
                  prefixIcon: Icon(Icons.timeline_rounded),
                ),
              ),
            ),
          ],
        ),
        AppSpacing.h12,
        _DateField(
          label: 'تاريخ الميلاد',
          value: _birthDate == null ? 'غير محدد' : Dates.dayShort(_birthDate!),
          onTap: () async {
            final DateTime? picked = await showDatePicker(
              context: context,
              initialDate: _birthDate ?? DateTime(1995),
              firstDate: DateTime(1950),
              lastDate: DateTime.now().subtract(const Duration(days: 365 * 18)),
              locale: const Locale('ar', 'EG'),
            );
            if (picked != null) setState(() => _birthDate = picked);
          },
        ),
        AppSpacing.h16,
        _DocumentTile(
          title: 'صورة شخصية (سيلفي)',
          kind: DocumentKind.selfie,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.selfie),
          uploading: _busyKeys.contains('selfie:single'),
          uploaded: _uploaded.containsKey('selfie:single'),
          onTap: () => _pick(DocumentKind.selfie, DocumentSide.single),
        ),
        _DocumentTile(
          title: 'بطاقة الرقم Carnegie — أمامي',
          kind: DocumentKind.nationalId,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.nationalId, DocumentSide.front),
          uploading: _busyKeys.contains('national_id:front'),
          uploaded: _uploaded.containsKey('national_id:front'),
          onTap: () => _pick(DocumentKind.nationalId, DocumentSide.front),
        ),
        _DocumentTile(
          title: 'بطاقة الرقم Carnegie — خلفي',
          kind: DocumentKind.nationalId,
          side: DocumentSide.back,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.nationalId, DocumentSide.back),
          uploading: _busyKeys.contains('national_id:back'),
          uploaded: _uploaded.containsKey('national_id:back'),
          onTap: () => _pick(DocumentKind.nationalId, DocumentSide.back),
        ),
        _DocumentTile(
          title: 'جواز السفر (اختياري)',
          optional: true,
          kind: DocumentKind.passport,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.passport, DocumentSide.front),
          uploading: _busyKeys.contains('passport:front'),
          uploaded: _uploaded.containsKey('passport:front'),
          onTap: () => _pick(DocumentKind.passport, DocumentSide.front),
        ),
        _DocumentTile(
          title: 'فيش وتشبيه (اختياري)',
          optional: true,
          kind: DocumentKind.policeRecord,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.policeRecord),
          uploading: _busyKeys.contains('police_record:single'),
          uploaded: _uploaded.containsKey('police_record:single'),
          onTap: () => _pick(DocumentKind.policeRecord, DocumentSide.single),
        ),
        AppSpacing.h24,
        AppButton(
          label: 'حفظ واستكمال',
          loading: _saving,
          icon: Icons.arrow_back_rounded,
          onPressed: () => _saveBasics(),
        ),
        AppSpacing.h8,
        OutlinedButton(
          onPressed: _saving ? null : () => _saveBasics(continueFlow: false),
          child: const Text('حفظ واستكمال لاحقًا'),
        ),
      ];

  // ---------------- step 2 ----------------
  List<Widget> _licenseStep(ThemeData theme) => <Widget>[
        Text('رخصة القيادة', style: theme.textTheme.titleLarge),
        Text(
          'صورة أمامية وخلفية + تاريخ الانتهاء. الرخصة المنتهية لا تُقبل، وسيصلك تنبيه قبل الانتهاء بأسبوع.',
          style: theme.textTheme.bodySmall,
        ),
        AppSpacing.h16,
        _DocumentTile(
          title: 'رخصة القيادة — أمامي',
          kind: DocumentKind.drivingLicense,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.drivingLicense, DocumentSide.front),
          uploading: _busyKeys.contains('driving_license:front'),
          uploaded: _uploaded.containsKey('driving_license:front'),
          onTap: () => _pick(DocumentKind.drivingLicense, DocumentSide.front),
        ),
        _DocumentTile(
          title: 'رخصة القيادة — خلفي',
          kind: DocumentKind.drivingLicense,
          side: DocumentSide.back,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.drivingLicense, DocumentSide.back),
          uploading: _busyKeys.contains('driving_license:back'),
          uploaded: _uploaded.containsKey('driving_license:back'),
          onTap: () => _pick(DocumentKind.drivingLicense, DocumentSide.back),
        ),
        AppSpacing.h8,
        _DateField(
          label: 'تاريخ انتهاء الرخصة',
          value: _licenseExpiry == null ? 'غير محدد' : Dates.dayShort(_licenseExpiry!),
          onTap: () => _pickDate(license: true, vehicle: false),
          warn: _licenseExpiry != null && _licenseExpiry!.isBefore(DateTime.now()),
          hint: _licenseExpiry != null &&
                  _licenseExpiry!.difference(DateTime.now()).inDays <= 7 &&
                  _licenseExpiry!.isAfter(DateTime.now())
              ? 'الرخصة تنتهي خلال أسبوع — جدّدها قريبًا'
              : null,
        ),
        AppSpacing.h24,
        AppButton(
          label: 'متابعة لبيانات المركبة',
          icon: Icons.arrow_back_rounded,
          onPressed: _saveLicense,
        ),
        AppSpacing.h8,
        OutlinedButton(
          onPressed: () => setState(() => _step = 0),
          child: const Text('رجوع'),
        ),
      ];

  // ---------------- step 3 ----------------
  List<Widget> _vehicleStep(ThemeData theme) => <Widget>[
        Text('معلومات السيارة', style: theme.textTheme.titleLarge),
        Text(
          'بيانات المركبة والرخصة وصورة واضحة للوحة الأرقام. المركبة تُوثّق بعد مراجعة الإدارة.',
          style: theme.textTheme.bodySmall,
        ),
        AppSpacing.h16,
        DropdownButtonFormField<String>(
          initialValue: _vehicleType,
          decoration: const InputDecoration(labelText: 'نوع المركبة', prefixIcon: Icon(Icons.directions_car_rounded)),
          items: _vehicleTypes.entries
              .map((MapEntry<String, String> e) => DropdownMenuItem<String>(value: e.key, child: Text(e.value)))
              .toList(),
          onChanged: (String? value) => setState(() => _vehicleType = value ?? 'private'),
        ),
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _brand,
                decoration: const InputDecoration(labelText: 'الماركة'),
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: TextField(
                controller: _model,
                decoration: const InputDecoration(labelText: 'الموديل'),
              ),
            ),
          ],
        ),
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _plate,
                decoration: const InputDecoration(labelText: 'لوحة الأرقام'),
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: TextField(
                controller: _color,
                decoration: const InputDecoration(labelText: 'اللون'),
              ),
            ),
          ],
        ),
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _year,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'سنة الإنتاج'),
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: TextField(
                controller: _chassis,
                decoration: const InputDecoration(labelText: 'رقم الشاسيه'),
              ),
            ),
          ],
        ),
        AppSpacing.h12,
        TextField(
          controller: _motor,
          decoration: const InputDecoration(labelText: 'رقم الماتور'),
        ),
        AppSpacing.h16,
        _DocumentTile(
          title: 'رخصة المركبة — أمامي',
          kind: DocumentKind.vehicleLicense,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.vehicleLicense, DocumentSide.front),
          uploading: _busyKeys.contains('vehicle_license:front'),
          uploaded: _uploaded.containsKey('vehicle_license:front'),
          onTap: () => _pick(DocumentKind.vehicleLicense, DocumentSide.front),
        ),
        _DocumentTile(
          title: 'رخصة المركبة — خلفي',
          kind: DocumentKind.vehicleLicense,
          side: DocumentSide.back,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.vehicleLicense, DocumentSide.back),
          uploading: _busyKeys.contains('vehicle_license:back'),
          uploaded: _uploaded.containsKey('vehicle_license:back'),
          onTap: () => _pick(DocumentKind.vehicleLicense, DocumentSide.back),
        ),
        _DocumentTile(
          title: 'صورة المركبة مع لوحة الأرقام',
          kind: DocumentKind.vehiclePhoto,
          status: ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(DocumentKind.vehiclePhoto),
          uploading: _busyKeys.contains('vehicle_photo:single'),
          uploaded: _uploaded.containsKey('vehicle_photo:single'),
          onTap: () => _pick(DocumentKind.vehiclePhoto, DocumentSide.single),
        ),
        AppSpacing.h8,
        _DateField(
          label: 'تاريخ انتهاء رخصة المركبة',
          value: _vehicleLicenseExpiry == null ? 'غير محدد' : Dates.dayShort(_vehicleLicenseExpiry!),
          onTap: () => _pickDate(license: false, vehicle: true),
          warn: _vehicleLicenseExpiry != null && _vehicleLicenseExpiry!.isBefore(DateTime.now()),
        ),
        AppSpacing.h24,
        AppButton(
          label: 'إرسال للمراجعة',
          icon: Icons.send_rounded,
          loading: _saving,
          onPressed: _submitVehicle,
        ),
        AppSpacing.h8,
        OutlinedButton(
          onPressed: () => setState(() => _step = 1),
          child: const Text('رجوع'),
        ),
      ];
}

/// Vehicle type labels mirrored from the entity so the onboarding form stays readable.
class VehicleTypeLabels {
  const VehicleTypeLabels._();

  static const Map<String, String> labels = <String, String>{
    'private': 'ملاكي',
    'van': 'فان',
    'fine': 'كيوت',
    'scooter': 'سكوتر',
    'tricycle': 'تروسيكل',
    'quarter_ton': 'ربع نقل',
    'half_ton': 'نص نقل',
  };
}


class _DocumentTile extends StatelessWidget {
  const _DocumentTile({
    required this.title,
    required this.kind,
    required this.status,
    required this.uploading,
    required this.uploaded,
    required this.onTap,
    this.side = DocumentSide.single,
    this.optional = false,
  });

  final String title;
  final DocumentKind kind;
  final DocumentSide side;
  final DocumentStatus? status;
  final bool uploading;
  final bool uploaded;
  final bool optional;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DocumentStatus effective = status ??
        (uploaded ? DocumentStatus.pending : DocumentStatus.missing);
    final Color color = switch (effective) {
      DocumentStatus.approved => AppColors.accent,
      DocumentStatus.pending => AppColors.warning,
      DocumentStatus.rejected => AppColors.danger,
      DocumentStatus.missing => AppColors.textSecondary,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: AppCard(
        onTap: uploading ? null : onTap,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
        child: Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: AppRadius.smAll),
              child: uploading
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      effective == DocumentStatus.approved
                          ? Icons.verified_rounded
                          : Icons.upload_file_rounded,
                      size: 18,
                      color: color,
                    ),
            ),
            AppSpacing.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: theme.textTheme.bodyMedium),
                  Text(
                    optional ? 'اختياري' : kind.label,
                    style: theme.textTheme.labelSmall?.copyWith(fontSize: 10),
                  ),
                ],
              ),
            ),
            StatusBadge(label: effective.label, color: color),
          ],
        ),
      ),
    );
  }
}


class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onTap,
    this.warn = false,
    this.hint,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final bool warn;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InkWell(
          borderRadius: AppRadius.smAll,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              borderRadius: AppRadius.smAll,
              border: Border.all(color: warn ? AppColors.danger : theme.dividerColor),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.event_rounded,
                  size: 18,
                  color: warn ? AppColors.danger : AppColors.primary,
                ),
                AppSpacing.w8,
                Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
                Text(value, style: theme.textTheme.titleSmall),
              ],
            ),
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(hint!, style: theme.textTheme.labelSmall?.copyWith(color: AppColors.warning)),
          ),
        if (warn)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'التاريخ منتهي — يجب تحديث الوثيقة',
              style: theme.textTheme.labelSmall?.copyWith(color: AppColors.danger),
            ),
          ),
        AppSpacing.h8,
      ],
    );
  }
}