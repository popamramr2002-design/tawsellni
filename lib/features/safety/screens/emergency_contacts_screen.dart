import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../data/safety_exception.dart';
import '../data/safety_settings.dart';
import '../providers/safety_providers.dart';

/// `/settings/emergency` — up to three trusted contacts with add / edit / delete.
class EmergencyContactsScreen extends ConsumerStatefulWidget {
  const EmergencyContactsScreen({super.key});

  static const String screenKey = 'emergency-contacts-screen';

  @override
  ConsumerState<EmergencyContactsScreen> createState() => _EmergencyContactsScreenState();
}

class _EmergencyContactsScreenState extends ConsumerState<EmergencyContactsScreen> {
  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(safetySaveErrorProvider, (String? previous, String? next) {
      if (next == null) return;
      ref.read(safetySaveErrorProvider.notifier).state = null;
      showAppSnack(context, next, error: true);
    });

    final AsyncValue<SafetySettings> async = ref.watch(safetySettingsProvider);

    return Scaffold(
      key: const ValueKey<String>(EmergencyContactsScreen.screenKey),
      appBar: AppBar(title: const Text('جهات اتصال الطوارئ')),
      body: async.when(
        loading: () => StateViews.loading(label: 'جارٍ تحميل جهات الاتصال…'),
        error: (Object error, _) => Center(
          child: ErrorView(
            message: error is SafetyException ? error.message : SafetyException.load(error).message,
            onRetry: () => ref.invalidate(safetySettingsProvider),
          ),
        ),
        data: (_) => _Body(
          contacts: ref.watch(safetyControllerProvider).contacts,
          onAdd: () => _openEditor(),
          onEdit: (int index) => _openEditor(index: index),
          onDelete: _confirmDelete,
        ),
      ),
    );
  }

  Future<void> _openEditor({int? index}) async {
    final List<EmergencyContact> contacts = ref.read(safetyControllerProvider).contacts;
    final EmergencyContact? existing = index == null ? null : contacts[index];
    final EmergencyContact? result = await showModalBottomSheet<EmergencyContact>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _ContactEditorSheet(initial: existing),
    );
    if (result == null || !mounted) return;

    final SafetyController controller = ref.read(safetyControllerProvider.notifier);
    final bool ok = index == null
        ? controller.addContact(result)
        : controller.updateContact(index, result);
    if (!ok) return;
    await controller.saveNow();
    if (!mounted) return;
    if (ref.read(safetySaveErrorProvider) == null) {
      showAppSnack(context, index == null ? 'تمت إضافة جهة الاتصال' : 'تم تحديث جهة الاتصال');
    }
  }

  Future<void> _confirmDelete(int index) async {
    final SafetySettings settings = ref.read(safetyControllerProvider);
    if (index < 0 || index >= settings.contacts.length) return;
    final EmergencyContact contact = settings.contacts[index];
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext confirmContext) => AlertDialog(
        title: const Text('حذف جهة الاتصال'),
        content: Text('هل تريد حذف ${contact.name} من جهات الطوارئ؟'),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('emergency-cancel-delete'),
            onPressed: () => Navigator.of(confirmContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: const ValueKey<String>('emergency-confirm-delete'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(confirmContext).pop(true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final SafetyController controller = ref.read(safetyControllerProvider.notifier);
    if (!controller.removeContact(index)) return;
    await controller.saveNow();
    if (!mounted) return;
    if (ref.read(safetySaveErrorProvider) == null) showAppSnack(context, 'تم حذف جهة الاتصال');
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.contacts,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final List<EmergencyContact> contacts;
  final VoidCallback onAdd;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onDelete;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool full = contacts.length >= SafetySettings.maxContacts;

    return ListView(
      padding: AppSpacing.pageWide,
      children: <Widget>[
        AppCard(
          color: AppColors.warning.withValues(alpha: 0.08),
          borderColor: AppColors.warning.withValues(alpha: 0.28),
          child: Row(
            children: <Widget>[
              Icon(Icons.info_outline_rounded, color: AppColors.warning),
              AppSpacing.w12,
              Expanded(
                child: Text(
                  'يتم إبلاغ جهات الاتصال عند الضغط على زر SOS أو عند تفعيل مشاركة الرحلة.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
        AppSpacing.h16,
        SectionHeader(
          title: 'جهاتك (${contacts.length}/${SafetySettings.maxContacts})',
          subtitle: 'رقم مصري من 11 رقمًا يبدأ بـ 01',
        ),
        if (contacts.isEmpty)
          const AppCard(
            padding: EdgeInsets.zero,
            child: EmptyView(
              key: ValueKey<String>('emergency-contacts-empty'),
              title: 'لا توجد جهات اتصال',
              message: 'أضف حتى 3 أشخاص تثق بهم ليصلهم تنبيهك.',
              icon: Icons.contacts_rounded,
            ),
          )
        else
          for (int i = 0; i < contacts.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.s8),
              child: AppCard(
                key: ValueKey<String>('emergency-contact-$i'),
                onTap: () => onEdit(i),
                child: Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: AppColors.primarySoft,
                      child: Icon(Icons.person_rounded, color: AppColors.primary, size: 20),
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(contacts[i].name, style: AppTextStyles.h4(AppColors.textPrimary)),
                          Text(
                            contacts[i].relation.isEmpty ? 'جهة موثوقة' : contacts[i].relation,
                            style: AppTextStyles.caption11(AppColors.textSecondary),
                          ),
                          Text(
                            contacts[i].phone,
                            textDirection: TextDirection.ltr,
                            style: AppTextStyles.body13(AppColors.textPrimary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey<String>('emergency-contact-delete-$i'),
                      tooltip: 'حذف',
                      onPressed: () => onDelete(i),
                      icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                    ),
                  ],
                ),
              ),
            ),
        AppSpacing.h16,
        AppButton(
          key: const ValueKey<String>('emergency-add-contact'),
          label: full ? 'اكتمل العدد (3 جهات)' : 'إضافة جهة اتصال',
          icon: Icons.person_add_alt_1_rounded,
          onPressed: full ? null : onAdd,
        ),
        AppSpacing.h24,
      ],
    );
  }
}

class _ContactEditorSheet extends StatefulWidget {
  const _ContactEditorSheet({this.initial});

  final EmergencyContact? initial;

  @override
  State<_ContactEditorSheet> createState() => _ContactEditorSheetState();
}

class _ContactEditorSheetState extends State<_ContactEditorSheet> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initial?.name ?? '');
  late final TextEditingController _phone =
      TextEditingController(text: widget.initial?.phone ?? '');
  late final TextEditingController _relation =
      TextEditingController(text: widget.initial?.relation ?? '');
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _relation.dispose();
    super.dispose();
  }

  void _submit() {
    if (_saving) return;
    final String name = _name.text.trim();
    if (name.length < 3) {
      setState(() => _error = 'أدخل اسمًا (3 أحرف على الأقل)');
      return;
    }
    final String? phoneError = egyptianPhoneError(_phone.text);
    if (phoneError != null) {
      setState(() => _error = phoneError);
      return;
    }
    setState(() => _saving = true);
    Navigator.of(context).pop(
      EmergencyContact(name: name, phone: _phone.text.trim(), relation: _relation.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets insets = MediaQuery.of(context).viewInsets;
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        left: AppSpacing.s20,
        right: AppSpacing.s20,
        top: AppSpacing.s20,
        bottom: insets.bottom + AppSpacing.s16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          AppSpacing.h16,
          Text(
            widget.initial == null ? 'إضافة جهة اتصال' : 'تعديل جهة الاتصال',
            style: AppTextStyles.h3(AppColors.textPrimary),
            textAlign: TextAlign.center,
          ),
          AppSpacing.h16,
          AppTextField(
            fieldKey: const ValueKey<String>('emergency-contact-name-field'),
            controller: _name,
            label: 'الاسم',
            textInputAction: TextInputAction.next,
            validator: (String? v) => (v == null || v.trim().length < 3) ? 'اسم قصير جدًا' : null,
          ),
          AppSpacing.h12,
          AppTextField(
            fieldKey: const ValueKey<String>('emergency-contact-phone-field'),
            controller: _phone,
            label: 'رقم الهاتف',
            hint: '01xxxxxxxxx',
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            validator: (String? v) => egyptianPhoneError(v ?? ''),
          ),
          AppSpacing.h12,
          AppTextField(
            fieldKey: const ValueKey<String>('emergency-contact-relation-field'),
            controller: _relation,
            label: 'صلة القرابة (اختياري)',
          ),
          if (_error != null) ...<Widget>[
            AppSpacing.h12,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                _error!,
                key: const ValueKey<String>('emergency-contact-error'),
                style: AppTextStyles.caption11(AppColors.danger),
              ),
            ),
          ],
          AppSpacing.h16,
          Row(
            children: <Widget>[
              Expanded(
                child: SecondaryButton(
                  label: 'إلغاء',
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: PrimaryButton(
                  label: 'حفظ',
                  loading: _saving,
                  onPressed: _submit,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}