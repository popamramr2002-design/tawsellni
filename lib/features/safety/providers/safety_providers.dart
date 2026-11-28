import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/config/environment.dart';
import '../../../core/demo/demo_store.dart';
import '../../../core/network/supabase_providers.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../data/demo_safety_repository.dart';
import '../data/safety_exception.dart';
import '../data/safety_repository.dart';
import '../data/safety_settings.dart';
import '../data/supabase_safety_repository.dart';

/// Demo mode (or a signed-out session) reads the device-local repository;
/// with credentials the owner-scoped Supabase row is the only source.
final Provider<SafetyRepository> safetyRepositoryProvider = Provider<SafetyRepository>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String? userId = ref.watch(currentUserProvider)?.id;
  if (!EnvironmentConfig.useBackend ||
      AppConfig.demoMode ||
      client == null ||
      userId == null) {
    return DemoSafetyRepository(userId: userId ?? DemoStore.riderId);
  }
  return SupabaseSafetyRepository(client: client, userId: userId);
});

/// Live preferences. The screen uses this for its loading/error state; the
/// editable copy lives in [safetyControllerProvider].
final StreamProvider<SafetySettings> safetySettingsProvider = StreamProvider<SafetySettings>((ref) {
  return ref.watch(safetyRepositoryProvider).watch();
});

/// How many captains can take a ride from these coordinates right now.
///
/// Keyed by point *and* preference because the two change independently: a new
/// pickup point must be re-counted, and turning «سائقات فقط» off must show the
/// wider fleet. `null` means the count failed — the banner then stays quiet
/// instead of inventing a wait (see [SafetyRepository.countEligibleCaptains]).
final AutoDisposeFutureProviderFamily<int?, ({double lat, double lng, bool femaleOnly})>
    captainAvailabilityProvider =
    FutureProvider.autoDispose.family<int?, ({double lat, double lng, bool femaleOnly})>(
  (Ref ref, ({double lat, double lng, bool femaleOnly}) query) {
    return ref.watch(safetyRepositoryProvider).countEligibleCaptains(
          lat: query.lat,
          lng: query.lng,
          femaleOnly: query.femaleOnly,
        );
  },
);

/// Last save failure, consumed once by the screen (a snackbar). `null` = no error.
final StateProvider<String?> safetySaveErrorProvider = StateProvider<String?>((ref) => null);

/// True while a save (debounced or explicit) is in flight.
final StateProvider<bool> safetySavingProvider = StateProvider<bool>((ref) => false);

/// Holds the editable preferences and persists every change.
///
/// Toggles are optimistic: `state` changes immediately, the write is debounced
/// by [debounce], and a failure restores the value from before the first
/// pending change while [safetySaveErrorProvider] carries the message.
class SafetyController extends Notifier<SafetySettings> {
  /// Debounce window for toggle/contact edits.
  static const Duration debounce = Duration(milliseconds: 500);

  SafetyRepository? _repository;
  Timer? _timer;
  SafetySettings? _rollbackPoint;
  int _generation = 0;
  bool _disposed = false;

  @override
  SafetySettings build() {
    _repository = ref.watch(safetyRepositoryProvider);
    ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
    });
    // Mirrors the stream into the editable copy. Listening (not watching) keeps
    // this notifier alive while a save is debounced; an optimistic edit wins
    // until it is persisted, so a late emission cannot clobber it.
    ref.listen<AsyncValue<SafetySettings>>(safetySettingsProvider, (_, AsyncValue<SafetySettings> next) {
      final SafetySettings? value = next.valueOrNull;
      if (_disposed || value == null || _rollbackPoint != null) return;
      state = value;
    });
    // Seed from whatever the stream already holds (a read creates no dependency,
    // so a later emission cannot rebuild this notifier mid-save).
    return ref.read(safetySettingsProvider).valueOrNull ?? SafetySettings.defaults();
  }

  bool get isSaving => ref.read(safetySavingProvider);

  void toggle(SafetyToggle toggle) {
    final SafetySettings before = state;
    _rollbackPoint ??= before;
    state = before.withToggle(toggle, !before.isOn(toggle));
    _scheduleSave();
  }

  /// Adds a contact. Returns `false` (and sets the error message) when the list
  /// is full or the number is not a valid Egyptian mobile.
  bool addContact(EmergencyContact contact) {
    final String? problem = _contactProblem(contact);
    if (problem != null) {
      _report(problem);
      return false;
    }
    if (state.contacts.length >= SafetySettings.maxContacts) {
      _report(SafetyException.contactsFull().message);
      return false;
    }
    _rollbackPoint ??= state;
    state = state.copyWith(
      contacts: List<EmergencyContact>.unmodifiable(<EmergencyContact>[...state.contacts, contact]),
    );
    _scheduleSave();
    return true;
  }

  bool updateContact(int index, EmergencyContact contact) {
    if (index < 0 || index >= state.contacts.length) return false;
    final String? problem = _contactProblem(contact);
    if (problem != null) {
      _report(problem);
      return false;
    }
    final List<EmergencyContact> next = <EmergencyContact>[...state.contacts]..[index] = contact;
    _rollbackPoint ??= state;
    state = state.copyWith(contacts: List<EmergencyContact>.unmodifiable(next));
    _scheduleSave();
    return true;
  }

  bool removeContact(int index) {
    if (index < 0 || index >= state.contacts.length) return false;
    final List<EmergencyContact> next = <EmergencyContact>[...state.contacts]..removeAt(index);
    _rollbackPoint ??= state;
    state = state.copyWith(contacts: List<EmergencyContact>.unmodifiable(next));
    _scheduleSave();
    return true;
  }

  /// Restores every default (all eleven switches + empty contacts) and saves now.
  Future<void> reset() async {
    _timer?.cancel();
    _rollbackPoint = state;
    state = SafetySettings.defaults();
    await _persist();
  }

  /// Flushes the debounce (the sticky "حفظ الإعدادات" button).
  Future<void> saveNow() async {
    _timer?.cancel();
    _timer = null;
    await _persist();
  }

  void _scheduleSave() {
    _timer?.cancel();
    _timer = Timer(debounce, _persist);
  }

  Future<void> _persist() async {
    _timer?.cancel();
    _timer = null;

    final SafetyRepository? repository = _repository;
    if (repository == null) return;

    final int generation = ++_generation;
    final SafetySettings payload = state;
    final SafetySettings? rollback = _rollbackPoint;
    ref.read(safetySavingProvider.notifier).state = true;

    try {
      await repository.save(payload);
      if (_disposed || generation != _generation) return;
      _rollbackPoint = null;
      ref.read(safetySavingProvider.notifier).state = false;
      ref.read(safetySaveErrorProvider.notifier).state = null;
    } catch (error) {
      if (_disposed || generation != _generation) return;
      if (rollback != null) state = rollback;
      _rollbackPoint = null;
      ref.read(safetySavingProvider.notifier).state = false;
      _report(error is SafetyException ? error.message : SafetyException.save(error).message);
    }
  }

  String? _contactProblem(EmergencyContact contact) {
    if (contact.name.trim().isEmpty) return 'أدخل اسم جهة الاتصال';
    return egyptianPhoneError(contact.phone);
  }

  void _report(String message) =>
      ref.read(safetySaveErrorProvider.notifier).state = message;
}

final NotifierProvider<SafetyController, SafetySettings> safetyControllerProvider =
    NotifierProvider<SafetyController, SafetySettings>(SafetyController.new);
