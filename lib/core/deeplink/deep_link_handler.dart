import 'package:app_links/app_links.dart';

/// Deep links (F11.1): `tawsila://ride/<id>` and `tawsila://order/<id>`.
///
/// The parser is pure Dart on purpose: a link is untrusted input, and the rules
/// that decide which id may reach the router belong in a unit test, not behind a
/// platform channel. The Android manifest and the iOS URL scheme declaration
/// register the app for both; [targets] turns the platform stream into parsed
/// targets.
class DeepLinkKind {
  static const String ride = 'ride';
  static const String order = 'order';

  static const List<String> all = <String>[ride, order];
}

class DeepLinkTarget {
  const DeepLinkTarget({required this.kind, required this.id});

  final String kind;
  final String id;

  /// In-app location. Kept in sync with `AppRoutes` by the router test.
  ///
  /// Part I: `tawsila://ride/intra` and `tawsila://ride/inter` open the two
  /// ride products; every other ride id is still a tracking link.
  String get route {
    if (kind == DeepLinkKind.ride && (id == 'intra' || id == 'inter')) {
      return '/ride/$id';
    }
    return kind == DeepLinkKind.ride ? '/ride/tracking/$id' : '/orders/$id';
  }

  @override
  String toString() => 'tawsila://$kind/$id';
}

class DeepLinkHandler {
  DeepLinkHandler._();

  static const String scheme = 'tawsila';

  // UUIDs, numeric ids and slugs; nothing that could smuggle a path or a query.
  static final RegExp _id = RegExp(r'^[A-Za-z0-9_-]{4,64}$');

  /// Null for a foreign scheme, an unknown host or a malformed id. Never
  /// throws, whatever arrives from the OS.
  static DeepLinkTarget? parse(Uri uri) {
    if (uri.scheme.toLowerCase() != scheme) return null;
    String kind = uri.host.toLowerCase();
    List<String> segments = uri.pathSegments.where((String s) => s.isNotEmpty).toList();
    if (kind.isEmpty && segments.isNotEmpty) {
      kind = segments.first.toLowerCase();
      segments = segments.skip(1).toList();
    }
    if (!DeepLinkKind.all.contains(kind)) return null;
    if (segments.length != 1) return null;
    final String id = segments.single;
    if (!_id.hasMatch(id)) return null;
    return DeepLinkTarget(kind: kind, id: id);
  }

  /// Convenience for raw strings (push notifications carry a url field).
  static DeepLinkTarget? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final Uri? uri = Uri.tryParse(raw.trim());
    return uri == null ? null : parse(uri);
  }

  /// The platform stream: the cold-start link first, then every warm link.
  /// Foreign schemes and malformed ids are dropped silently — the OS can send
  /// anything, and a bad link must not open a route.
  static Stream<DeepLinkTarget> targets() async* {
    final AppLinks links = AppLinks();
    try {
      final Uri? initial = await links.getInitialLink();
      final DeepLinkTarget? target = initial == null ? null : parse(initial);
      if (target != null) yield target;
    } catch (_) {
      // platform channel unavailable (tests, desktop): no initial link
    }
    try {
      await for (final Uri uri in links.uriLinkStream) {
        final DeepLinkTarget? target = parse(uri);
        if (target != null) yield target;
      }
    } catch (_) {
      // stream closed by the platform
    }
  }
}
