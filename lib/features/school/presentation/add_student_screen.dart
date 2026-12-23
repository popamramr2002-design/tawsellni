import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/field_validators.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/format/numbers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/buttons.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/widgets/address_picker_sheet.dart';
import '../domain/entities/school_models.dart';
import '../domain/entities/student_models.dart';
import 'providers/school_providers.dart';

/// `/school/add-student` — registers one child: identity, school, home point,
/// two emergency numbers and the billing plan.
///
/// Gated by `school_parent_enabled`.
class AddStudentScreen extends ConsumerStatefulWidget {
  const AddStudentScreen({super.key});

  static const String screenKey = 'school-add-student-screen';

  @override
  ConsumerState<AddStudentScreen> createState() => _AddStudentScreenState();
}

class _AddStudentScreenState extends ConsumerState<AddStudentScreen> {
  static const List<String> _bloodTypes = <String>[
    'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-',
  ];

  final TextEditingController _name = TextEditingController();
  final TextEditingController _grade = TextEditingController();
  final TextEditingController _medical = TextEditingController();
  final List<TextEditingController> _contactNames = <TextEditingController>[
    TextEditingController(),
  ];
  final List<TextEditingController> _contactPhones = <TextEditingController>[
    TextEditingController(),
  ];

  School? _school;
  GeoPoint? _pickup;
  DateTime? _birthDate;

  /// 'male' / 'female'; null until the guardian picks one, so an untouched form
  /// never records a gender nobody chose.
  String? _gender;
  String? _blood;
  InvoicePeriod _plan = InvoicePeriod.monthly;

  @override
  void dispose() {
    _name.dispose();
    _grade.dispose();
    _medical.dispose();
    for (final TextEditingController controller in _contactNames) {
      controller.dispose();
    }
    for (final TextEditingController controller in _contactPhones) {
      controller.dispose();
    }
    super.dispose();
  }

  void _addContact() => setState(() {
        _contactNames.add(TextEditingController());
        _contactPhones.add(TextEditingController());
      });

  void _removeContact(int index) => setState(() {
        if (_contactNames.length == 1) return;
        _contactNames.removeAt(index).dispose();
        _contactPhones.removeAt(index).dispose();
      });

  Future<void> _pickSchool(List<School> schools) async {
    final School? picked = await showModalBottomSheet<School>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: AppSpacing.sheet,
          children: <Widget>[
            Text('اختر مدرسة الطفل', style: AppTextStyles.h3(AppColors.textPrimary)),
            AppSpacing.h8,
            for (final School school in schools)
              ListTile(
                key: ValueKey<String>('school-option-${school.id}'),
                leading: const Icon(Icons.school_rounded),
                title: Text(school.name),
                subtitle: Text('${school.area} • ${school.stages.join(' / ')}'),
                onTap: () => Navigator.of(sheetContext).pop(school),
              ),
          ],
        ),
      ),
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

  Future<void> _pickBirthDate() async {
    final DateTime today = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(today.year - 8, 1, 1),
      firstDate: DateTime(today.year - 18, 1, 1),
      lastDate: today,
      helpText: 'تاريخ ميلاد الطالب',
    );
    if (picked != null) setState(() => _birthDate = picked);
  }

  Future<void> _submit() async {
    final School? school = _school;
    if (school == null) {
      AppToast.error(context, 'اختر المدرسة أولًا.');
      return;
    }
    final SchoolSubscription? line = _lineFrom(
      ref.read(mySchoolSubscriptionsProvider).value ?? const <SchoolSubscription>[],
      school.id,
    );
    final List<EmergencyContact> contacts = <EmergencyContact>[
      for (int i = 0; i < _contactNames.length; i++)
        if (_contactNames[i].text.trim().isNotEmpty || _contactPhones[i].text.trim().isNotEmpty)
          EmergencyContact(
            name: _contactNames[i].text.trim(),
            phone: _contactPhones[i].text.replaceAll(RegExp(r'\s+'), ''),
          ),
    ];
    final StudentDraft draft = StudentDraft(
      guardianId: ref.read(currentUserProvider)?.id ?? '',
      lineId: line?.id,
      name: _name.text,
      grade: _grade.text,
      schoolId: school.id,
      schoolName: school.name,
      plan: _plan,
      birthDate: _birthDate,
      gender: _gender,
      bloodType: _blood,
      medicalNotes: _medical.text.trim().isEmpty ? null : _medical.text.trim(),
      pickupAddress: _pickup?.address ?? '',
      pickupLat: _pickup?.lat ?? 0,
      pickupLng: _pickup?.lng ?? 0,
      emergencyContacts: contacts,
    );
    final Student? saved = await ref.read(addStudentProvider.notifier).submit(draft);
    if (!mounted) return;
    if (saved == null) {
      AppToast.error(context, ref.read(addStudentProvider).error ?? 'تعذّر حفظ البيانات.');
      return;
    }
    AppToast.success(context, 'تم تسجيل ${saved.name}.');
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.school);
    }
  }

  /// The seat this child will ride: an existing live subscription for the same
  /// school, or none (the admin assigns a line after registration).
  static SchoolSubscription? _lineFrom(List<SchoolSubscription> lines, String schoolId) {
    for (final SchoolSubscription line in lines) {
      if (line.schoolId == schoolId && line.isLive) return line;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bool submitting = ref.watch(addStudentProvider).submitting;
    final List<School> schools =
        ref.watch(schoolsProvider).value ?? const <School>[];
    final List<SchoolSubscription> lines =
        ref.watch(mySchoolSubscriptionsProvider).value ?? const <SchoolSubscription>[];
    final SchoolSubscription? line =
        _school == null ? null : _lineFrom(lines, _school!.id);
    final double? monthly = line?.monthlyPrice;

    return Scaffold(
      key: const ValueKey<String>(AddStudentScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('تسجيل طالب'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: AppSpacing.page,
                children: <Widget>[
                  AppTextField(
                    controller: _name,
                    label: 'اسم الطالب',
                    hint: 'كما في شهادة المدرسة',
                    fieldKey: const ValueKey<String>('student-name'),
                    prefixIcon: Icons.child_care_rounded,
                    textInputAction: TextInputAction.next,
                  ),
                  AppSpacing.h12,
                  AppTextField(
                    controller: _grade,
                    label: 'الصف الدراسي',
                    hint: 'مثال: الصف الثالث الابتدائي',
                    fieldKey: const ValueKey<String>('student-grade'),
                    prefixIcon: Icons.menu_book_rounded,
                  ),
                  AppSpacing.h12,
                  AppCard(
                    key: const ValueKey<String>('student-school'),
                    onTap: schools.isEmpty ? null : () => _pickSchool(schools),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.school_rounded, color: AppColors.primary),
                        AppSpacing.w12,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                _school?.name ?? 'اختر المدرسة',
                                style: AppTextStyles.h4(AppColors.textPrimary),
                              ),
                              Text(
                                _school == null
                                    ? 'المدارس المتعاقدة مع عمهم'
                                    : '${_school!.area} • ${_school!.stages.join(' / ')}',
                                style: AppTextStyles.caption11(AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_left_rounded),
                      ],
                    ),
                  ),
                  AppSpacing.h12,
                  AppCard(
                    key: const ValueKey<String>('student-pickup'),
                    onTap: _pickPickup,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.location_on_rounded, color: AppColors.primary),
                        AppSpacing.w12,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                _pickup?.address ?? 'مكان سكن الطالب',
                                style: AppTextStyles.h4(AppColors.textPrimary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                'نقطة الالتقاء اليومية مع الحافلة',
                                style: AppTextStyles.caption11(AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_left_rounded),
                      ],
                    ),
                  ),
                  AppSpacing.h16,
                  Text('بيانات إضافية', style: AppTextStyles.h4(AppColors.textPrimary)),
                  AppSpacing.h8,
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Material(
                          type: MaterialType.transparency,
                          child: ListTile(
                            key: const ValueKey<String>('student-birth'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.cake_rounded),
                            title: const Text('تاريخ الميلاد'),
                            subtitle: Text(
                              _birthDate == null ? 'اختياري' : _formatDate(_birthDate!),
                            ),
                            onTap: _pickBirthDate,
                          ),
                        ),
                        const Divider(height: 1),
                        AppSpacing.h8,
                        Wrap(
                          spacing: AppSpacing.s8,
                          children: <Widget>[
                            ChoiceChip(
                              key: const ValueKey<String>('student-gender-male'),
                              label: const Text('ولد'),
                              selected: _gender == 'male',
                              onSelected: (bool selected) => setState(
                                () => _gender = selected ? 'male' : null,
                              ),
                            ),
                            ChoiceChip(
                              key: const ValueKey<String>('student-gender-female'),
                              label: const Text('بنت'),
                              selected: _gender == 'female',
                              onSelected: (bool selected) => setState(
                                () => _gender = selected ? 'female' : null,
                              ),
                            ),
                          ],
                        ),
                        AppSpacing.h8,
                        DropdownButtonFormField<String>(
                          key: const ValueKey<String>('student-blood'),
                          initialValue: _blood,
                          decoration: const InputDecoration(labelText: 'فصيلة الدم'),
                          items: <DropdownMenuItem<String>>[
                            for (final String type in _bloodTypes)
                              DropdownMenuItem<String>(value: type, child: Text(type)),
                          ],
                          onChanged: (String? value) => setState(() => _blood = value),
                        ),
                        AppSpacing.h12,
                        AppTextField(
                          controller: _medical,
                          label: 'ملاحظات طبية',
                          hint: 'حساسية، أدوية، أو احتياج خاص',
                          fieldKey: const ValueKey<String>('student-medical'),
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.h16,
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'جهات اتصال الطوارئ',
                          style: AppTextStyles.h4(AppColors.textPrimary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton.icon(
                        key: const ValueKey<String>('student-add-contact'),
                        onPressed: _addContact,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('إضافة'),
                      ),
                    ],
                  ),
                  for (int i = 0; i < _contactNames.length; i++) ...<Widget>[
                    AppCard(
                      key: ValueKey<String>('student-contact-$i'),
                      child: Column(
                        children: <Widget>[
                          AppTextField(
                            controller: _contactNames[i],
                            label: 'الاسم',
                            fieldKey: ValueKey<String>('contact-name-$i'),
                          ),
                          AppSpacing.h8,
                          AppTextField(
                            controller: _contactPhones[i],
                            label: 'الموبايل',
                            hint: '01xxxxxxxxx',
                            fieldKey: ValueKey<String>('contact-phone-$i'),
                            keyboardType: TextInputType.phone,
                            // Says which rule it broke as the reader types, and
                            // turns green once the number is one.
                            fieldValidator: FieldValidators.phone,
                            showSuccessState: true,
                            reserveMessageSpace: true,
                            inputFormatters: <TextInputFormatter>[
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(11),
                            ],
                          ),
                          if (_contactNames.length > 1)
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: TextButton(
                                key: ValueKey<String>('contact-remove-$i'),
                                onPressed: () => _removeContact(i),
                                child: Text('حذف', style: AppTextStyles.caption11(AppColors.danger)),
                              ),
                            ),
                        ],
                      ),
                    ),
                    AppSpacing.h8,
                  ],
                  AppSpacing.h8,
                  Text('خطة الاشتراك', style: AppTextStyles.h4(AppColors.textPrimary)),
                  AppSpacing.h8,
                  Wrap(
                    spacing: AppSpacing.s8,
                    runSpacing: AppSpacing.s8,
                    children: <Widget>[
                      for (final InvoicePeriod plan in InvoicePeriod.values)
                        ChoiceChip(
                          key: ValueKey<String>('student-plan-${plan.name}'),
                          label: Text(plan.label),
                          selected: _plan == plan,
                          onSelected: (_) => setState(() => _plan = plan),
                        ),
                    ],
                  ),
                  AppSpacing.h8,
                  Text(
                    monthly == null
                        ? 'السعر يُثبَّت بعد اعتماد الخط من الإدارة.'
                        : '${Money.label(monthly)} شهريًا • ${Numbers.number(_plan.months)} أشهر = '
                            '${Money.label(monthly * _plan.months)}',
                    key: const ValueKey<String>('student-plan-total'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                  const SizedBox(height: 90),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s8,
                AppSpacing.s16,
                AppSpacing.s16,
              ),
              child: PrimaryButton(
                key: const ValueKey<String>('student-save'),
                label: 'حفظ وتسجيل',
                icon: Icons.save_rounded,
                loading: submitting,
                enabled: !submitting,
                onPressed: _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDate(DateTime value) =>
      '${value.day}/${value.month}/${value.year}';
}
