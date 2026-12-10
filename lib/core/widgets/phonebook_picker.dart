import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:material_ui/material_ui.dart';

import '../services/phonebook_service.dart';

/// Opens the phonebook picker and returns the selected phone number, or `null`.
Future<String?> showPhonebookPicker(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => const _PhonebookSheet(),
  );
}

class _PhonebookSheet extends StatefulWidget {
  const _PhonebookSheet();

  @override
  State<_PhonebookSheet> createState() => _PhonebookSheetState();
}

class _PhonebookSheetState extends State<_PhonebookSheet> {
  final PhonebookService _service = const PhonebookService();
  final TextEditingController _search = TextEditingController();

  bool _loading = true;
  String? _error;
  PermissionStatus _permission = PermissionStatus.notDetermined;
  List<PhonebookContact> _contacts = <PhonebookContact>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      PermissionStatus status = await _service.checkPermission();
      if (status == PermissionStatus.notDetermined ||
          status == PermissionStatus.denied) {
        status = await _service.requestPermission();
      }
      _permission = status;
      if (status == PermissionStatus.granted ||
          status == PermissionStatus.limited) {
        final List<PhonebookContact> loaded = await _service.loadContacts();
        if (!mounted) return;
        setState(() {
          _contacts = loaded;
          _loading = false;
        });
      } else {
        if (!mounted) return;
        setState(() => _loading = false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذّر تحميل جهات الاتصال. حاول مرة أخرى.';
        _loading = false;
      });
    }
  }

  Future<void> _openSettings() async {
    await _service.openSettings();
    // Re-check after returning from settings; do not permanently block.
    await _load();
  }

  List<PhonebookContact> get _filtered {
    final String q = _search.text.trim();
    if (q.isEmpty) return _contacts;
    return _contacts
        .where((PhonebookContact c) =>
            c.name.contains(q) || c.phone.contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 12,
            bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade400,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'اختيار من جهات الاتصال',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                )
              else if (_error != null)
                _ErrorView(message: _error!, onRetry: _load)
              else if (_permission != PermissionStatus.granted &&
                  _permission != PermissionStatus.limited)
                _PermissionView(
                  permanent: _permission == PermissionStatus.permanentlyDenied ||
                      _permission == PermissionStatus.restricted,
                  onGrant: _load,
                  onOpenSettings: _openSettings,
                )
              else if (_contacts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('لا توجد جهات اتصال'),
                )
              else ...<Widget>[
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'بحث…',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _filtered.length,
                    itemBuilder: (BuildContext context, int index) {
                      final PhonebookContact c = _filtered[index];
                      return ListTile(
                        key: ValueKey<String>('phonebook-contact-$index'),
                        leading: const Icon(Icons.person_rounded),
                        title: Text(c.name),
                        subtitle: Text(
                          c.phone,
                          textDirection: TextDirection.ltr,
                        ),
                        onTap: () => Navigator.of(context).pop(c.phone),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
        ],
      ),
    );
  }
}

class _PermissionView extends StatelessWidget {
  const _PermissionView({
    required this.permanent,
    required this.onGrant,
    required this.onOpenSettings,
  });

  final bool permanent;
  final VoidCallback onGrant;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.contacts_rounded, size: 40),
          const SizedBox(height: 12),
          Text(
            permanent
                ? 'تم رفض صلاحية جهات الاتصال. افتح الإعدادات لمنحها.'
                : 'نحتاج صلاحية جهات الاتصال لاختيار رقم بسرعة.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          if (permanent)
            FilledButton(
              onPressed: onOpenSettings,
              child: const Text('فتح الإعدادات'),
            )
          else
            FilledButton(
              onPressed: onGrant,
              child: const Text('منح الصلاحية'),
            ),
        ],
      ),
    );
  }
}
