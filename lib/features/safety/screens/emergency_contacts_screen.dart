import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/phonebook_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/phonebook_picker.dart';
import '../data/safety_exception.dart';
import '../data/safety_settings.dart';
import '../providers/safety_providers.dart';

/// `/settings/emergency` — up to three trusted contacts with add / edit / delete.
///
/// Adding offers both ways a rider expects: «اختيار من جهات الاتصال» reads the
/// device phonebook (name + number prefilled), and the same dialog keeps the
/// manual fields for a number that is not saved on the phone.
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
    final EmergencyContact? result = await showDialog<EmergencyContact>(
      context: context,
      builder: (BuildContext dialogContext) => _ContactDialog(initial: existing),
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

class _ContactDialog extends StatefulWidget {
  const _ContactDialog({this.initial});

  final EmergencyContact? initial;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initial?.name ?? '');
  late final TextEditingController _phone =
      TextEditingController(text: widget.initial?.phone ?? '');
  late final TextEditingController _relation =
      TextEditingController(text: widget.initial?.relation ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _relation.dispose();
    super.dispose();
  }

  /// Reads the phonebook and prefills name + number. A refused permission is
  /// handled by the picker itself (retry / open settings), and the manual
  /// fields below are always available as the fallback.
  Future<void> _pickFromPhonebook() async {
    final PhonebookContact? picked = await showPhonebookPicker(context);
    if (picked == null || !mounted) return;
    setState(() {
      _name.text = picked.name;
      _phone.text = PhonebookService.normalizeEgyptian(picked.phone);
      _error = null;
    });
  }

  void _submit() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'أدخل اسم جهة الاتصال');
      return;
    }
    final String? phoneError = egyptianPhoneError(_phone.text);
    if (phoneError != null) {
      setState(() => _error = phoneError);
      return;
    }
    Navigator.of(context).pop(
      EmergencyContact(name: name, phone: _phone.text.trim(), relation: _relation.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null ? 'جهة اتصال جديدة' : 'تعديل جهة الاتصال'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey<String>('emergency-pick-contact'),
                onPressed: _pickFromPhonebook,
                icon: const Icon(Icons.contacts_rounded, size: 18),
                label: const Text('اختيار من جهات الاتصال'),
              ),
            ),
            AppSpacing.h8,
            Text(
              'أو أدخل البيانات يدوياً',
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h12,
            TextField(
              key: const ValueKey<String>('emergency-name-field'),
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            AppSpacing.h12,
            TextField(
              key: const ValueKey<String>('emergency-phone-field'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'رقم الهاتف', hintText: '01xxxxxxxxx'),
            ),
            AppSpacing.h12,
            TextField(
              key: const ValueKey<String>('emergency-relation-field'),
              controller: _relation,
              decoration: const InputDecoration(labelText: 'صفة القرابة (اختياري)'),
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
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('emergency-cancel-contact'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey<String>('emergency-save-contact'),
          onPressed: _submit,
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
