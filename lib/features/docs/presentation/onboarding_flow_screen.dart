import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/app_config.dart';
import '../../../core/router/app_router.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/format/field_validators.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../captain/presentation/providers/captain_providers.dart';
import '../../support/domain/entities/support_models.dart';
import '../../support/presentation/notification_center.dart';
import '../data/document_matrix_provider.dart';
import '../domain/document_matrix.dart';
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
  bool _gateLoading = true;
  String? _gateError;
  RoleActivationState? _gate;
  bool _openingCaptain = false;
  bool _redirecting = false;

  final TextEditingController _name = TextEditingController();
  final TextEditingController _idNumber = TextEditingController();
  final TextEditingController _experience = TextEditingController(text: '2');
  final TextEditingController _brand = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _plate = TextEditingController();
  final TextEditingController _color = TextEditingController(text: 'أبيض');
  final TextEditingController _year = TextEditingController(text: '${DateTime.now().year}');
  final TextEditingController _chassis = TextEditingController();
  final TextEditingController _motor = TextEditingController();

  String _nationality = 'مصري';
  String? _gender;
  DateTime? _birthDate = DateTime(1995, 1, 1);
  DateTime? _licenseExpiry = DateTime.now().add(const Duration(days: 365));
  DateTime? _vehicleLicenseExpiry = DateTime.now().add(const Duration(days: 365));
  String _vehicleType = 'scooter';
  bool _saving = false;
  String? _governorateId;
  List<Map<String, dynamic>> _governorates = <Map<String, dynamic>>[];
  Map<String, int> _minYears = Map<String, int>.from(_minYearByVehicle);

  static const List<String> _nationalities = <String>['مصري', 'سوداني', 'سوري', 'يمني', 'ليبي', 'أخرى'];

  /// Phase 1 enables only the motorbike; other types are shown as
  /// "coming soon" so a captain can still upload documents for them.
  static const Map<String, String> _vehicleTypes = <String, String>{
    'scooter': 'موتوسيكل',
    'sedan': 'سيارة سيدان',
    'suv': 'سيارة دفع رباعي',
    'pickup': 'بيك أب',
    'truck': 'شاحنة',
  };

  static const Set<String> _enabledVehicleTypes = <String>{'scooter'};

  static const Map<String, List<String>> _vehicleMakes = <String, List<String>>{
    'Daihatsu': <String>['Daihatsu 4', 'Daihatsu 6'],
    'Yamaha': <String>['YBR 125', 'FZ 150'],
    'Honda': <String>['CG 125', 'CB 150'],
    'Suzuki': <String>['GS 150', 'GR 150'],
    'Toyota': <String>['Corolla', 'Hilux'],
  };

  static const Map<String, int> _minYearByVehicle = <String, int>{
    'scooter': 2009,
    'sedan': 2005,
    'suv': 2008,
    'pickup': 2006,
    'truck': 2007,
  };

  @override
  void initState() {
    super.initState();
    final String? currentName = ref.read(currentUserProvider)?.name;
    if (currentName != null && currentName.isNotEmpty) _name.text = currentName;
    _loadMinYears();
    _loadGovernorates();
    _loadGate();
  }

  Future<void> _loadGate({bool showSpinner = true}) async {
    if (showSpinner && mounted) {
      setState(() {
        _gateLoading = true;
        _gateError = null;
      });
    }
    try {
      final RoleActivationState state =
          await ref.read(documentsRepositoryProvider).captainActivation();
      if (!mounted) return;
      setState(() {
        _gate = state;
        _gateLoading = false;
        _gateError = null;
      });
      if (state.stage == RoleActivationStage.approved) {
        await _openCaptain();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _gateLoading = false;
        _gateError = AppErrors.message(error);
      });
    }
  }

  /// Everything approved: make captain the active role and open the captain
  /// screen without showing the registration form again.
  Future<void> _openCaptain() async {
    if (_openingCaptain) return;
    _openingCaptain = true;
    if (mounted) setState(() => _redirecting = true);
    try {
      final AppUser? user = ref.read(authControllerProvider).valueOrNull;
      if (user == null) return;
      if (!user.isCaptain) {
        try {
          await ref.read(authControllerProvider.notifier).switchActiveRole(UserRole.captain);
        } catch (error) {
          final String raw = error.toString();
          if (raw.contains('role_not_held') || raw.contains('role_not_approved')) {
            await ref.read(documentsRepositoryProvider).requestRoleActivation(UserRole.captain);
            await ref.read(authControllerProvider.notifier).switchActiveRole(UserRole.captain);
          } else {
            rethrow;
          }
        }
      }
      if (mounted) context.go(AppRoutes.captainHome);
    } catch (error) {
      if (mounted) {
        setState(() {
          _redirecting = false;
          _gateError = AppErrors.message(error);
        });
      }
    } finally {
      _openingCaptain = false;
    }
  }

  /// What this paper's state is, from the same rows the documents screen shows.
  ///
  /// The matrix comes first: it is the list the customer sees under «مستنداتي»,
  /// so the form cannot tell a man his approved ID card is still «مطلوبة» while
  /// the page above him ticks it green. The gate and the summary are fallbacks
  /// for the case where the matrix has not loaded yet.
  DocumentStatus _docStatus(DocumentKind kind, [DocumentSide side = DocumentSide.single]) {
    // The activation gate first: it is the only source that carries the reason a
    // paper was rejected, and a rejection is what reopens the upload form.
    final RoleRequiredDoc? req = _gate?.find(kind, side);
    if (req != null) return req.status;
    // Then the matrix — the same rows «مستنداتي» shows. It used to be read only
    // by that screen, so this form could tell a man his approved ID card was
    // still «مطلوبة» while the page above him ticked it green.
    for (final MatrixPaper paper
        in ref.watch(documentMatrixProvider).valueOrNull ?? const <MatrixPaper>[]) {
      if (paper.kind == kind && paper.side == side) return paper.status;
    }
    return ref.watch(documentsSummaryProvider).valueOrNull?.statusOf(kind, side) ??
        DocumentStatus.missing;
  }

  String? _rejectReason(DocumentKind kind, [DocumentSide side = DocumentSide.single]) =>
      _gate?.find(kind, side)?.rejectReason;

  Future<void> _loadMinYears() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final List<dynamic> rows = await Supabase.instance.client
          .from('app_settings')
          .select('key, value')
          .inFilter('key', <String>['vehicle_min_years', 'vehicle_details']);
      final Map<String, int> parsed = <String, int>{};
      for (final dynamic raw in rows) {
        if (raw is! Map) continue;
        final String key = (raw['key'] ?? '').toString();
        final Object? value = raw['value'];
        if (value is! Map) continue;
        if (key == 'vehicle_min_years') {
          for (final MapEntry<dynamic, dynamic> e in value.entries) {
            if (e.value is num) parsed[e.key.toString()] = (e.value as num).toInt();
          }
        } else if (key == 'vehicle_details') {
          // The admin sets the minimum production year per vehicle on the
          // vehicles page. Ride vehicles are stored under `ride:<key>`.
          int? readYear(String detailKey) {
            final Object? entry = value[detailKey];
            if (entry is Map && entry['min_year'] is num) {
              return (entry['min_year'] as num).toInt();
            }
            return null;
          }

          final int? scooterYear = readYear('ride:scooter');
          if (scooterYear != null) parsed['scooter'] = scooterYear;
          final int? sedanYear = readYear('ride:private');
          if (sedanYear != null) parsed['sedan'] = sedanYear;
        }
      }
      if (parsed.isNotEmpty && mounted) {
        setState(() => _minYears = <String, int>{..._minYearByVehicle, ...parsed});
      }
    } catch (_) {
      // Keep defaults on any failure.
    }
  }

  Future<void> _loadGovernorates() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final List<dynamic> rows = await Supabase.instance.client
          .from('governorates')
          .select('id, name_ar, active')
          .order('sort_order', ascending: true);
      if (mounted) {
        setState(() => _governorates = rows.cast<Map<String, dynamic>>());
      }
    } catch (_) {
      // Keep empty on failure.
    }
  }

  List<DropdownMenuItem<String>> _governorateItems() {
    // `governorates` has one flag, `active`: the row was selected with
    // `service_active`, which no such column exists, so the whole read failed and
    // the list came back empty every time. An active governorate is the service.
    final List<Map<String, dynamic>> active = _governorates
        .where((Map<String, dynamic> g) => g['active'] == true)
        .toList();
    final List<Map<String, dynamic>> coming = _governorates
        .where((Map<String, dynamic> g) => g['active'] != true)
        .toList();
    final List<DropdownMenuItem<String>> items = <DropdownMenuItem<String>>[];
    if (active.isNotEmpty) {
      items.add(const DropdownMenuItem<String>(enabled: false, value: null, child: Text('خدمة نشطة')));
      items.addAll(active.map((Map<String, dynamic> g) => DropdownMenuItem<String>(
            value: g['id'] as String,
            child: Text(g['name_ar'] as String),
          )));
    }
    if (coming.isNotEmpty) {
      items.add(const DropdownMenuItem<String>(enabled: false, value: null, child: Text('قريباً')));
      items.addAll(coming.map((Map<String, dynamic> g) => DropdownMenuItem<String>(
            enabled: false,
            value: g['id'] as String,
            child: Text(g['name_ar'] as String),
          )));
    }
    return items;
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
      if (kind == DocumentKind.nationalId) await _syncGenderVerification();
      await ref.read(documentsRepositoryProvider).requestRoleActivation();
      ref.invalidate(documentsSummaryProvider);
      if (mounted) {
        showAppSnack(context, context.l10n.t('docUploadedSnack', <String, Object?>{'document': context.l10n.t(kind.labelKey)}));
        await _loadGate(showSpinner: false);
      }
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busyKeys.remove(key));
    }
  }

  /// Sends the national ID + chosen gender for admin review once both sides
  /// (or at least the front) are uploaded. A failure here never blocks the
  /// document upload itself — the captain can retry from «حسابي».
  Future<void> _syncGenderVerification() async {
    final String? gender = _gender;
    final String? front = _uploaded['national_id:front'];
    final String? back = _uploaded['national_id:back'];
    if (gender == null || front == null) return;
    try {
      await ref.read(documentsRepositoryProvider).submitGenderVerification(
            gender: gender,
            idFrontPath: front,
            idBackPath: back,
          );
      await ref.read(authControllerProvider.notifier).refreshProfile();
    } catch (_) {
      // The admin review is best-effort here; retrying is possible later.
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
    if (_gender == null) {
      showAppSnack(context, 'اختر النوع كما هو في بطاقة الرقم القومي', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(authControllerProvider.notifier).updateProfile(
            name: _name.text.trim(),
            nationality: _nationality,
            birthDate: _birthDate,
            gender: _gender,
          );
      await ref.read(documentsRepositoryProvider).saveCaptainBasics(
            fullName: _name.text.trim(),
            nationality: _nationality,
            birthDate: _birthDate,
            experienceYears: _experience.text,
            gender: _gender,
            operatingGovernorateId: _governorateId,
          );
      await _syncGenderVerification();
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
              child: Text(context.l10n.t('phonebook_ok')),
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

  Widget _gateMessageScaffold(
    BuildContext context, {
    required ThemeData theme,
    required IconData icon,
    required Color color,
    required String title,
    required String message,
    required List<Widget> actions,
    bool showSpinner = false,
  }) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تسجيل الكابتن'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 64, color: color),
                AppSpacing.h16,
                Text(title, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
                AppSpacing.h8,
                Text(message, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
                AppSpacing.h24,
                if (showSpinner)
                  const SizedBox(height: 24, width: 24, child: CircularProgressIndicator(strokeWidth: 2.4)),
                ...actions,
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // A review notification (approve/reject) reloads the gate immediately, so
    // an approved captain leaves the under-review screen without a manual tap.
    ref.listen<AsyncValue<AppNotification>>(
      notificationCenterProvider,
      (AsyncValue<AppNotification>? previous, AsyncValue<AppNotification> next) {
        if (next.hasValue) _loadGate(showSpinner: false);
      },
    );
    if (_gateLoading) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('تسجيل الكابتن'),
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_gateError != null) {
      return _gateMessageScaffold(
        context,
        theme: theme,
        icon: Icons.cloud_off_rounded,
        color: AppColors.danger,
        title: 'تعذّر التحقق من المستندات',
        message: _gateError!,
        actions: <Widget>[
          AppButton(
            label: 'إعادة المحاولة',
            icon: Icons.refresh_rounded,
            onPressed: () => _loadGate(),
          ),
          AppSpacing.h8,
          OutlinedButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('العودة'),
          ),
        ],
      );
    }
    final RoleActivationState? gate = _gate;
    if (gate == null || gate.stage == RoleActivationStage.approved || _redirecting) {
      return _gateMessageScaffold(
        context,
        theme: theme,
        icon: Icons.verified_rounded,
        color: AppColors.accent,
        title: 'تم اعتماد مستنداتك',
        message: 'جارٍ فتح شاشة الكابتن…',
        actions: const <Widget>[],
        showSpinner: true,
      );
    }
    if (gate.stage == RoleActivationStage.suspended) {
      return _gateMessageScaffold(
        context,
        theme: theme,
        icon: Icons.block_rounded,
        color: AppColors.danger,
        title: 'دور الكابتن محظور حاليًا',
        message: 'تم إيقاف دور الكابتن لحسابك من الإدارة. تواصل مع الدعم لمعرفة السبب.',
        actions: <Widget>[
          AppButton(label: 'العودة', onPressed: () => Navigator.of(context).maybePop()),
        ],
      );
    }
    if (gate.stage == RoleActivationStage.underReview) {
      final int total = gate.docs.length;
      final int approved = gate.approvedCount;
      return Scaffold(
        appBar: AppBar(
          title: const Text('تسجيل الكابتن'),
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: <Widget>[
                Icon(Icons.hourglass_top_rounded, size: 64, color: AppColors.warning),
                AppSpacing.h16,
                Text('مستنداتك قيد المراجعة', style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
                AppSpacing.h8,
                Text(
                  'تم رفع مستنداتك بنجاح وهي الآن قيد مراجعة الإدارة ($approved من $total معتمدة). '
                  'لا يمكنك رفعها مرة أخرى حتى تنتهي المراجعة، وستُفتح شاشة الكابتن تلقائيًا بعد اعتمادها بالكامل.',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                AppSpacing.h16,
                AppCard(
                  key: const ValueKey<String>('captain-under-review-docs'),
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Column(
                    children: <Widget>[
                      for (final RoleRequiredDoc doc in gate.docs)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                doc.status == DocumentStatus.approved
                                    ? Icons.verified_rounded
                                    : Icons.schedule_rounded,
                                size: 18,
                                color: doc.status == DocumentStatus.approved
                                    ? AppColors.accent
                                    : AppColors.warning,
                              ),
                              AppSpacing.w8,
                              Expanded(child: Text(doc.labelOf(context.l10n), style: theme.textTheme.bodySmall)),
                              StatusBadge(
                                label: doc.status == DocumentStatus.approved ? 'معتمدة' : 'قيد المراجعة',
                                color: doc.status == DocumentStatus.approved
                                    ? AppColors.accent
                                    : AppColors.warning,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                AppSpacing.h20,
                AppButton(
                  label: 'إعادة التحقق',
                  icon: Icons.refresh_rounded,
                  onPressed: () => _loadGate(),
                ),
                AppSpacing.h8,
                OutlinedButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('العودة'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final AsyncValue<DocumentSummary> summary = ref.watch(documentsSummaryProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('تسجيل الكابتن'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(34),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ClipRRect(
                  borderRadius: AppRadius.pillAll,
                  child: LinearProgressIndicator(
                    value: (_step + 1) / 3,
                    minHeight: 6,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
                AppSpacing.h6,
                Text(
                  'خطوة ${_step + 1} من 3',
                  textAlign: TextAlign.end,
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 32),
            children: <Widget>[
              if (_gate?.rejectedDocs.isNotEmpty ?? false) ...<Widget>[
                AppCard(
                  color: AppColors.danger.withValues(alpha: 0.08),
                  borderColor: AppColors.danger.withValues(alpha: 0.35),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.error_outline_rounded, color: AppColors.danger),
                      AppSpacing.w8,
                      Expanded(
                        child: Text(
                          context.l10n.t('documentsRejectedLine', <String, Object?>{
                            'docs': _gate!.rejectedDocs
                                .map((RoleRequiredDoc d) => d.labelOf(context.l10n))
                                .join('، '),
                          }),
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                AppSpacing.h12,
              ],
              if (summary.valueOrNull != null) ...<Widget>[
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
              ],
              if (_step == 0) ..._basicStep(theme) else if (_step == 1) ..._licenseStep(theme) else ..._vehicleStep(theme),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- step 1 ----------------
  List<Widget> _basicStep(ThemeData theme) => <Widget>[
        Text('المعلومات الأساسية', style: theme.textTheme.titleLarge),
        AppSpacing.h4,
        Text(
          'بطاقة الرقم القومي أو جواز السفر + صورة شخصية. بياناتك تُخزن في مساحة خاصة ولا تُعرض للركاب، '
          'وتُراجعها الإدارة مجمّعة تحت اسمك ككابتن.',
          style: theme.textTheme.bodySmall,
        ),
        AppSpacing.h16,
        AppTextField(
          fieldKey: const ValueKey<String>('onboarding-name'),
          controller: _name,
          label: 'الاسم بالكامل',
          prefixIcon: Icons.person_outline,
          textInputAction: TextInputAction.next,
          fieldValidator: (String? value) => FieldValidators.text(value, minLength: 3),
          showSuccessState: true,
          reserveMessageSpace: true,
        ),
        AppSpacing.h12,
        AppTextField(
          fieldKey: const ValueKey<String>('onboarding-id-number'),
          controller: _idNumber,
          label: 'رقم بطاقة الرقم القومي',
          prefixIcon: Icons.badge_outlined,
          keyboardType: TextInputType.number,
          fieldValidator: (String? value) => FieldValidators.digits(value, minLength: 10),
          showSuccessState: true,
          reserveMessageSpace: true,
        ),
        AppSpacing.h12,
        AppDropdown<String>(
          fieldKey: const ValueKey<String>('onboarding-gender'),
          label: 'النوع (كما في بطاقة الرقم القومي)',
          icon: Icons.wc_rounded,
          value: _gender,
          items: const <String>['male', 'female'],
          labelOf: (String v) => v == 'male' ? 'ذكر' : 'أنثى',
          onChanged: (String? value) => setState(() => _gender = value),
        ),
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: AppDropdown<String>(
                fieldKey: const ValueKey<String>('onboarding-nationality'),
                label: 'الجنسية',
                icon: Icons.public_rounded,
                value: _nationality,
                items: _nationalities,
                labelOf: (String v) => v,
                onChanged: (String? value) => setState(() => _nationality = value ?? 'مصري'),
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: AppTextField(
                fieldKey: const ValueKey<String>('onboarding-experience'),
                controller: _experience,
                label: 'سنوات الخبرة',
                prefixIcon: Icons.timeline_rounded,
                keyboardType: TextInputType.number,
                fieldValidator: (String? value) =>
                    FieldValidators.digits(value, minLength: 1, maxLength: 2),
                showSuccessState: true,
                reserveMessageSpace: true,
              ),
            ),
          ],
        ),
        AppSpacing.h12,
        DropdownButtonFormField<String>(
          initialValue: _governorateId,
          decoration: const InputDecoration(
            labelText: 'محافظة العمل',
            prefixIcon: Icon(Icons.location_city_rounded),
          ),
          items: _governorateItems(),
          onChanged: (String? value) => setState(() => _governorateId = value),
        ),
        AppSpacing.h4,
        Text(
          context.l10n.t('governorateComingSoonNote'),
          style: theme.textTheme.bodySmall,
        ),
        AppSpacing.h12,
        _DateField(
          label: 'تاريخ الميلاد',
          value: _birthDate == null ? context.l10n.t('notSpecified') : Dates.dayShort(_birthDate!),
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
          status: _docStatus(DocumentKind.selfie),
          rejectReason: _rejectReason(DocumentKind.selfie),
          uploading: _busyKeys.contains('selfie:single'),
          uploaded: _uploaded.containsKey('selfie:single'),
          onTap: () => _pick(DocumentKind.selfie, DocumentSide.single),
        ),
        _DocumentTile(
          title: 'بطاقة الرقم القومي — أمامي',
          kind: DocumentKind.nationalId,
          status: _docStatus(DocumentKind.nationalId, DocumentSide.front),
          rejectReason: _rejectReason(DocumentKind.nationalId, DocumentSide.front),
          uploading: _busyKeys.contains('national_id:front'),
          uploaded: _uploaded.containsKey('national_id:front'),
          onTap: () => _pick(DocumentKind.nationalId, DocumentSide.front),
        ),
        _DocumentTile(
          title: 'بطاقة الرقم القومي — خلفي',
          kind: DocumentKind.nationalId,
          side: DocumentSide.back,
          status: _docStatus(DocumentKind.nationalId, DocumentSide.back),
          rejectReason: _rejectReason(DocumentKind.nationalId, DocumentSide.back),
          uploading: _busyKeys.contains('national_id:back'),
          uploaded: _uploaded.containsKey('national_id:back'),
          onTap: () => _pick(DocumentKind.nationalId, DocumentSide.back),
        ),
        _DocumentTile(
          title: 'جواز السفر (اختياري)',
          optional: true,
          kind: DocumentKind.passport,
          status: _docStatus(DocumentKind.passport, DocumentSide.front),
          uploading: _busyKeys.contains('passport:front'),
          uploaded: _uploaded.containsKey('passport:front'),
          onTap: () => _pick(DocumentKind.passport, DocumentSide.front),
        ),
        _DocumentTile(
          title: 'فيش وتشبيه (اختياري)',
          optional: true,
          kind: DocumentKind.policeRecord,
          status: _docStatus(DocumentKind.policeRecord),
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
        AppSpacing.h4,
        Text(
          'صورة أمامية وخلفية + تاريخ الانتهاء. الرخصة المنتهية لا تُقبل، وسيصلك تنبيه قبل الانتهاء بأسبوع.',
          style: theme.textTheme.bodySmall,
        ),
        AppSpacing.h16,
        _DocumentTile(
          title: 'رخصة القيادة — أمامي',
          kind: DocumentKind.drivingLicense,
          status: _docStatus(DocumentKind.drivingLicense, DocumentSide.front),
          rejectReason: _rejectReason(DocumentKind.drivingLicense, DocumentSide.front),
          uploading: _busyKeys.contains('driving_license:front'),
          uploaded: _uploaded.containsKey('driving_license:front'),
          onTap: () => _pick(DocumentKind.drivingLicense, DocumentSide.front),
        ),
        _DocumentTile(
          title: 'رخصة القيادة — خلفي',
          kind: DocumentKind.drivingLicense,
          side: DocumentSide.back,
          status: _docStatus(DocumentKind.drivingLicense, DocumentSide.back),
          rejectReason: _rejectReason(DocumentKind.drivingLicense, DocumentSide.back),
          uploading: _busyKeys.contains('driving_license:back'),
          uploaded: _uploaded.containsKey('driving_license:back'),
          onTap: () => _pick(DocumentKind.drivingLicense, DocumentSide.back),
        ),
        AppSpacing.h8,
        _DateField(
          label: 'تاريخ انتهاء الرخصة',
          value: _licenseExpiry == null ? context.l10n.t('notSpecified') : Dates.dayShort(_licenseExpiry!),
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
          child: Text(context.l10n.t('back')),
        ),
      ];

  // ---------------- step 3 ----------------
  List<Widget> _vehicleStep(ThemeData theme) => <Widget>[
        Text('معلومات المركبة', style: theme.textTheme.titleLarge),
        AppSpacing.h4,
        Text(
          'المرحلة الأولى مخصّصة لتوصيل الركاب بالموتوسيكل. أدخل بيانات المركبة ورخصتها وصورة واضحة للوحة الأرقام، '
          'وتُوثّق المركبة بعد مراجعة الإدارة.',
          style: theme.textTheme.bodySmall,
        ),
        AppSpacing.h16,
        AppDropdown<String>(
          fieldKey: const ValueKey<String>('onboarding-vehicle-type'),
          label: 'نوع المركبة',
          icon: Icons.two_wheeler_rounded,
          value: _vehicleType,
          items: _vehicleTypes.keys.toList(growable: false),
          labelOf: (String key) => _enabledVehicleTypes.contains(key)
              ? _vehicleTypes[key]!
              : '${_vehicleTypes[key]} (قريباً)',
          // Shown and labelled, not selectable: the type is not served yet.
          disabledOf: (String key) => !_enabledVehicleTypes.contains(key),
          onChanged: (String? value) {
            setState(() {
              _vehicleType = value ?? 'scooter';
              _brand.text = '';
              _model.text = '';
              final int minYear = _minYears[_vehicleType] ?? 2005;
              final int currentYear = DateTime.now().year;
              if (_year.text.isEmpty || (int.tryParse(_year.text) ?? 0) < minYear) {
                _year.text = '$currentYear';
              }
            });
          },
        ),
        AppSpacing.h4,
        Text(
          'المركبات غير المفعلة: يمكنك رفع أوراقك الآن، وستتاح الخدمة قريباً.',
          style: theme.textTheme.bodySmall,
        ),
        AppSpacing.h12,
        DropdownButtonFormField<String>(
          initialValue: _brand.text.isEmpty ? null : _brand.text,
          decoration: const InputDecoration(labelText: 'الماركة', prefixIcon: Icon(Icons.directions_car_rounded)),
          items: _vehicleMakes.keys
              .map((String make) => DropdownMenuItem<String>(value: make, child: Text(make)))
              .toList(),
          onChanged: (String? value) {
            setState(() {
              _brand.text = value ?? '';
              _model.text = '';
            });
          },
        ),
        AppSpacing.h12,
        DropdownButtonFormField<String>(
          initialValue: _model.text.isEmpty ? null : _model.text,
          decoration: const InputDecoration(labelText: 'الموديل', prefixIcon: Icon(Icons.tune_rounded)),
          items: (_vehicleMakes[_brand.text] ?? <String>[])
              .map((String model) => DropdownMenuItem<String>(value: model, child: Text(model)))
              .toList(),
          onChanged: (String? value) => setState(() => _model.text = value ?? ''),
        ),
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: AppTextField(
                fieldKey: const ValueKey<String>('onboarding-plate'),
                controller: _plate,
                label: 'لوحة الأرقام',
                fieldValidator: (String? value) => FieldValidators.text(value, minLength: 3),
                showSuccessState: true,
                reserveMessageSpace: true,
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: AppTextField(
                fieldKey: const ValueKey<String>('onboarding-color'),
                controller: _color,
                label: 'اللون',
                fieldValidator: (String? value) => FieldValidators.text(value, minLength: 2),
                showSuccessState: true,
                reserveMessageSpace: true,
              ),
            ),
          ],
        ),
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: int.tryParse(_year.text),
                decoration: const InputDecoration(labelText: 'سنة الإنتاج', prefixIcon: Icon(Icons.calendar_today_rounded)),
                items: List<int>.generate(
                  DateTime.now().year - (_minYears[_vehicleType] ?? 2005) + 1,
                  (int i) => DateTime.now().year - i,
                )
                    .where((int y) => y >= (_minYears[_vehicleType] ?? 2005))
                    .map((int y) => DropdownMenuItem<int>(value: y, child: Text('$y')))
                    .toList(),
                onChanged: (int? value) => setState(() => _year.text = value?.toString() ?? ''),
              ),
            ),
            AppSpacing.w8,
            Expanded(
              child: AppTextField(
                fieldKey: const ValueKey<String>('onboarding-chassis'),
                controller: _chassis,
                label: 'رقم الشاسيه',
                fieldValidator: (String? value) => FieldValidators.text(value, minLength: 4),
                showSuccessState: true,
                reserveMessageSpace: true,
              ),
            ),
          ],
        ),
        AppSpacing.h12,
        AppTextField(
          fieldKey: const ValueKey<String>('onboarding-motor'),
          controller: _motor,
          label: 'رقم الماتور',
          fieldValidator: (String? value) => FieldValidators.text(value, minLength: 4),
          showSuccessState: true,
          reserveMessageSpace: true,
        ),
        AppSpacing.h16,
        _DocumentTile(
          title: 'رخصة المركبة — أمامي',
          kind: DocumentKind.vehicleLicense,
          status: _docStatus(DocumentKind.vehicleLicense, DocumentSide.front),
          rejectReason: _rejectReason(DocumentKind.vehicleLicense, DocumentSide.front),
          uploading: _busyKeys.contains('vehicle_license:front'),
          uploaded: _uploaded.containsKey('vehicle_license:front'),
          onTap: () => _pick(DocumentKind.vehicleLicense, DocumentSide.front),
        ),
        _DocumentTile(
          title: 'رخصة المركبة — خلفي',
          kind: DocumentKind.vehicleLicense,
          side: DocumentSide.back,
          status: _docStatus(DocumentKind.vehicleLicense, DocumentSide.back),
          rejectReason: _rejectReason(DocumentKind.vehicleLicense, DocumentSide.back),
          uploading: _busyKeys.contains('vehicle_license:back'),
          uploaded: _uploaded.containsKey('vehicle_license:back'),
          onTap: () => _pick(DocumentKind.vehicleLicense, DocumentSide.back),
        ),
        _DocumentTile(
          title: 'صورة المركبة مع لوحة الأرقام',
          kind: DocumentKind.vehiclePhoto,
          status: _docStatus(DocumentKind.vehiclePhoto),
          rejectReason: _rejectReason(DocumentKind.vehiclePhoto),
          uploading: _busyKeys.contains('vehicle_photo:single'),
          uploaded: _uploaded.containsKey('vehicle_photo:single'),
          onTap: () => _pick(DocumentKind.vehiclePhoto, DocumentSide.single),
        ),
        AppSpacing.h8,
        _DateField(
          label: 'تاريخ انتهاء رخصة المركبة',
          value: _vehicleLicenseExpiry == null ? context.l10n.t('notSpecified') : Dates.dayShort(_vehicleLicenseExpiry!),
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
          child: Text(context.l10n.t('back')),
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
    this.rejectReason,
  });

  final String title;
  final DocumentKind kind;
  final DocumentSide side;
  final DocumentStatus? status;
  final bool uploading;
  final bool uploaded;
  final bool optional;
  final String? rejectReason;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DocumentStatus effective = status ??
        (uploaded ? DocumentStatus.pending : DocumentStatus.missing);
    // A pending or approved document is locked: no re-upload until review.
    final bool locked = effective == DocumentStatus.pending || effective == DocumentStatus.approved;
    final Color color = switch (effective) {
      DocumentStatus.approved => AppColors.accent,
      DocumentStatus.pending => AppColors.warning,
      DocumentStatus.rejected => AppColors.danger,
      DocumentStatus.missing => AppColors.textSecondary,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: AppCard(
        onTap: uploading || locked ? null : onTap,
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
                    optional ? context.l10n.t('docOptional') : context.l10n.t(kind.labelKey),
                    style: theme.textTheme.labelSmall?.copyWith(fontSize: 12),
                  ),
                  if (rejectReason != null && rejectReason!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'سبب الرفض: $rejectReason',
                        style: theme.textTheme.labelSmall?.copyWith(fontSize: 12, color: AppColors.danger),
                      ),
                    ),
                ],
              ),
            ),
            StatusBadge(label: context.l10n.t(effective.labelKey), color: color),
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