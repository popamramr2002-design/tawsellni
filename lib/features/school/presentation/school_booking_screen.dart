import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/format/numbers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/widgets/address_picker_sheet.dart';
import '../domain/entities/school_models.dart';
import 'providers/school_providers.dart';
import '../../../core/format/numbers.dart';

/// Books a monthly school seat: child, school, home point, van or private car,
/// weekly days and times, then shows the exact monthly price before sending.
class SchoolBookingScreen extends ConsumerStatefulWidget {
  const SchoolBookingScreen({super.key, this.schoolId});

  /// Pre-selects a school when the parent tapped it on the landing screen.
  final String? schoolId;

  @override
  ConsumerState<SchoolBookingScreen> createState() => _SchoolBookingScreenState();
}

class _SchoolBookingScreenState extends ConsumerState<SchoolBookingScreen> {
  final TextEditingController _child = TextEditingController();
  final TextEditingController _grade = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _notes = TextEditingController();

  School? _school;
  GeoPoint? _pickup;
  SchoolVehicle _vehicle = SchoolVehicle.van;
  final Set<int> _days = <int>{...schoolWeekdays};
  bool _roundTrip = true;
  TimeOfDay _morning = const TimeOfDay(hour: 6, minute: 45);
  TimeOfDay _return = const TimeOfDay(hour: 14, minute: 30);
  String _payment = 'cash';
  bool _submitting = false;
  bool _initialSchoolPicked = false;

  @override
  void initState() {
    super.initState();
    final AppUser? user = ref.read(currentUserProvider);
    _phone.text = (user?.phone ?? '').replaceFirst('20', '0');
  }

  @override
  void dispose() {
    _child.dispose();
    _grade.dispose();
    _phone.dispose();
    _notes.dispose();
    super.dispose();
  }

  String _formatTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  double? get _distanceKm {
    final School? school = _school;
    final GeoPoint? pickup = _pickup;
    if (school == null || pickup == null) return null;
    return schoolDistanceKm(
      fromLat: pickup.lat,
      fromLng: pickup.lng,
      toLat: school.lat,
      toLng: school.lng,
    );
  }

  SchoolQuote? get _quote {
    final double? km = _distanceKm;
    if (km == null) return null;
    return SchoolPricing.quote(
      distanceKm: km,
      vehicle: _vehicle,
      daysPerWeek: _days.length,
      roundTrip: _roundTrip,
      // The school's own price and sibling discount, set in the admin panel.
      school: _school,
    );
  }

  Future<void> _pickSchool(List<School> schools) async {
    final School? picked = await showModalBottomSheet<School>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        final ThemeData theme = Theme.of(sheetContext);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: AppSpacing.sheet,
            children: <Widget>[
              Text('اختر مدرسة الطفل', style: theme.textTheme.titleLarge),
              AppSpacing.h4,
              Text(
                'المدارس المتعاقدة مع عمهم — لو مدرسة طفلك غير موجودة تواصل مع الدعم لإضافتها.',
                style: theme.textTheme.labelSmall,
              ),
              AppSpacing.h12,
              for (final School school in schools)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primarySoft,
                    child: Icon(Icons.school_rounded, color: AppColors.primaryDark, size: 20),
                  ),
                  title: Text(school.name, style: theme.textTheme.bodyMedium),
                  subtitle: Text(
                    '${school.area} • ${school.stages.join(' / ')}',
                    style: theme.textTheme.labelSmall,
                  ),
                  trailing: _school?.id == school.id
                      ? Icon(Icons.check_circle_rounded, color: AppColors.primary)
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(school),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null) setState(() => _school = picked);
  }

  Future<void> _pickPickup() async {
    final GeoPoint? picked = await showAddressPicker(
      context,
      isPickup: true,
      title: 'حدد مكان سكن الطالب',
      initial: _pickup,
    );
    if (picked != null) setState(() => _pickup = picked);
  }

  Future<void> _pickTime({required bool morning}) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: morning ? _morning : _return,
      helpText: morning ? 'وقت انطلاق الفان صباحًا' : 'وقت العودة من المدرسة',
    );
    if (picked == null) return;
    setState(() {
      if (morning) {
        _morning = picked;
      } else {
        _return = picked;
      }
    });
  }

  Future<void> _submit() async {
    final School? school = _school;
    final GeoPoint? pickup = _pickup;
    final SchoolQuote? quote = _quote;
    if (school == null) {
      showAppSnack(context, 'اختر مدرسة الطفل أولًا', error: true);
      return;
    }
    if (pickup == null) {
      showAppSnack(context, 'حدد مكان سكن الطالب على الخريطة', error: true);
      return;
    }
    if (_child.text.trim().length < 3) {
      showAppSnack(context, 'اكتب اسم الطالب بالكامل', error: true);
      return;
    }
    if (_grade.text.trim().isEmpty) {
      showAppSnack(context, 'اكتب صف الطالب الدراسي', error: true);
      return;
    }
    final String phone = _phone.text.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^01[0-9]{9}$').hasMatch(phone)) {
      showAppSnack(context, 'رقم ولي الأمر لازم يكون 11 رقم ويبدأ بـ 01', error: true);
      return;
    }
    final String? scheduleError = SchoolPricing.validateSchedule(
      days: _days.toList(),
      morningTime: _formatTime(_morning),
      returnTime: _formatTime(_return),
      roundTrip: _roundTrip,
    );
    if (scheduleError != null) {
      showAppSnack(context, scheduleError, error: true);
      return;
    }
    final AppUser? user = ref.read(currentUserProvider);
    final DateTime now = DateTime.now();
    setState(() => _submitting = true);
    try {
      final SchoolSubscription draft = SchoolSubscription(
        id: 'line-${now.microsecondsSinceEpoch}',
        guardianId: user?.id ?? '',
        guardianName: user?.name ?? 'ولي الأمر',
        guardianPhone: phone,
        childName: _child.text.trim(),
        childGrade: _grade.text.trim(),
        schoolId: school.id,
        schoolName: school.name,
        schoolArea: school.area,
        pickupAddress: pickup.address,
        pickupLat: pickup.lat,
        pickupLng: pickup.lng,
        distanceKm: double.parse((quote?.distanceKm ?? 0).toStringAsFixed(1)), // format-ok: rounds the stored distance, the screen prints it through Numbers
        vehicle: _vehicle,
        days: schoolWeekdays.where(_days.contains).toList(),
        morningTime: _formatTime(_morning),
        returnTime: _roundTrip ? _formatTime(_return) : null,
        roundTrip: _roundTrip,
        monthlyPrice: quote?.monthly ?? 0,
        startsOn: now,
        createdAt: now,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        paymentMethod: _payment,
      );
      await ref.read(schoolRepositoryForProvider(false)).subscribe(draft);
      ref.invalidate(mySchoolSubscriptionsProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      showAppSnack(context, 'تم إرسال طلب الاشتراك. سنعتمد الكابتن ونبلغك قبل بداية الشهر.');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<School>> schoolsAsync = ref.watch(schoolsProvider);
    final List<School> schools = schoolsAsync.valueOrNull ?? const <School>[];
    if (!_initialSchoolPicked && schools.isNotEmpty) {
      _initialSchoolPicked = true;
      final String? id = widget.schoolId;
      if (id != null) {
        for (final School school in schools) {
          if (school.id == id) _school = school;
        }
      }
    }
    final double? km = _distanceKm;
    final SchoolQuote? quote = _quote;

    return Scaffold(
      appBar: AppBar(title: const Text('اشتراك توصيل مدرسة')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
        children: <Widget>[
          AppCard(
            color: AppColors.primarySoft,
            borderColor: AppColors.primary.withValues(alpha: 0.25),
            child: Row(
              children: <Widget>[
                Icon(Icons.info_outline_rounded, color: AppColors.primaryDark),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    'الاشتراك شهري ويُحسب على أيام الدراسة (٤ أسابيع). السعر يظهر كاملًا قبل الإرسال، '
                    'ولا يُخصم أي مبلغ قبل اعتماد الكابتن.',
                    style: theme.textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.h16,
          const SectionHeader(title: 'بيانات الطالب', subtitle: 'الاسم كما في شهادة المدرسة'),
          AppCard(
            child: Column(
              children: <Widget>[
                TextField(
                  controller: _child,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'اسم الطالب',
                    prefixIcon: Icon(Icons.child_care_rounded),
                  ),
                ),
                AppSpacing.h12,
                TextField(
                  controller: _grade,
                  decoration: const InputDecoration(
                    labelText: 'الصف الدراسي',
                    hintText: 'مثال: الصف الثالث الابتدائي',
                    prefixIcon: Icon(Icons.menu_book_rounded),
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.h16,
          const SectionHeader(title: 'المدرسة', subtitle: 'اختر من المدارس المتعاقدة'),
          AppCard(
            onTap: schoolsAsync.isLoading ? null : () => _pickSchool(schools),
            child: Row(
              children: <Widget>[
                Icon(Icons.school_rounded, color: AppColors.primaryDark),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _school?.name ?? 'اختر المدرسة',
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        _school == null
                            ? 'اضغط لعرض المدارس المتاحة'
                            : '${_school!.area} • ${_school!.stages.join(' / ')}',
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left_rounded),
              ],
            ),
          ),
          AppSpacing.h16,
          const SectionHeader(title: 'مكان سكن الطالب', subtitle: 'نقطة الالتقاء اليومية'),
          AppCard(
            onTap: _pickPickup,
            child: Row(
              children: <Widget>[
                Icon(Icons.location_on_rounded, color: AppColors.primaryDark),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _pickup?.address ?? 'حدد الموقع على الخريطة',
                        style: theme.textTheme.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        km == null
                            ? 'نحتاج النقطة لحساب المسافة حتى المدرسة'
                            : 'المسافة حتى المدرسة ${km.fmt(1)} كم',
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left_rounded),
              ],
            ),
          ),
          AppSpacing.h16,
          const SectionHeader(title: 'المركبة', subtitle: 'الفان يشارك المقعد، والملاكي لطفلك فقط'),
          Row(
            children: <Widget>[
              for (final SchoolVehicle vehicle in SchoolVehicle.values)
                Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      end: vehicle == SchoolVehicle.van ? AppSpacing.sm : 0,
                    ),
                    child: _VehicleCard(
                      vehicle: vehicle,
                      selected: _vehicle == vehicle,
                      onTap: () => setState(() => _vehicle = vehicle),
                    ),
                  ),
                ),
            ],
          ),
          AppSpacing.h16,
          const SectionHeader(title: 'الجدول الأسبوعي', subtitle: 'أيام الدراسة والمواعيد'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: schoolWeekdays
                      .map(
                        (int day) => FilterChip(
                          label: Text(schoolWeekdayLabel(day)),
                          selected: _days.contains(day),
                          onSelected: (bool selected) => setState(() {
                            if (selected) {
                              _days.add(day);
                            } else {
                              _days.remove(day);
                            }
                          }),
                        ),
                      )
                      .toList(),
                ),
                AppSpacing.h8,
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _roundTrip,
                  onChanged: (bool value) => setState(() => _roundTrip = value),
                  secondary: const Icon(Icons.sync_alt_rounded),
                  title: const Text('ذهاب وعودة'),
                  subtitle: Text(
                    _roundTrip
                        ? 'الفان يعود بالطالب بعد المدرسة (+80% من سعر اليوم)'
                        : 'ذهاب فقط صباحًا',
                    style: theme.textTheme.labelSmall,
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.wb_twilight_rounded),
                  title: const Text('وقت الانطلاق صباحًا'),
                  subtitle: Text(_formatTime(_morning), style: theme.textTheme.titleSmall),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: () => _pickTime(morning: true),
                ),
                if (_roundTrip) ...<Widget>[
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.nightlight_round),
                    title: const Text('وقت العودة'),
                    subtitle: Text(_formatTime(_return), style: theme.textTheme.titleSmall),
                    trailing: const Icon(Icons.edit_outlined, size: 18),
                    onTap: () => _pickTime(morning: false),
                  ),
                ],
              ],
            ),
          ),
          AppSpacing.h16,
          const SectionHeader(title: 'السعر الشهري', subtitle: 'شفاف قبل الاشتراك'),
          if (quote == null)
            AppCard(
              child: Text(
                'اختر المدرسة وحدد مكان السكن لعرض السعر الشهري بالتفصيل.',
                style: theme.textTheme.labelMedium,
              ),
            )
          else
            AppCard(
              color: AppColors.primarySoft,
              borderColor: AppColors.primary.withValues(alpha: 0.25),
              child: Column(
                children: <Widget>[
                  _PriceRow(
                    label: 'سعر يوم ${quote.roundTrip ? 'ذهاب وعودة' : 'ذهاب فقط'}',
                    value: Money.format(quote.perDay),
                  ),
                  _PriceRow(
                    label: 'أيام الأسبوع × ٤ أسابيع',
                    value: '${quote.daysPerWeek} أيام',
                  ),
                  _PriceRow(label: 'المركبة', value: quote.vehicle.label),
                  const Divider(height: 18),
                  Row(
                    children: <Widget>[
                      Text('الإجمالي الشهري', style: theme.textTheme.titleSmall),
                      const Spacer(),
                      Text(
                        Money.label(quote.monthly),
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: AppColors.primaryDark,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  if (quote.minimumApplied) ...<Widget>[
                    AppSpacing.h4,
                    Text(
                      'طُبّق الحد الأدنى للاشتراك ${Money.label(SchoolPricing.minMonthly)}.',
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                  if (quote.siblingDiscountPercent > 0) ...<Widget>[
                    AppSpacing.h4,
                    Text(
                      'الأخ الثاني في نفس الخط يدفع ${Money.label(quote.siblingMonthly)} (خصم ${Numbers.number(quote.siblingDiscountPercent.round())}٪).',
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ],
              ),
            ),
          AppSpacing.h16,
          const SectionHeader(title: 'ولي الأمر والدفع'),
          AppCard(
            child: Column(
              children: <Widget>[
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(11),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'رقم ولي الأمر',
                    prefixIcon: Icon(Icons.phone_android_rounded),
                    helperText: 'يتصل به الكابتن عند الوصول',
                  ),
                ),
                AppSpacing.h12,
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('طريقة الدفع', style: theme.textTheme.labelMedium),
                ),
                AppSpacing.h8,
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('كاش للكابتن'),
                        selected: _payment == 'cash',
                        onSelected: (_) => setState(() => _payment = 'cash'),
                      ),
                    ),
                    AppSpacing.w8,
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('خصم من المحفظة'),
                        selected: _payment == 'wallet',
                        onSelected: (_) => setState(() => _payment = 'wallet'),
                      ),
                    ),
                  ],
                ),
                AppSpacing.h12,
                TextField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات للكابتن (اختياري)',
                    hintText: 'مثال: الطالب ينتظر مع البواب، أو رقم آخر للطوارئ',
                    prefixIcon: Icon(Icons.notes_rounded),
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.h24,
          AppButton(
            label: 'إرسال طلب الاشتراك',
            icon: Icons.send_rounded,
            loading: _submitting,
            onPressed: _submit,
          ),
          AppSpacing.h8,
          Text(
            'بإرسال الطلب أنت توافق على شروط خدمة توصيل المدارس. يمكن إيقاف الاشتراك مؤقتًا من شاشة الاشتراكات.',
            style: theme.textTheme.labelSmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _VehicleCard extends StatelessWidget {
  const _VehicleCard({required this.vehicle, required this.selected, required this.onTap});

  final SchoolVehicle vehicle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return InkWell(
      borderRadius: AppRadius.mdAll,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary.withValues(alpha: 0.08) : theme.colorScheme.surface,
          borderRadius: AppRadius.mdAll,
          border: Border.all(
            color: selected ? AppColors.primary : theme.dividerColor,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          children: <Widget>[
            Icon(vehicle.icon, color: AppColors.primaryDark, size: 26),
            AppSpacing.h8,
            Text(vehicle.label, style: theme.textTheme.titleSmall, textAlign: TextAlign.center),
            Text('${vehicle.seats} مقاعد', style: theme.textTheme.labelSmall),
            AppSpacing.h4,
            Text(
              vehicle.description,
              style: theme.textTheme.labelSmall,
              textAlign: TextAlign.center,
              maxLines: 3,
            ),
            AppSpacing.h4,
            Icon(
              selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              size: 18,
              color: selected ? AppColors.primary : theme.colorScheme.outline,
            ),
          ],
        ),
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: theme.textTheme.labelSmall)),
          Text(value, style: theme.textTheme.labelMedium),
        ],
      ),
    );
  }
}
