import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/safety/data/safety_exception.dart';
import 'package:tawsellni/features/safety/data/safety_repository.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/providers/safety_providers.dart';

/// In-memory [SafetyRepository] with a switchable failure mode.
class FakeSafetyRepository implements SafetyRepository {
  FakeSafetyRepository({SafetySettings? initial, this.failLoad = false, this.failSave = false})
      : current = initial ?? SafetySettings.defaults();

  SafetySettings current;
  bool failLoad;
  bool failSave;

  int loadCount = 0;
  final List<SafetySettings> saved = <SafetySettings>[];
  final StreamController<SafetySettings> _stream = StreamController<SafetySettings>.broadcast();

  @override
  Future<SafetySettings> load() async {
    loadCount++;
    if (failLoad) throw SafetyException.load('fake');
    return current;
  }

  @override
  Future<void> save(SafetySettings settings) async {
    if (failSave) throw SafetyException.save('fake');
    current = settings;
    saved.add(settings);
    _stream.add(settings);
  }

  /// The booking banner's count. Defaults to one eligible captain so the
  /// happy-path banner renders; tests that need the empty state set [captains]
  /// to 0 (or override the provider with an error for the silent path).
  int captains = 1;
  bool failCount = false;

  @override
  Future<int?> countEligibleCaptains({
    required double lat,
    required double lng,
    required bool femaleOnly,
  }) async {
    if (failCount) return null;
    return captains;
  }

  @override
  Stream<SafetySettings> watch() async* {
    yield await load();
    yield* _stream.stream;
  }

  Future<void> close() => _stream.close();
}

/// Three trusted contacts, exactly like the demo seed.
SafetySettings settingsWithContacts() => SafetySettings.defaults().copyWith(
      contacts: const <EmergencyContact>[
        EmergencyContact(name: 'منى أحمد', phone: '01012345678', relation: 'الزوجة'),
        EmergencyContact(name: 'خالد محمود', phone: '01198765432', relation: 'الأخ'),
        EmergencyContact(name: 'سارة محمد', phone: '01234567890', relation: 'الصديقة'),
      ],
    );

/// A 1200×2600 surface so a lazily built list lays out every row at once.
/// The default 800×600 viewport builds only the first screenful, which makes
/// "ten switches" assertions meaningless.
void useTallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Wraps [child] with the repository override and the app theme.
Widget safetyApp(FakeSafetyRepository repository, {Widget? child}) => ProviderScope(
      overrides: <Override>[safetyRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: child ?? const SizedBox.shrink(),
      ),
    );
