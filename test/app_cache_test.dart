import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/cache/app_cache.dart';

/// ADR-003 — LRU + TTL, and the single-flight load that stops three rebuilds
/// from making three requests.
void main() {
  group('MemoryCache', () {
    test('loads once and serves the second call from cache', () async {
      DateTime now = DateTime.utc(2026, 1, 1);
      final MemoryCache<String, List<String>> cache = MemoryCache<String, List<String>>(
        maxEntries: 10,
        ttl: const Duration(hours: 1),
        clock: () => now,
      );
      int loads = 0;
      Future<List<String>> load() async {
        loads++;
        return <String>['cairo'];
      }

      expect(await cache.getOrLoad('all', load), <String>['cairo']);
      expect(await cache.getOrLoad('all', load), <String>['cairo']);
      expect(loads, 1);

      // Two concurrent callers share one in-flight load.
      final MemoryCache<String, int> second = MemoryCache<String, int>(
        maxEntries: 2,
        ttl: const Duration(minutes: 5),
        clock: () => now,
      );
      int concurrentLoads = 0;
      Future<int> slow() async {
        concurrentLoads++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return 7;
      }

      final List<int> values = await Future.wait<int>(<Future<int>>[
        second.getOrLoad('k', slow),
        second.getOrLoad('k', slow),
      ]);
      expect(values, <int>[7, 7]);
      expect(concurrentLoads, 1);
      now = now;
    });

    test('TTL expiry and invalidation force a new load', () async {
      DateTime now = DateTime.utc(2026, 1, 1);
      final MemoryCache<String, String> cache = MemoryCache<String, String>(
        maxEntries: 5,
        ttl: const Duration(minutes: 10),
        clock: () => now,
      );
      int loads = 0;
      Future<String> load() async {
        loads++;
        return 'v$loads';
      }

      expect(await cache.getOrLoad('a', load), 'v1');
      now = now.add(const Duration(minutes: 9));
      expect(await cache.getOrLoad('a', load), 'v1');
      now = now.add(const Duration(minutes: 2));
      expect(await cache.getOrLoad('a', load), 'v2');

      cache.invalidate('a');
      expect(await cache.getOrLoad('a', load), 'v3');
      cache.clear();
      expect(cache.length, 0);
    });

    test('LRU evicts the least recently used key at maxEntries', () async {
      final MemoryCache<String, int> cache = MemoryCache<String, int>(
        maxEntries: 2,
        ttl: const Duration(hours: 1),
      );
      cache.set('a', 1);
      cache.set('b', 2);
      expect(cache.get('a'), 1); // 'a' is now most recently used
      cache.set('c', 3);
      expect(cache.get('b'), isNull);
      expect(cache.get('a'), 1);
      expect(cache.get('c'), 3);
      expect(AppCache.pricingRules.ttl, const Duration(minutes: 5));
      expect(AppCache.governorates.ttl, const Duration(hours: 24));
    });
  });
}
