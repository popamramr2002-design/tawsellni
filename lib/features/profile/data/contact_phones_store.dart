import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/environment.dart';
import '../../../core/network/supabase_providers.dart';
import '../../auth/presentation/providers/auth_controller.dart'
    show currentUserProvider;
import '../domain/entities/contact_phone.dart';
import '../../../core/l10n/app_ar_strings.dart';

/// Arabic copy for the address book, read from the generated string map so no
/// new literal enters the i18n baseline.
String _copy(String key) => kArabicStrings[key] ?? key;

/// What adding a number did.
enum PhoneBookWrite { saved, duplicate, limitReached, invalid }

/// The account's contact numbers.
///
/// The login number is not stored here at all: it is read from the account on
/// every build ([primaryNumber]) and marked [ContactPhone.isPrimary]. That is
/// deliberate — the OTP flow signs in with `users.phone`, so this screen cannot
/// rename, edit or delete it, and nothing added here can break sign-in.
class ContactPhonesController extends StateNotifier<List<ContactPhone>> {
  ContactPhonesController({
    required this.userId,
    required this.primaryNumber,
    this.client,
  }) : super(const <ContactPhone>[]) {
    unawaited(_load());
  }

  final String? userId;

  /// `users.phone` — the number the OTP flow signs in with. May be empty.
  final String primaryNumber;

  final SupabaseClient? client;

  static const String _prefix = 'contact_phones_v1';

  static String storageKeyFor(String? userId) =>
      '${_prefix}_${userId ?? 'anon'}';

  String get _key => storageKeyFor(userId);

  bool get _canSync => client != null && userId != null;

  /// The primary number first, then the saved extras.
  List<ContactPhone> get all => <ContactPhone>[
        if (primaryNumber.trim().isNotEmpty)
          ContactPhone(
            id: 'primary',
            label: _copy('phonePrimaryLabel'),
            number: primaryNumber.trim(),
            isPrimary: true,
          ),
        ...state,
      ];

  /// The number the checkout preselects: the primary, which the rider answers.
  ContactPhone? get preferred => all.isEmpty ? null : all.first;

  ContactPhone? byNumber(String number) {
    final String wanted = ContactPhone.normalise(number);
    for (final ContactPhone phone in all) {
      if (ContactPhone.normalise(phone.number) == wanted) return phone;
    }
    return null;
  }

  Future<PhoneBookWrite> add(
      {required String label, required String number}) async {
    if (!mounted) return PhoneBookWrite.invalid;
    final String normalised = ContactPhone.normalise(number);
    if (ContactPhone.validateLabel(label) != null ||
        ContactPhone.validateNumber(normalised) != null) {
      return PhoneBookWrite.invalid;
    }
    if (byNumber(normalised) != null) {
      return PhoneBookWrite.duplicate;
    }
    if (state.length >= ContactPhone.maxExtraNumbers) {
      return PhoneBookWrite.limitReached;
    }
    final ContactPhone phone = ContactPhone(
      id: const Uuid().v4(),
      label: label.trim(),
      number: normalised,
    );
    state = <ContactPhone>[...state, phone];
    await _writeLocal(state);
    await _push(phone);
    return PhoneBookWrite.saved;
  }

  Future<void> remove(String id) async {
    if (!mounted) return;
    final List<ContactPhone> next = state
        .where((ContactPhone phone) => phone.id != id)
        .toList(growable: false);
    if (next.length == state.length) return;
    state = next;
    await _writeLocal(next);
    if (!_canSync) return;
    try {
      await client!
          .from('user_contact_numbers')
          .delete()
          .eq('user_id', userId!)
          .eq('id', id);
    } catch (_) {
      // The device copy is already right; the next write retries.
    }
  }

  Future<void> _load() async {
    final List<ContactPhone> local = await _readLocal();
    if (!mounted) return;
    if (local.isNotEmpty) state = local;
    if (!_canSync) return;
    try {
      final List<dynamic> rows = await client!
          .from('user_contact_numbers')
          .select('id, label, number')
          .eq('user_id', userId!)
          .order('created_at');
      final List<ContactPhone> remote = rows
          .map((dynamic row) =>
              ContactPhone.fromMap(Map<String, dynamic>.from(row as Map)))
          .where((ContactPhone phone) => phone.id.isNotEmpty)
          .toList(growable: false);
      if (!mounted) return;
      if (remote.isEmpty && local.isNotEmpty) {
        for (final ContactPhone phone in local) {
          await _push(phone);
        }
        return;
      }
      state = remote;
      await _writeLocal(remote);
    } catch (_) {
      // Offline or the migration has not run: the device copy stands.
    }
  }

  Future<List<ContactPhone>> _readLocal() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw == null) return const <ContactPhone>[];
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const <ContactPhone>[];
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> row) =>
              ContactPhone.fromMap(Map<String, dynamic>.from(row)))
          .toList();
    } catch (_) {
      return const <ContactPhone>[];
    }
  }

  Future<void> _writeLocal(List<ContactPhone> phones) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode(phones.map((ContactPhone p) => p.toMap()).toList()),
      );
    } catch (_) {
      // Keep the in-memory list; the next write tries again.
    }
  }

  Future<void> _push(ContactPhone phone) async {
    if (!_canSync || phone.id.isEmpty) return;
    try {
      await client!.from('user_contact_numbers').upsert(<String, dynamic>{
        'id': phone.id,
        'user_id': userId,
        'label': phone.label,
        'number': phone.number,
      });
    } catch (_) {
      // Best effort.
    }
  }
}

final StateNotifierProvider<ContactPhonesController, List<ContactPhone>>
    contactPhonesProvider =
    StateNotifierProvider<ContactPhonesController, List<ContactPhone>>((ref) {
  final String? userId = ref.watch(currentUserProvider)?.id;
  final String primary = ref.watch(currentUserProvider)?.phone ?? '';
  final SupabaseClient? client =
      EnvironmentConfig.useBackend ? ref.watch(supabaseClientProvider) : null;
  return ContactPhonesController(
      userId: userId, primaryNumber: primary, client: client);
});
