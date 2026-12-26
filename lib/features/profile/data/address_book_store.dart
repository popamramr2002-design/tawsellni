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
import '../domain/entities/delivery_address.dart';

/// What a write to the address book did.
enum AddressBookWrite {
  /// Stored.
  saved,

  /// Refused: the account already holds [DeliveryAddress.maxAddresses].
  limitReached,

  /// Refused: no such id (deleted from another device in the meantime).
  notFound,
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

  /// Re-reads the book: the device copy first, then the account's rows.
  ///
  /// A screen that opens before the first load has finished (or after one that
  /// failed offline) used to read an empty list and report that the rider had no
  /// saved addresses. Asking once more before deciding is the difference between
  /// an empty book and a book that has not arrived yet. Safe to call twice: it is
  /// the same read the constructor starts, and it ends in the same place.
  Future<void> reload() => _load();

  Future<void> _load() async {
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
          await _push(address);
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
    final DeliveryAddress toStore =
        address.id.isEmpty ? address.copyWith(id: const Uuid().v4()) : address;
    final List<DeliveryAddress> next = AddressBookRules.upsert(state, toStore);
    if (identical(next, state)) return AddressBookWrite.limitReached;
    state = next;
    await _writeLocal(next);
    await _push(state.firstWhere((DeliveryAddress a) => a.id == toStore.id));
    return AddressBookWrite.saved;
  }

  Future<void> remove(String id) async {
    if (!mounted) return;
    final List<DeliveryAddress> next = AddressBookRules.remove(state, id);
    if (identical(next, state)) return;
    state = next;
    await _writeLocal(next);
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
        await _push(address);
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
      await _push(address);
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

  Future<void> _push(DeliveryAddress address) async {
    if (!_canSync || address.id.isEmpty) return;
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
    } catch (_) {
      // Offline or the migration has not run: the device copy stands.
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
