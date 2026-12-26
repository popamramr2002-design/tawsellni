import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which groups of the side drawer are open, remembered across closes and
/// launches.
///
/// The owner asked for foldable groups and named the failure himself: a group
/// that shuts every time the drawer opens is worse than no groups at all,
/// because the drawer stops being a map and every destination becomes two taps.
/// So the open set is a preference, stored the same way the language and the
/// text scale are: one key, read once at boot beside them, written on every
/// toggle.
class DrawerFold {
  DrawerFold._();

  static const String _key = 'app_drawer_open_groups';

  /// The group that is open on a fresh install: the work of the role in force.
  /// Fifteen rows across three closed groups is an index, not a drawer.
  static const String defaultGroup = 'work';

  static Set<String> _current = <String>{defaultGroup};

  static Set<String> get current => _current;

  static Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String>? saved = prefs.getStringList(_key);
      // No stored answer is not "nothing open": it is the first launch, and the
      // first launch opens the group she came for.
      if (saved != null) _current = saved.toSet();
    } catch (_) {
      // A preference that cannot be read leaves the default; it never throws
      // into boot, which would cost the whole app a screen over a fold.
    }
  }

  static Future<void> save(Set<String> open) async {
    _current = open;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, open.toList());
    } catch (_) {
      // The choice still holds for this session in [_current].
    }
  }
}

/// The live open set. Seeded from [DrawerFold.current] so the drawer paints the
/// remembered state on its first frame rather than opening everything and then
/// folding it.
final StateProvider<Set<String>> openDrawerGroupsProvider =
    StateProvider<Set<String>>((Ref ref) => DrawerFold.current);
