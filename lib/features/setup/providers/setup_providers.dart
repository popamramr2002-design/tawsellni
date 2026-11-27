import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/project_config_store.dart';
import '../data/backend_connector.dart';
import '../data/edge_function_probe.dart';
import '../data/project_probe.dart';

/// Storage for the device-local project credentials.
final Provider<ProjectConfigStore> projectConfigStoreProvider =
    Provider<ProjectConfigStore>((ref) => const ProjectConfigStore());

/// The read-only connection test used by `/connect`.
final Provider<ProjectProbe> projectProbeProvider =
    Provider<ProjectProbe>((ref) => ProjectProbe());

/// Raw-HTTP caller behind `/diagnostics`: it keeps the status and body of every
/// answer, including the 4xx/5xx responses the SDK turns into exceptions.
final Provider<EdgeFunctionProbe> edgeFunctionProbeProvider =
    Provider<EdgeFunctionProbe>((ref) => EdgeFunctionProbe());

/// Real implementation by default; tests override it with a fake so no widget
/// test ever initialises the Supabase SDK.
final Provider<BackendConnector> backendConnectorProvider = Provider<BackendConnector>(
  (ref) => SupabaseBackendConnector(
    store: ref.watch(projectConfigStoreProvider),
    probe: ref.watch(projectProbeProvider),
  ),
);
