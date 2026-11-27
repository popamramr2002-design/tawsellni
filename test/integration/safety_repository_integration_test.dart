@Tags(<String>['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/data/supabase_safety_repository.dart';

import 'support/live_backend.dart';

/// D5 — the owner-scoped `user_safety_settings` row: load, save the same
/// document back, load again. Written, never run here.
void main() {
  final bool live = liveEnabled;
  late SupabaseSafetyRepository repository;

  setUpAll(() async {
    if (!live) return;
    final User user = await signInTestUser(riderEmail);
    repository = SupabaseSafetyRepository(
      client: Supabase.instance.client,
      userId: user.id,
    );
  });

  tearDownAll(() async {
    if (live) await signOutTestUser();
  });

  test(
    'load → save the same document → reload keeps it',
    () async {
      final SafetySettings before = await repository.load();
      await repository.save(before);
      final SafetySettings after = await repository.load();

      // `updated_at` changes on every save, so compare the document itself.
      for (final SafetyToggle toggle in SafetyToggle.values) {
        expect(after.isOn(toggle), before.isOn(toggle), reason: toggle.dbColumn);
      }
      expect(after.contacts, before.contacts);
    },
    skip: live ? false : liveSkip,
  );

  test(
    'the watch stream emits the stored settings',
    () async {
      final SafetySettings watched = await repository.watch().first;
      final SafetySettings stored = await repository.load();
      for (final SafetyToggle toggle in SafetyToggle.values) {
        expect(watched.isOn(toggle), stored.isOn(toggle), reason: toggle.dbColumn);
      }
    },
    skip: live ? false : liveSkip,
  );
}
