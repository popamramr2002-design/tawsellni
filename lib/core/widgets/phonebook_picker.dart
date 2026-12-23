import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../errors/app_exception.dart';
import '../lifecycle/resume_listener.dart';
import '../l10n/ux_strings.dart';
import '../observability/app_logger.dart';
import '../services/phonebook_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// What the refusal dialog offers: grant the permission in Settings, or leave.
///
/// There is deliberately no «إعادة المحاولة»: asking again after a denial never
/// re-opens the system prompt, so the button only ever led to a dead end.
enum _PermissionChoice { settings, cancel }

/// Set once the rider has been to system Settings in this app session and still
/// did not grant the permission.
///
/// `flutter_contacts` cannot report the state without asking, so every retry
/// looked like a first refusal and reopened the same dialog: request → Settings
/// → request. After one trip the picker now returns quietly instead.
bool _refusedAfterSettings = false;

/// Opens the phonebook and returns the chosen contact, or `null` when the
/// rider cancels, shares no permission, or the phonebook has no numbers.
///
/// The permission is handled here (not by the caller) so every screen that
/// needs a phone number gets the same UX: ask → on refusal offer «فتح
/// الإعدادات» → when the rider comes back from Settings the permission is
/// re-checked and the phonebook opens, instead of the flow staying refused.
Future<PhonebookContact?> showPhonebookPicker(
  BuildContext context, {
  PhonebookService service = const PhonebookService(),
}) async {
  // Browser without the Contact Picker API (or an unsupported platform):
  // fall back to manual entry instead of a dead-end dialog.
  if (!service.isSupported) {
    return _showManualEntry(context);
  }

  // Web: the browser opens the phone's contact list itself and returns the
  // one contact the rider chose. No permission dialog is needed.
  if (!service.listsAllContacts) {
    try {
      final List<PhonebookContact> picked = await service.loadContacts();
      return picked.isEmpty ? null : picked.first;
    } on PhonebookUnavailable {
      if (context.mounted) {
        return _showManualEntry(context);
      }
      return null;
    } catch (_) {
      if (context.mounted) {
        await _showMessage(
          context,
          dialogKey: 'phonebook-error-dialog',
          titleKey: 'phonebook_error_title',
          messageKey: 'phonebook_error_message',
        );
      }
      return null;
    }
  }

  bool granted;
  try {
    granted = await _isGranted(service);
  } on PhonebookUnavailable {
    if (context.mounted) return _showManualEntry(context);
    return null;
  } catch (error, stack) {
    // The permission could not be read, so "refused" would be a guess. The
    // cause is logged by the mapper; the rider gets the honest phonebook error
    // and the manual fields instead of a trip to Settings.
    AppException.from(error, stack: stack, operation: 'طلب إذن جهات الاتصال');
    if (context.mounted) {
      await _showMessage(
        context,
        dialogKey: 'phonebook-error-dialog',
        titleKey: 'phonebook_error_title',
        messageKey: 'phonebook_error_message',
      );
    }
    return null;
  }
  if (!context.mounted) return null;

  if (!granted) {
    // Already been through Settings this session: no second dialog, no loop.
    if (_refusedAfterSettings) return null;
    final _PermissionChoice? choice = await _askPermission(context);
    if (!context.mounted ||
        choice == null ||
        choice == _PermissionChoice.cancel) {
      return null;
    }
    granted = await _openSettingsAndWait(service);
    if (!context.mounted) return null;
    if (!granted) {
      _refusedAfterSettings = true;
      return null;
    }
  }
  _refusedAfterSettings = false;

  List<PhonebookContact> contacts = const <PhonebookContact>[];
  bool failed = false;
  try {
    contacts = await service.loadContacts();
  } catch (_) {
    failed = true;
  }
  if (!context.mounted) return null;

  if (failed) {
    await _showMessage(
      context,
      dialogKey: 'phonebook-error-dialog',
      titleKey: 'phonebook_error_title',
      messageKey: 'phonebook_error_message',
    );
    return null;
  }

  if (contacts.isEmpty) {
    await _showMessage(
      context,
      dialogKey: 'phonebook-empty-dialog',
      titleKey: 'phonebook_title',
      messageKey: 'phonebook_empty',
    );
    return null;
  }

  return showModalBottomSheet<PhonebookContact>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => _PhonebookSheet(contacts: contacts),
  );
}

/// Manual fallback used when the device or browser cannot open a phonebook:
/// the rider types a name and a phone number, which is normalised before it
/// is returned.
Future<PhonebookContact?> _showManualEntry(BuildContext context) {
  return showDialog<PhonebookContact?>(
    context: context,
    builder: (BuildContext dialogContext) => const _ManualEntryDialog(),
  );
}

/// Owns its text controllers so they stay alive until the closing animation
/// finishes; disposing them when `showDialog` resolves crashed the pop frame.
class _ManualEntryDialog extends StatefulWidget {
  const _ManualEntryDialog();

  @override
  State<_ManualEntryDialog> createState() => _ManualEntryDialogState();
}

class _ManualEntryDialogState extends State<_ManualEntryDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('phonebook-manual-dialog'),
      title: const Text('إدخال جهة اتصال يدويًا'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('phonebook-manual-name'),
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'الاسم'),
          ),
          AppSpacing.h8,
          TextField(
            key: const ValueKey<String>('phonebook-manual-phone'),
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'الرقم'),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('phonebook-manual-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey<String>('phonebook-manual-save'),
          onPressed: () {
            final String phone =
                PhonebookService.normalizeEgyptian(_phoneController.text);
            if (phone.isEmpty) return;
            final String name = _nameController.text.trim();
            Navigator.of(context).pop(
              PhonebookContact(
                name: name.isEmpty ? phone : name,
                phone: phone,
              ),
            );
          },
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}

/// One-tap explanation with a single «حسنًا» button (unavailable / empty /
/// failed phonebook). The dialog under the picker keeps the manual fields.
Future<void> _showMessage(
  BuildContext context, {
  required String dialogKey,
  required String titleKey,
  required String messageKey,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      key: ValueKey<String>(dialogKey),
      title: Text(UxStrings.of(context, titleKey)),
      content: Text(UxStrings.of(context, messageKey)),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('phonebook-message-close'),
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(UxStrings.of(context, 'phonebook_ok')),
        ),
      ],
    ),
  );
}

/// `flutter_contacts` answers a plain bool and exposes no separate status call,
/// so asking while the permission is already granted returns `true` without a
/// prompt — which makes it double as the re-check after Settings.
Future<bool> _isGranted(PhonebookService service) async {
  try {
    return await service.requestPermission();
  } on PhonebookUnavailable {
    rethrow;
  } catch (error, stack) {
    // A failed call is not a refusal. Reporting it as one sends the rider to
    // Settings for a permission she already granted.
    throw AppException.from(error, stack: stack, operation: 'طلب إذن جهات الاتصال');
  }
}

/// Opens the OS settings page and waits for the app to come back, then re-checks
/// the permission, so granting it there continues the flow automatically.
Future<bool> _openSettingsAndWait(PhonebookService service) async {
  final Completer<bool> resumed = Completer<bool>();
  final ResumeListener listener = ResumeListener(
    onResume: () {
      if (resumed.isCompleted) return;
      unawaited(_isGranted(service).then((bool now) {
        if (!resumed.isCompleted) resumed.complete(now);
      }));
    },
  ).attach();
  try {
    final bool opened = await service.openSettings();
    if (!opened && !resumed.isCompleted) {
      // No settings screen to open (or it refused): check without waiting.
      resumed.complete(await _isGranted(service));
    }
    return await resumed.future.timeout(
      const Duration(minutes: 3),
      onTimeout: () => false,
    );
  } catch (error, stack) {
    // "We could not confirm the permission after Settings" is not a refusal; it
    // only means no second dialog this session.
    AppLogger.instance.error('phonebook_settings_wait_failed', error: error, stack: stack);
    return false;
  } finally {
    listener.detach();
  }
}

Future<_PermissionChoice?> _askPermission(BuildContext context) {
  return showDialog<_PermissionChoice>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      key: const ValueKey<String>('phonebook-permission-dialog'),
      title: Text(UxStrings.of(context, 'phonebook_permission_title')),
      content: Text(UxStrings.of(context, 'phonebook_permission_message')),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('phonebook-permission-cancel'),
          onPressed: () =>
              Navigator.of(dialogContext).pop(_PermissionChoice.cancel),
          child: Text(UxStrings.of(context, 'picker_cancel')),
        ),
        FilledButton(
          key: const ValueKey<String>('phonebook-permission-settings'),
          onPressed: () =>
              Navigator.of(dialogContext).pop(_PermissionChoice.settings),
          child: Text(UxStrings.of(context, 'phonebook_open_settings')),
        ),
      ],
    ),
  );
}

class _PhonebookSheet extends StatefulWidget {
  const _PhonebookSheet({required this.contacts});

  final List<PhonebookContact> contacts;

  @override
  State<_PhonebookSheet> createState() => _PhonebookSheetState();
}

class _PhonebookSheetState extends State<_PhonebookSheet> {
  final TextEditingController _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  List<PhonebookContact> get _visible {
    final String query = _filter.text.trim().toLowerCase();
    if (query.isEmpty) return widget.contacts;
    return widget.contacts
        .where((PhonebookContact c) =>
            c.name.toLowerCase().contains(query) || c.phone.contains(query))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final List<PhonebookContact> contacts = _visible;
    return Container(
      key: const ValueKey<String>('phonebook-sheet'),
      height: MediaQuery.sizeOf(context).height * 0.8,
      // `AppColors.surface` is a themed getter, not a constant, so neither this
      // decoration nor its call can be `const`.
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(AppSpacing.s24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              AppSpacing.h12,
              Text(
                UxStrings.of(context, 'phonebook_title'),
                style: AppTextStyles.h3(AppColors.textPrimary),
              ),
              AppSpacing.h12,
              TextField(
                key: const ValueKey<String>('phonebook-search'),
                controller: _filter,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: UxStrings.of(context, 'phonebook_search'),
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: AppColors.surfaceMuted,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              AppSpacing.h8,
              Expanded(
                child: contacts.isEmpty
                    ? Center(
                        child: Text(
                          UxStrings.of(context, 'phonebook_empty'),
                          style: AppTextStyles.body13(AppColors.textSecondary),
                        ),
                      )
                    : ListView.separated(
                        itemCount: contacts.length,
                        separatorBuilder: (BuildContext context, int index) =>
                            const Divider(height: 1),
                        itemBuilder: (BuildContext context, int index) {
                          final PhonebookContact contact = contacts[index];
                          return ListTile(
                            key: ValueKey<String>('phonebook-contact-$index'),
                            dense: true,
                            leading: CircleAvatar(
                              radius: 18,
                              backgroundColor: AppColors.primarySoft,
                              child: const Icon(Icons.person_rounded, size: 18),
                            ),
                            title: Text(
                              contact.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.body13(),
                            ),
                            subtitle: Text(
                              contact.phone,
                              textDirection: TextDirection.ltr,
                              style:
                                  AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                            onTap: () => Navigator.of(context).pop(contact),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
