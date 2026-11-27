import 'dart:convert';

/// Validated, normalised Supabase project credentials.
///
/// The screen accepts what a human pastes from the dashboard; this class turns
/// that into the two values `Supabase.initialize` needs, and refuses anything
/// that is not a publishable key — pasting a **service-role** key into a mobile
/// app would hand every user full database access.
class ProjectCredentials {
  const ProjectCredentials({required this.url, required this.anonKey});

  final String url;
  final String anonKey;

  bool get isValid => validateUrl(url) == null && validateAnonKey(anonKey) == null;

  String get host => Uri.parse(url).host;

  String get projectRef {
    final String h = host;
    final int dot = h.indexOf('.');
    return dot > 0 && h.endsWith('.supabase.co') ? h.substring(0, dot) : h;
  }

  /// Trims, drops a trailing slash and a trailing `/rest/v1`.
  static String normalizeUrl(String raw) {
    String value = raw.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (value.endsWith('/rest/v1')) {
      value = value.substring(0, value.length - '/rest/v1'.length);
    }
    return value;
  }

  /// Returns an Arabic reason, or null when the value can be used.
  static String? validateUrl(String? raw) {
    final String value = normalizeUrl(raw ?? '');
    if (value.isEmpty) return 'أدخل رابط المشروع (Project URL)';
    if (value.contains(' ')) return 'الرابط لا يحتوي مسافات';
    if (value.contains('supabase.com/dashboard')) {
      return 'هذا رابط اللوحة. انسخ Project URL من Settings → API';
    }
    final Uri? uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) return 'الرابط غير صالح';
    final bool loopback = uri.host == 'localhost' || uri.host == '127.0.0.1';
    if (uri.scheme != 'https' && !(uri.scheme == 'http' && loopback)) {
      return 'يجب أن يبدأ الرابط بـ https:// (أو http://localhost للتطوير المحلي)';
    }
    if (!loopback && !uri.host.contains('.')) return 'الرابط لا يحتوي اسم مضيف صحيح';
    if (uri.path.isNotEmpty && uri.path != '/') {
      return 'أدخل أصل المشروع فقط، بدون مسار مثل /rest/v1';
    }
    return null;
  }

  /// Returns an Arabic reason, or null when the key can be used.
  static String? validateAnonKey(String? raw) {
    final String value = (raw ?? '').trim();
    if (value.isEmpty) return 'أدخل المفتاح العام (anon / publishable key)';
    if (value.contains(' ')) return 'المفتاح لا يحتوي مسافات — انسخه كاملًا';
    if (value.startsWith('sb_secret_')) {
      return 'هذا مفتاح سري (secret) — لا يُستخدم في التطبيق. استخدم anon / publishable';
    }
    if (value.length < 20) return 'المفتاح قصير جدًا — انسخه كاملًا من اللوحة';
    final Map<String, dynamic>? payload = decodeJwtPayload(value);
    if (payload != null && payload['role'] == 'service_role') {
      return 'هذا مفتاح service_role — خطر أمني. استخدم anon / publishable فقط';
    }
    return null;
  }

  /// Decodes the middle segment of a JWT, or null when the value is not a JWT.
  static Map<String, dynamic>? decodeJwtPayload(String token) {
    final List<String> parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final String normalized = base64Url.normalize(parts[1]);
      final Object? data = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }
}
