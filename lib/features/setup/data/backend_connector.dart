import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/observability/app_logger.dart';
import '../../../core/config/project_config_store.dart';
import '../domain/project_credentials.dart';
import 'project_probe.dart';

/// Thrown when the project answers but the SDK cannot start against it.
class BackendConnectException implements Exception {
  const BackendConnectException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ConnectOutcome {
  const ConnectOutcome({required this.probe, required this.connected});

  final ProbeResult probe;
  final bool connected;
}

/// Links the app to a Supabase project at runtime.
///
/// The interface exists so widget tests can swap the real SDK for a fake: no
/// test should ever start a network client.
abstract interface class BackendConnector {
  /// The project the app is pointed at right now, or null in demo mode.
  ProjectConfig? current();

  /// Tests, persists and activates [credentials]. Nothing is saved when the
  /// probe says the key or URL is unusable.
  Future<ConnectOutcome> connect(ProjectCredentials credentials);

  /// Forgets the stored project and returns to demo mode.
  Future<void> disconnect();
}

class SupabaseBackendConnector implements BackendConnector {
  SupabaseBackendConnector({ProjectConfigStore? store, ProjectProbe? probe})
      : _store = store ?? const ProjectConfigStore(),
        _probe = probe ?? ProjectProbe();

  final ProjectConfigStore _store;
  final ProjectProbe _probe;

  @override
  ProjectConfig? current() {
    if (!AppConfig.hasSupabase) return null;
    return ProjectConfig(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabaseAnonKey);
  }

  @override
  Future<ConnectOutcome> connect(ProjectCredentials credentials) async {
    final ProbeResult probe = await _probe.check(credentials);
    if (!probe.reachable) {
      return ConnectOutcome(probe: probe, connected: false);
    }

    final ProjectConfig config =
        ProjectConfig(url: credentials.url, anonKey: credentials.anonKey);
    await _store.save(config);
    AppConfig.applyRuntime(url: config.url, anonKey: config.anonKey);

    try {
      await _restartClient(config);
    } catch (error) {
      // Do not leave the device pointing at a project the SDK rejected.
      await _store.clear();
      AppConfig.clearRuntime();
      throw BackendConnectException('تعذّر تشغيل الاتصال: $error');
    }

    return ConnectOutcome(probe: probe, connected: true);
  }

  @override
  Future<void> disconnect() async {
    await _store.clear();
    AppConfig.clearRuntime();
    await _disposeClient();
  }

  Future<void> _restartClient(ProjectConfig config) async {
    await _disposeClient();
    await Supabase.initialize(url: config.url, publishableKey: config.anonKey);
  }

  Future<void> _disposeClient() async {
    if (!_isInitialized) return;
    try {
      await Supabase.instance.dispose();
    } catch (error) {
      // A client that is already torn down must not block the re-link below.
      AppLogger.instance.warning('Supabase dispose failed', error: error);
    }
  }

  /// Whether the SDK has a live client.
  ///
  /// `Supabase.instance` only guards itself with an `assert`, and asserts are
  /// stripped from release builds — reading it therefore looked "initialized"
  /// on an SDK that was never started, and the following `dispose()` threw.
  /// The `late client` field throws in every build mode, so it is the only
  /// reliable probe.
  bool get _isInitialized {
    try {
      Supabase.instance.client;
      return true;
    } catch (_) {
      return false;
    }
  }
}
