import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../auth/presentation/providers/auth_controller.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  late final TextEditingController _name;
  String _nationality = 'مصري';
  DateTime? _birthDate;
  bool _saving = false;

  static final List<String> _nationalities = <String>['مصري', 'سوداني', 'سوري', 'يمني', 'ليبي', 'أخرى'];

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserProvider);
    _name = TextEditingController(text: user?.name ?? '');
    _nationality = user?.nationality ?? 'مصري';
    _birthDate = user?.birthDate;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 3) {
      showAppSnack(context, 'اكتب الاسم بشكل صحيح', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(authControllerProvider.notifier).updateProfile(
            name: _name.text.trim(),
            nationality: _nationality,
            birthDate: _birthDate,
          );
      if (mounted) {
        showAppSnack(context, 'تم تحديث بياناتك');
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: const AppPageBar(title: 'تعديل الملف الشخصي'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
        children: <Widget>[
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'الاسم', prefixIcon: Icon(Icons.person_outline)),
          ),
          AppSpacing.h12,
          AppDropdown<String>(
            fieldKey: const ValueKey<String>('profile-nationality'),
            label: context.l10n.t('nationalityLabel'),
            icon: Icons.public_rounded,
            items: _nationalities,
            labelOf: (String n) => n,
            value: _nationality,
            onChanged: (String? value) => setState(() => _nationality = value ?? 'مصري'),
            onAddNew: (BuildContext ctx, String query) async {
              final TextEditingController controller = TextEditingController(text: query);
              final String? result = await showDialog<String>(
                context: ctx,
                builder: (BuildContext dialogContext) => AlertDialog(
                  title: Text(ctx.l10n.t('comboAddNew')),
                  content: TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.t('nationalityLabel'),
                    ),
                  ),
                  actions: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: Text(ctx.l10n.t('cancel')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
                      child: Text(ctx.l10n.t('save')),
                    ),
                  ],
                ),
              );
              controller.dispose();
              if (result == null || result.isEmpty) return null;
              // The list is the screen's, not the field's: a nationality he
              // just typed is still there the next time he opens the sheet.
              if (!_nationalities.contains(result)) {
                setState(() => _nationalities.add(result));
              }
              return result;
            },
          ),
          AppSpacing.h12,
          InkWell(
            onTap: () async {
              final DateTime? picked = await showDatePicker(
                context: context,
                initialDate: _birthDate ?? DateTime(1995),
                firstDate: DateTime(1950),
                lastDate: DateTime.now(),
                locale: const Locale('ar', 'EG'),
              );
              if (picked != null) setState(() => _birthDate = picked);
            },
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'تاريخ الميلاد',
                prefixIcon: Icon(Icons.event_rounded),
              ),
              child: Text(_birthDate == null ? 'غير محدد' : Dates.dayShort(_birthDate!)),
            ),
          ),
          AppSpacing.h24,
          AppButton(label: 'حفظ التعديلات', icon: Icons.save_rounded, loading: _saving, onPressed: _save),
          AppSpacing.h8,
          Center(
            child: Text(
              'رقم الهاتف مرتبط بحسابك ولا يمكن تغييره من هنا.',
              style: theme.textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}
