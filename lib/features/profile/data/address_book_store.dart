import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/environment.dart';
import '../../../core/network/supabase_providers.dart';
import '../../auth/presentation/providers/auth_controller.dart'
    show currentUserProvider;
import '../domain/entities/delivery_address.dart';

/// What a write to the address book did.
enum AddressBookWrite {
  /// Stored.
  saved,

  /// Refused: the account already holds [DeliveryAddress.maxAddresses].
  limitReached,

  /// Refused: no such id (deleted from another device in the meantime).
  notFound,

  /// Refused: another address already carries this label. The table enforces
  /// this (`user_addresses_label_unique` on `(user_id, lower(btrim(label)))`),
  /// and a save that collided there used to be swallowed on upload.
  duplicateLabel,
}

/// The rules of the address book, as pure functions over a list.
///
/// Kept apart from storage so the three rules that matter — three addresses at
/// most, exactly one default, and a default that survives a delete — are tested
/// without a preferences store, a network or a widget.
class AddressBookRules {
  const AddressBookRules._();

  /// Inserts or replaces [address]. A new row is refused past the limit; an
  /// existing row is always allowed to be edited (an edit is not a new row).
  static List<DeliveryAddress> upsert(
      List<DeliveryAddress> current, DeliveryAddress address) {
    final int index =
        current.indexWhere((DeliveryAddress a) => a.id == address.id);
    if (index < 0 && current.length >= DeliveryAddress.maxAddresses) {
      return current;
    }
    final List<DeliveryAddress> next = List<DeliveryAddress>.of(current);
    // The first address saved is the default; a row explicitly saved as the
    // default takes the badge from whoever held it.
    final bool becomesDefault = current.isEmpty || address.isDefault;
    final DeliveryAddress stored = address.copyWith(isDefault: becomesDefault);
    if (index < 0) {
      next.add(stored);
    } else {
      next[index] = stored;
    }
    return withSingleDefault(next,
        preferredId: becomesDefault ? stored.id : null);
  }

  /// Whether [label] already belongs to another row.
  ///
  /// The table refuses a duplicate label per rider
  /// (`user_addresses_label_unique` on `(user_id, lower(btrim(label)))`). The app
  /// has to refuse it first, or the save succeeds on the device, fails on the
  /// account, and the rider ends up with two «البيت» rows that only one of their
  /// phones knows about.
  static bool labelTaken(
    List<DeliveryAddress> current,
    String label, {
    String? exceptId,
  }) {
    final String key = label.trim().toLowerCase();
    if (key.isEmpty) return false;
    return current.any((DeliveryAddress a) =>
        a.id != exceptId && a.label.trim().toLowerCase() == key);
  }

  /// Removes one row. Deleting the default hands the badge to the first
  /// remaining address, so a checkout never opens on a book with no default —
  /// and deleting the last one is allowed: the book is empty and the checkout
  /// asks for an address instead of offering a button that cannot work.
  static List<DeliveryAddress> remove(
      List<DeliveryAddress> current, String id) {
    final List<DeliveryAddress> next = current
        .where((DeliveryAddress a) => a.id != id)
        .toList(growable: false);
    if (next.length == current.length) return current;
    return withSingleDefault(next);
  }

  /// Makes [id] the one default. An unknown id leaves the list as it was.
  static List<DeliveryAddress> makeDefault(
      List<DeliveryAddress> current, String id) {
    if (!current.any((DeliveryAddress a) => a.id == id)) return current;
    return withSingleDefault(current, preferredId: id);
  }

  /// Exactly one default: [preferredId] when it exists, otherwise the row that
  /// already carries the badge, otherwise the first.
  static List<DeliveryAddress> withSingleDefault(
    List<DeliveryAddress> current, {
    String? preferredId,
  }) {
    if (current.isEmpty) return current;
    String? chosen;
    if (preferredId != null &&
        current.any((DeliveryAddress a) => a.id == preferredId)) {
      chosen = preferredId;
    } else {
      for (final DeliveryAddress address in current) {
        if (address.isDefault) {
          chosen = address.id;
          break;
        }
      }
    }
    chosen ??= current.first.id;
    return <DeliveryAddress>[
      for (final DeliveryAddress address in current)
        address.copyWith(isDefault: address.id == chosen),
    ];
  }

  /// The address the checkout preselects.
  static DeliveryAddress? defaultOf(List<DeliveryAddress> current) =>
      current.isEmpty
          ? null
          : current.firstWhere((DeliveryAddress a) => a.isDefault,
              orElse: () => current.first);
}

/// One account's address book.
///
/// Local first, like `SavedPlacesService`: the device copy is written on every
/// change and served when there is no session, no network or no table; a
/// signed-in rider also gets a best-effort sync to `public.user_addresses`
/// (migration 20270160), so the book follows the account across devices.
class AddressBookController extends StateNotifier<List<DeliveryAddress>> {
  AddressBookController({required this.userId, this.client})
      : super(const <DeliveryAddress>[]) {
    unawaited(_load());
  }

  /// The signed-in user this book belongs to; `null` for guests.
  final String? userId;

  /// Supabase client, or `null` in demo mode / signed-out sessions.
  final SupabaseClient? client;

  static const String _prefix = 'address_book_v2';

  static String storageKeyFor(String? userId) =>
      '${_prefix}_${userId ?? 'anon'}';

  String get _key => storageKeyFor(userId);

  bool get _canSync => client != null && userId != null;

  /// True while an address is on this device but not on the account.
  ///
  /// The sync used to fail inside a bare `catch (_)`, so an address that never
  /// reached `user_addresses` looked exactly like one that did: it survived until
  /// the app was reinstalled and then it was gone. This is the flag a screen can
  /// show, and [lastSyncError] is why.
  final ValueNotifier<bool> syncProblem = ValueNotifier<bool>(false);

  /// The reason the last upload failed, in the server's own words when it gave
  /// any. Empty while [syncProblem] is false.
  String lastSyncError = '';

  static const String _unsyncedPrefix = 'address_book_unsynced';

  String get _unsyncedKey => '${_unsyncedPrefix}_${userId ?? 'anon'}';

  /// Re-reads the book: the device copy first, then the account's rows.
  ///
  /// A screen that opens before the first load has finished (or after one that
  /// failed offline) used to read an empty list and report that the rider had no
  /// saved addresses. Asking once more before deciding is the difference between
  /// an empty book and a book that has not arrived yet. Safe to call twice: it is
  /// the same read the constructor starts, and it ends in the same place.
  Future<void> reload() => _load();

  Future<void> _load() async {
    await _loadOnce();
    // Anything that did not reach the account last time gets another try before
    // the book is declared up to date.
    await _retryUnsynced();
  }

  Future<void> _loadOnce() async {
    final List<DeliveryAddress> local = await _readLocal();
    if (!mounted) return;
    if (local.isNotEmpty) state = AddressBookRules.withSingleDefault(local);
    if (!_canSync) {
      if (mounted && state.isEmpty) state = const <DeliveryAddress>[];
      return;
    }
    try {
      final List<dynamic> rows = await client!
          .from('user_addresses')
          .select(
            'id, label, area, street, building, floor, apartment, landmark, lat, lng, formatted_address, phone, is_default',
          )
          .eq('user_id', userId!)
          .order('created_at');
      final List<DeliveryAddress> remote = rows
          .map((dynamic row) =>
              DeliveryAddress.fromMap(Map<String, dynamic>.from(row as Map)))
          .where((DeliveryAddress a) => a.id.isNotEmpty)
          .toList(growable: false);
      if (!mounted) return;
      if (remote.isEmpty && local.isNotEmpty) {
        // First run against the table: keep what the device already had.
        for (final DeliveryAddress address in local) {
          await _syncNow(address);
        }
        return;
      }
      state = AddressBookRules.withSingleDefault(remote);
      await _writeLocal(state);
    } catch (_) {
      // Offline, RLS refusal, or the migration has not run yet: the device copy
      // is the answer.
    }
  }

  /// Saves a new address or an edit of an existing one.
  Future<AddressBookWrite> save(DeliveryAddress address) async {
    if (!mounted) return AddressBookWrite.notFound;
    final bool isNew = !state.any((DeliveryAddress a) => a.id == address.id);
    if (isNew && state.length >= DeliveryAddress.maxAddresses) {
      return AddressBookWrite.limitReached;
    }
    if (AddressBookRules.labelTaken(state, address.label, exceptId: address.id)) {
      return AddressBookWrite.duplicateLabel;
    }
    final DeliveryAddress toStore =
        address.id.isEmpty ? address.copyWith(id: const Uuid().v4()) : address;
    final List<DeliveryAddress> next = AddressBookRules.upsert(state, toStore);
    if (identical(next, state)) return AddressBookWrite.limitReached;
    state = next;
    await _writeLocal(next);
    // The device save stands whatever the account says: a failed upload must not
    // cost the rider the address they just typed. It is queued instead, and the
    // screen says so.
    await _syncNow(state.firstWhere((DeliveryAddress a) => a.id == toStore.id));
    return AddressBookWrite.saved;
  }

  Future<void> remove(String id) async {
    if (!mounted) return;
    final List<DeliveryAddress> next = AddressBookRules.remove(state, id);
    if (identical(next, state)) return;
    state = next;
    await _writeLocal(next);
    await _clearUnsynced(id);
    if (!_canSync) return;
    try {
      await client!
          .from('user_addresses')
          .delete()
          .eq('user_id', userId!)
          .eq('id', id);
      // The promoted default must reach the table too.
      for (final DeliveryAddress address
          in next.where((DeliveryAddress a) => a.isDefault)) {
        await _syncNow(address);
      }
    } catch (_) {
      // The device copy is already correct; the next save retries the sync.
    }
  }

  Future<void> makeDefault(String id) async {
    if (!mounted) return;
    final List<DeliveryAddress> next = AddressBookRules.makeDefault(state, id);
    if (identical(next, state)) return;
    state = next;
    await _writeLocal(next);
    for (final DeliveryAddress address
        in next.where((DeliveryAddress a) => a.isDefault)) {
      await _syncNow(address);
    }
  }

  Future<List<DeliveryAddress>> _readLocal() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw == null) return const <DeliveryAddress>[];
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const <DeliveryAddress>[];
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> row) =>
              DeliveryAddress.fromMap(Map<String, dynamic>.from(row)))
          .toList();
    } catch (_) {
      return const <DeliveryAddress>[];
    }
  }

  Future<void> _writeLocal(List<DeliveryAddress> addresses) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode(addresses.map((DeliveryAddress a) => a.toMap()).toList()),
      );
    } catch (_) {
      // The screen keeps the new state; the next write tries again.
    }
  }

  /// Pushes one row and records what happened, so a badge or a save that did not
  /// reach the account is visible the same way a failed save is.
  Future<void> _syncNow(DeliveryAddress address) async {
    final String? failure = await _push(address);
    if (failure != null) {
      await _markUnsynced(address.id, failure);
    } else {
      await _clearUnsynced(address.id);
    }
  }

  /// Uploads one address. Returns null when the account has it, or the reason
  /// it does not.
  ///
  /// This used to be `void` with a bare `catch (_)`: every failure — a check
  /// constraint on an Arabic-digit floor, a duplicate label, an expired session —
  /// disappeared, and the address stayed on the device looking saved. The reason
  /// is now carried out of here so the queue and the screen can show it.
  Future<String?> _push(DeliveryAddress address) async {
    if (!_canSync || address.id.isEmpty) return null;
    try {
      if (address.isDefault) {
        // The table holds one default per rider; clear the old badge first so
        // the unique index is never asked to hold two.
        await client!
            .from('user_addresses')
            .update(<String, dynamic>{'is_default': false})
            .eq('user_id', userId!)
            .neq('id', address.id);
      }
      await client!.from('user_addresses').upsert(<String, dynamic>{
        'id': address.id,
        'user_id': userId,
        ...address.toMap(),
      });
      return null;
    } catch (error) {
      return _reasonFor(error);
    }
  }

  /// What the server said, as a code the app can log and a screen can translate.
  ///
  /// No Arabic here on purpose: this is the data layer, and the sentence the
  /// rider reads comes from the string map (`addressSyncPending`). The codes are
  /// the ones the table's own rules raise.
  String _reasonFor(Object error) {
    if (error is PostgrestException) {
      switch (error.code) {
        case '23505':
          return 'duplicate_label';
        case '23514':
          return 'check_violation';
        case '42501':
          return 'not_authorised';
        case '401':
          return 'session_expired';
      }
      final String? code = error.code;
      return (code == null || code.isEmpty) ? error.message : code;
    }
    return 'offline';
  }

  /// Remembers an address the account does not have yet, so the next load tries
  /// again instead of forgetting it.
  Future<void> _markUnsynced(String id, String reason) async {
    lastSyncError = reason;
    syncProblem.value = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String> pending = prefs.getStringList(_unsyncedKey) ?? <String>[];
      if (!pending.contains(id)) pending.add(id);
      await prefs.setStringList(_unsyncedKey, pending);
    } catch (_) {
      // The flag is already up; the queue is an optimisation, not the truth.
    }
  }

  Future<void> _clearUnsynced(String id) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String> pending = prefs.getStringList(_unsyncedKey) ?? <String>[];
      if (!pending.contains(id)) return;
      pending.remove(id);
      await prefs.setStringList(_unsyncedKey, pending);
      if (pending.isEmpty) {
        lastSyncError = '';
        syncProblem.value = false;
      }
    } catch (_) {
      // Same as above: nothing to recover here.
    }
  }

  /// Retries every address the account does not have yet.
  ///
  /// Runs after each load, so a device that was offline when the address was
  /// saved catches up on the next open instead of waiting for the rider to edit
  /// it again.
  Future<void> _retryUnsynced() async {
    if (!_canSync) return;
    List<String> pending;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      pending = prefs.getStringList(_unsyncedKey) ?? <String>[];
    } catch (_) {
      return;
    }
    if (pending.isEmpty) {
      syncProblem.value = false;
      return;
    }
    for (final String id in List<String>.of(pending)) {
      final int index = state.indexWhere((DeliveryAddress a) => a.id == id);
      if (index < 0) {
        // Deleted on this device while it was pending: nothing left to send.
        await _clearUnsynced(id);
        continue;
      }
      final String? failure = await _push(state[index]);
      if (failure == null) {
        await _clearUnsynced(id);
      } else {
        lastSyncError = failure;
        syncProblem.value = true;
      }
    }
  }
}

/// The signed-in rider's book. A guest gets an empty book: an address saved
/// before signing in would belong to nobody, and the checkout says so.
final StateNotifierProvider<AddressBookController, List<DeliveryAddress>>
    addressBookProvider =
    StateNotifierProvider<AddressBookController, List<DeliveryAddress>>((ref) {
  final String? userId = ref.watch(currentUserProvider)?.id;
  final SupabaseClient? client =
      EnvironmentConfig.useBackend ? ref.watch(supabaseClientProvider) : null;
  return AddressBookController(userId: userId, client: client);
});

/// The address the checkout preselects: the default, or the first.
final Provider<DeliveryAddress?> defaultAddressProvider =
    Provider<DeliveryAddress?>((ref) {
  final List<DeliveryAddress> addresses = ref.watch(addressBookProvider);
  return AddressBookRules.defaultOf(addresses);
});
