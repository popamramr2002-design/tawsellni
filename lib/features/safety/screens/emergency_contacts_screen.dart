import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/phonebook_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../data/safety_exception.dart';
import '../data/safety_settings.dart';
import '../providers/safety_providers.dart';

/// `/settings/emergency` — up to three trusted contacts with add / edit / delete.
///
/// A contact can be typed or picked from the phonebook: the device numbers are
/// read once, behind an explicit permission request, and normalised to the
/// `01xxxxxxxxx` form this screen validates.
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

/// The editor. The fields carry `emergency-contact-*` keys and the actions are
/// the shared [PrimaryButton] / [SecondaryButton], so the form reads the same as
/// every other editor in the app.
class _ContactDialog extends StatefulWidget {
  const _ContactDialog({this.initial});

  final EmergencyContact? initial;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  static const String nameError = 'أدخل اسمًا (3 أحرف على الأقل)';

  late final TextEditingController _name =
      TextEditingController(text: widget.initial?.name ?? '');
  late final TextEditingController _phone =
      TextEditingController(text: widget.initial?.phone ?? '');
  late final TextEditingController _relation =
      TextEditingController(text: widget.initial?.relation ?? '');
  String? _error;
  bool _picking = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _relation.dispose();
    super.dispose();
  }

  /// Reads the phonebook only after the rider asks for it, so a typed contact
  /// never needs a permission.
  Future<void> _pickFromPhonebook() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      const PhonebookService service = PhonebookService();
      final bool allowed = await service.requestPermission();
      if (!mounted) return;
      if (!allowed) {
        setState(() {
          _picking = false;
          _error = 'لم يُسمح بالوصول إلى جهات الاتصال. أضف الرقم يدويًا أو اسمح من إعدادات التطبيق.';
        });
        return;
      }
      final List<PhonebookContact> contacts = await service.loadContacts();
      if (!mounted) return;
      setState(() => _picking = false);
      if (contacts.isEmpty) {
        setState(() => _error = 'لا توجد أرقام محفوظة على هذا الجهاز.');
        return;
      }
      final PhonebookContact? picked = await showModalBottomSheet<PhonebookContact>(
        context: context,
        isScrollControlled: true,
        builder: (BuildContext sheetContext) => _PhonebookSheet(contacts: contacts),
      );
      if (picked == null || !mounted) return;
      setState(() {
        _name.text = picked.name;
        _phone.text = PhonebookService.normalizeEgyptian(picked.phone);
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = 'تعذّر قراءة جهات الاتصال. أضف الرقم يدويًا.';
      });
    }
  }

  void _submit() {
    final String name = _name.text.trim();
    if (name.length < 3) {
      setState(() => _error = nameError);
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
                onPressed: _picking ? null : _pickFromPhonebook,
                icon: _picking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.contacts_rounded, size: 18),
                label: Text(_picking ? 'جارٍ القراءة…' : 'اختيار من جهات الاتصال'),
              ),
            ),
            AppSpacing.h12,
            TextField(
              key: const ValueKey<String>('emergency-contact-name-field'),
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            AppSpacing.h12,
            TextField(
              key: const ValueKey<String>('emergency-contact-phone-field'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'رقم الهاتف', hintText: '01xxxxxxxxx'),
            ),
            AppSpacing.h12,
            TextField(
              key: const ValueKey<String>('emergency-contact-relation-field'),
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
      actionsPadding: const EdgeInsets.fromLTRB(AppSpacing.s16, 0, AppSpacing.s16, AppSpacing.s16),
      actions: <Widget>[
        SecondaryButton(
          label: 'إلغاء',
          expand: false,
          onPressed: () => Navigator.of(context).pop(),
        ),
        PrimaryButton(
          label: 'حفظ',
          expand: false,
          height: 48,
          onPressed: _submit,
        ),
      ],
    );
  }
}

/// The phonebook, with a search box: a long list must stay usable.
class _PhonebookSheet extends StatefulWidget {
  const _PhonebookSheet({required this.contacts});

  final List<PhonebookContact> contacts;

  @override
  State<_PhonebookSheet> createState() => _PhonebookSheetState();
}

class _PhonebookSheetState extends State<_PhonebookSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final String query = _query.trim();
    final List<PhonebookContact> shown = query.isEmpty
        ? widget.contacts
        : widget.contacts
            .where((PhonebookContact contact) =>
                contact.name.contains(query) || contact.phone.contains(query))
            .toList(growable: false);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.s16,
          right: AppSpacing.s16,
          top: AppSpacing.s16,
          bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.s16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('اختر جهة اتصال', style: AppTextStyles.h4(AppColors.textPrimary)),
            AppSpacing.h12,
            TextField(
              key: const ValueKey<String>('phonebook-search'),
              decoration: const InputDecoration(labelText: 'بحث بالاسم أو الرقم'),
              onChanged: (String value) => setState(() => _query = value),
            ),
            AppSpacing.h8,
            Flexible(
              child: shown.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppSpacing.s24),
                      child: Text('لا نتائج'),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: shown.length,
                      itemBuilder: (BuildContext context, int index) {
                        final PhonebookContact contact = shown[index];
                        return ListTile(
                          key: ValueKey<String>('phonebook-contact-$index'),
                          leading: const Icon(Icons.person_rounded),
                          title: Text(contact.name),
                          subtitle: Text(contact.phone, textDirection: TextDirection.ltr),
                          onTap: () => Navigator.of(context).pop(contact),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
