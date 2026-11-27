import 'package:shared_preferences/shared_preferences.dart';

/// The project credentials the app is currently pointed at.
///
/// Both fields are public values (URL + publishable/anon key). Nothing here is a
/// server secret and nothing is ever sent anywhere except the chosen project.
class ProjectConfig {
  const ProjectConfig({required this.url, required this.anonKey});

  final String url;
  final String anonKey;

  bool get isEmpty => url.isEmpty || anonKey.isEmpty;

  /// `abcdefghij.supabase.co` for display, or the whole host for custom domains.
  String get host {
    final Uri? parsed = Uri.tryParse(url);
    return parsed?.host.isNotEmpty == true ? parsed!.host : url;
  }

  /// The project ref when the host is the standard `*.supabase.co`.
  String get projectRef {
    final String h = host;
    final int dot = h.indexOf('.');
    return dot > 0 && h.endsWith('.supabase.co') ? h.substring(0, dot) : h;
  }
}

/// Persists [ProjectConfig] locally so a device keeps its project across restarts.
///
/// `SharedPreferences` is deliberate: the values are public, small and needed
/// synchronously before `runApp` finishes booting. Secrets belong in Edge
/// Function secrets, never here.
class ProjectConfigStore {
  const ProjectConfigStore();

  static const String urlKey = 'setup.supabase.url';
  static const String anonKeyKey = 'setup.supabase.anon_key';

  Future<ProjectConfig?> read() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String url = prefs.getString(urlKey)?.trim() ?? '';
    final String key = prefs.getString(anonKeyKey)?.trim() ?? '';
    if (url.isEmpty || key.isEmpty) return null;
    return ProjectConfig(url: url, anonKey: key);
  }

  Future<void> save(ProjectConfig config) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(urlKey, config.url.trim());
    await prefs.setString(anonKeyKey, config.anonKey.trim());
  }

  Future<void> clear() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(urlKey);
    await prefs.remove(anonKeyKey);
  }
}
