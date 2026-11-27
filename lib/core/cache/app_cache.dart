import 'dart:collection';

/// LRU + TTL cache (ADR-003) with no third-party dependency.
///
/// The lists this app caches change a few times a month (governorates,
/// neighbourhoods, pricing rules, grocery aisles), so every booking screen was
/// paying a full network round trip for data it had seconds earlier. The caches
/// below are process-wide and bounded: a runaway key can never grow the heap,
/// and every entry has an explicit TTL instead of living until the app is killed.
///
/// `null` is not a cacheable value — use a sentinel at the call site when "the
/// row does not exist" must also be remembered.
class MemoryCache<K, V> {
  MemoryCache({
    required this.maxEntries,
    required this.ttl,
    DateTime Function()? clock,
  })  : assert(maxEntries > 0),
        _clock = clock ?? DateTime.now;

  final int maxEntries;
  final Duration ttl;
  final DateTime Function() _clock;

  final LinkedHashMap<K, _CacheEntry<V>> _entries = LinkedHashMap<K, _CacheEntry<V>>();
  final Map<K, Future<V>> _inFlight = <K, Future<V>>{};

  int get length => _entries.length;

  /// Fresh value or null. Touching an entry makes it the most recently used.
  V? get(K key) {
    final _CacheEntry<V>? entry = _entries.remove(key);
    if (entry == null) return null;
    if (!entry.expiresAt.isAfter(_clock())) return null;
    _entries[key] = entry;
    return entry.value;
  }

  bool containsKey(K key) => get(key) != null;

  void set(K key, V value) {
    _entries.remove(key);
    _entries[key] = _CacheEntry<V>(value, _clock().add(ttl));
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void invalidate(K key) => _entries.remove(key);

  void clear() {
    _entries.clear();
    _inFlight.clear();
  }

  /// Returns the cached value or loads it once. Concurrent callers share one
  /// load, so a screen that rebuilds three times still makes one request.
  Future<V> getOrLoad(K key, Future<V> Function() load) {
    final V? hit = get(key);
    if (hit != null) return Future<V>.value(hit);
    final Future<V>? pending = _inFlight[key];
    if (pending != null) return pending;

    final Future<V> future = load().then<V>((V value) {
      set(key, value);
      return value;
    }).whenComplete(() {
      // Block body, not an arrow: returning the removed future here would make
      // `whenComplete` await the very future it is completing (deadlock).
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }
}

class _CacheEntry<V> {
  _CacheEntry(this.value, this.expiresAt);

  final V value;
  final DateTime expiresAt;
}

/// The named caches and their TTLs, in one place so invalidation is a single
/// call and no screen invents its own duration.
///
/// Values are `Object` on purpose: `lib/core` must not import feature models.
/// Repositories cast after a hit (`cached is List<Governorate>`).
class AppCache {
  AppCache._();

  static final MemoryCache<String, Object> governorates =
      MemoryCache<String, Object>(maxEntries: 10, ttl: const Duration(hours: 24));
  static final MemoryCache<String, Object> neighborhoods =
      MemoryCache<String, Object>(maxEntries: 100, ttl: const Duration(hours: 24));
  static final MemoryCache<String, Object> pricingRules =
      MemoryCache<String, Object>(maxEntries: 1, ttl: const Duration(minutes: 5));
  static final MemoryCache<String, Object> vehicles =
      MemoryCache<String, Object>(maxEntries: 10, ttl: const Duration(hours: 1));
  static final MemoryCache<String, Object> groceryProducts =
      MemoryCache<String, Object>(maxEntries: 50, ttl: const Duration(minutes: 10));

  /// Called after a write that changes what the lists contain (an admin edit, a
  /// new area, a price change) — or from the settings screen.
  static void invalidateAll() {
    governorates.clear();
    neighborhoods.clear();
    pricingRules.clear();
    vehicles.clear();
    groceryProducts.clear();
  }
}
