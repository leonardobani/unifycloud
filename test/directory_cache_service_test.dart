import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/services/directory_cache_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';

class _ControllableRcloneService extends Fake implements RcloneService {
  final Map<String, List<CloudItem>> data = {};
  final Map<String, Object> errors = {};
  final List<String> callLog = [];
  final Map<String, Completer<List<CloudItem>>> pendingCompleters = {};

  bool manualCompletion = false;
  int activeCalls = 0;
  int maxObservedActiveCalls = 0;
  final Map<String, int> activePerRemote = {};
  final Map<String, int> maxObservedPerRemote = {};

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async {
    final key = '$remote:$path';
    callLog.add(key);

    activeCalls++;
    if (activeCalls > maxObservedActiveCalls) {
      maxObservedActiveCalls = activeCalls;
    }
    final perRemote = (activePerRemote[remote] ?? 0) + 1;
    activePerRemote[remote] = perRemote;
    if (perRemote > (maxObservedPerRemote[remote] ?? 0)) {
      maxObservedPerRemote[remote] = perRemote;
    }

    try {
      if (manualCompletion) {
        final completer = Completer<List<CloudItem>>();
        pendingCompleters[key] = completer;
        return await completer.future;
      }

      if (errors.containsKey(key)) {
        throw errors[key]!;
      }
      return List<CloudItem>.from(data[key] ?? const []);
    } finally {
      activeCalls--;
      activePerRemote[remote] = (activePerRemote[remote] ?? 1) - 1;
    }
  }

  void complete(String key, [List<CloudItem>? items]) {
    final completer = pendingCompleters.remove(key);
    if (completer == null || completer.isCompleted) return;
    if (errors.containsKey(key)) {
      completer.completeError(errors[key]!);
    } else {
      completer.complete(items ?? List<CloudItem>.from(data[key] ?? const []));
    }
  }
}

Future<void> _flushMicrotasks([int rounds = 6]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('DirectoryCacheService LRU, Freshness & Deduplication Tests', () {
    test('lookup transitions from miss -> fresh -> stale -> expired miss and normalizes paths', () {
      var now = DateTime.utc(2026, 12, 3, 10);
      final fake = _ControllableRcloneService();
      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => NavigationPrefetchMode.balanced,
        clock: () => now,
      );
      addTearDown(cache.dispose);

      expect(cache.lookup('Drive', 'Docs/2026').state, CacheLookupState.miss);

      cache.put('Drive', '/Docs//2026/', const [
        CloudItem(name: 'a.txt', path: 'Docs/2026/a.txt', isDir: false, size: 1),
      ]);

      // Normalized lookup hits fresh within TTL
      final fresh = cache.lookup('Drive', 'Docs/2026');
      expect(fresh.state, CacheLookupState.fresh);
      expect(fresh.items!.single.name, 'a.txt');

      // Advance past freshTtl (61s) -> stale but still usable for SWR
      now = now.add(const Duration(seconds: 61));
      final stale = cache.lookup('Drive', 'Docs/2026/');
      expect(stale.state, CacheLookupState.stale);
      expect(stale.items!.single.name, 'a.txt');

      // Advance past maxStaleAge (10m 1s from put) -> expired miss & evicted
      now = now.add(const Duration(minutes: 9, seconds: 1));
      final expired = cache.lookup('Drive', 'Docs/2026');
      expect(expired.state, CacheLookupState.miss);
      expect(cache.length, 0);
    });

    test('bounded LRU evicts least-recently-used entry and touching refreshes recency', () {
      final fake = _ControllableRcloneService();
      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => NavigationPrefetchMode.balanced,
        maxEntries: 3,
      );
      addTearDown(cache.dispose);

      cache.put('Drive', 'A', const []);
      cache.put('Drive', 'B', const []);
      cache.put('Drive', 'C', const []);
      expect(cache.length, 3);

      // Touch 'A' so 'B' becomes least-recently-used
      expect(cache.lookup('Drive', 'A').isFresh, isTrue);

      cache.put('Drive', 'D', const []);
      expect(cache.length, 3);
      expect(cache.lookup('Drive', 'A').isFresh, isTrue);
      expect(cache.lookup('Drive', 'B').state, CacheLookupState.miss);
      expect(cache.lookup('Drive', 'C').isFresh, isTrue);
      expect(cache.lookup('Drive', 'D').isFresh, isTrue);
    });

    test('fetchDirectory deduplicates concurrent requests and prevents stale in-flight cache poisoning after invalidation', () async {
      final fake = _ControllableRcloneService()..manualCompletion = true;
      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => NavigationPrefetchMode.balanced,
      );
      addTearDown(cache.dispose);

      // Two concurrent callers share the exact same underlying listDirectory call
      final f1 = cache.fetchDirectory(remote: 'Drive', path: 'Docs');
      final f2 = cache.fetchDirectory(remote: 'Drive', path: '/Docs/');
      expect(fake.callLog, equals(['Drive:Docs']));
      expect(cache.inFlightCount, 1);

      fake.complete('Drive:Docs', const [
        CloudItem(name: 'v1.txt', path: 'Docs/v1.txt', isDir: false, size: 1),
      ]);
      final results = await Future.wait([f1, f2]);
      expect(results[0].single.name, 'v1.txt');
      expect(results[1].single.name, 'v1.txt');
      expect(cache.inFlightCount, 0);

      // Start an in-flight fetch, then invalidate before it returns -> must NOT poison cache
      final oldFetch = cache.fetchDirectory(
        remote: 'Drive',
        path: 'Docs',
        forceRefresh: true,
      );
      cache.invalidateDirectory('Drive', 'Docs');
      expect(cache.lookup('Drive', 'Docs').state, CacheLookupState.miss);

      fake.complete('Drive:Docs', const [
        CloudItem(name: 'stale.txt', path: 'Docs/stale.txt', isDir: false, size: 1),
      ]);
      await oldFetch;
      expect(cache.lookup('Drive', 'Docs').state, CacheLookupState.miss);
    });
  });

  group('DirectoryCacheService Speculative Prefetching & Guards Tests', () {
    test('mode off disables subfolder, hover, and startup prewarm prefetches', () async {
      final fake = _ControllableRcloneService()
        ..data['Drive:A'] = const [];
      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => NavigationPrefetchMode.off,
      );
      addTearDown(cache.dispose);

      cache.scheduleSubfolderPrefetch(
        remote: 'Drive',
        parentPath: '',
        items: const [CloudItem(name: 'A', path: 'A', isDir: true, size: 0)],
      );
      cache.prefetchSingleFolder(remote: 'Drive', path: 'A');
      cache.prewarmRemotes(const ['Drive', 'S3']);
      await _flushMicrotasks();

      expect(fake.callLog, isEmpty);
    });

    test('balanced mode prefetches Depth 2 on lean folders (<=4 dirs) and skips hidden folders', () async {
      final fake = _ControllableRcloneService()
        ..data['Drive:Docs'] = const [
          CloudItem(name: '2026', path: 'Docs/2026', isDir: true, size: 0),
          CloudItem(name: '.secret', path: 'Docs/.secret', isDir: true, size: 0),
        ]
        ..data['Drive:Docs/2026'] = const [
          CloudItem(name: 'invoice.pdf', path: 'Docs/2026/invoice.pdf', isDir: false, size: 42),
        ];

      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => NavigationPrefetchMode.balanced,
      );
      addTearDown(cache.dispose);

      cache.scheduleSubfolderPrefetch(
        remote: 'Drive',
        parentPath: '',
        items: const [
          CloudItem(name: 'Docs', path: 'Docs', isDir: true, size: 0),
          CloudItem(name: '.git', path: '.git', isDir: true, size: 0),
          CloudItem(name: 'readme.md', path: 'readme.md', isDir: false, size: 10),
        ],
      );

      await _flushMicrotasks();

      expect(fake.callLog, contains('Drive:Docs'));
      expect(fake.callLog, contains('Drive:Docs/2026'));
      expect(fake.callLog, isNot(contains('Drive:.git')));
      expect(fake.callLog, isNot(contains('Drive:Docs/.secret')));
      expect(cache.lookup('Drive', 'Docs/2026').items!.single.name, 'invoice.pdf');
    });

    test('balanced mode caps Depth 1 at 12 and skips Depth 2 on dense folders; aggressive goes up to 24 + Depth 2', () async {
      final fake = _ControllableRcloneService();
      final denseItems = List.generate(
        15,
        (i) => CloudItem(name: 'F$i', path: 'F$i', isDir: true, size: 0),
      );
      for (var i = 0; i < 15; i++) {
        fake.data['Drive:F$i'] = [
          CloudItem(name: 'Sub$i', path: 'F$i/Sub$i', isDir: true, size: 0),
        ];
        fake.data['Drive:F$i/Sub$i'] = const [];
      }

      var mode = NavigationPrefetchMode.balanced;
      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => mode,
      );
      addTearDown(cache.dispose);

      cache.scheduleSubfolderPrefetch(
        remote: 'Drive',
        parentPath: '',
        items: denseItems,
      );
      await _flushMicrotasks(12);

      // Balanced on 15 dirs: strictly 12 Depth-1 calls and zero Depth-2 calls
      expect(fake.callLog, hasLength(12));
      expect(fake.callLog.any((k) => k.contains('/Sub')), isFalse);

      // Switch to aggressive on a fresh cache -> fetches all 15 + grandchildren
      fake.callLog.clear();
      cache.clearAll();
      mode = NavigationPrefetchMode.aggressive;

      cache.scheduleSubfolderPrefetch(
        remote: 'Drive',
        parentPath: '',
        items: denseItems,
      );
      await _flushMicrotasks(20);

      expect(fake.callLog, contains('Drive:F14'));
      expect(fake.callLog, contains('Drive:F0/Sub0'));
      expect(fake.callLog, contains('Drive:F14/Sub14'));
    });

    test('enforces per-remote concurrency cap, cancels stale generation, and promotes hover intent', () async {
      final fake = _ControllableRcloneService()..manualCompletion = true;
      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => NavigationPrefetchMode.balanced,
      );
      addTearDown(cache.dispose);

      cache.scheduleSubfolderPrefetch(
        remote: 'Drive',
        parentPath: '',
        items: const [
          CloudItem(name: 'D1', path: 'D1', isDir: true, size: 0),
          CloudItem(name: 'D2', path: 'D2', isDir: true, size: 0),
          CloudItem(name: 'D3', path: 'D3', isDir: true, size: 0),
          CloudItem(name: 'D4', path: 'D4', isDir: true, size: 0),
        ],
      );
      await _flushMicrotasks();

      // Only 2 started concurrently for Drive; D3 & D4 remain queued
      expect(fake.callLog, equals(['Drive:D1', 'Drive:D2']));
      expect(fake.maxObservedPerRemote['Drive'], 2);
      expect(cache.pendingPrefetchCount, 2);

      // Hover over D4 -> promoted ahead of D3
      cache.prefetchSingleFolder(remote: 'Drive', path: 'D4');

      // Completing D1 should start D4 next (not D3!)
      fake.complete('Drive:D1', const []);
      await _flushMicrotasks();
      expect(fake.callLog, equals(['Drive:D1', 'Drive:D2', 'Drive:D4']));

      // Cancel stale prefetches (simulating navigating elsewhere) -> drops queued D3
      cache.cancelStalePrefetches();
      expect(cache.pendingPrefetchCount, 0);

      fake.complete('Drive:D2', const []);
      fake.complete('Drive:D4', const []);
      await _flushMicrotasks();
      expect(fake.callLog, isNot(contains('Drive:D3')));
    });

    test('429 rate-limit and auth errors put only that remote into cooldown and recover after timeout', () async {
      var now = DateTime.utc(2026, 12, 3, 12);
      final fake = _ControllableRcloneService()
        ..errors['Drive:A'] = Exception('HTTP 429 Too Many Requests: userRateLimitExceeded')
        ..data['Drive:B'] = const []
        ..data['Other:Root'] = const [];

      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => NavigationPrefetchMode.balanced,
        clock: () => now,
        maxConcurrentPrefetchesPerRemote: 1,
      );
      addTearDown(cache.dispose);

      cache.scheduleSubfolderPrefetch(
        remote: 'Drive',
        parentPath: '',
        items: const [
          CloudItem(name: 'A', path: 'A', isDir: true, size: 0),
          CloudItem(name: 'B', path: 'B', isDir: true, size: 0),
        ],
      );
      await _flushMicrotasks();

      // Drive hit 429 -> entered cooldown and dropped queued B
      expect(cache.isRemoteInCooldown('Drive'), isTrue);
      expect(fake.callLog, equals(['Drive:A']));

      // Other remote is unaffected
      cache.prefetchSingleFolder(remote: 'Other', path: 'Root');
      await _flushMicrotasks();
      expect(fake.callLog, contains('Other:Root'));

      // After cooldown expires, Drive can prefetch again
      now = now.add(const Duration(seconds: 61));
      expect(cache.isRemoteInCooldown('Drive'), isFalse);
      cache.prefetchSingleFolder(remote: 'Drive', path: 'B');
      await _flushMicrotasks();
      expect(fake.callLog, contains('Drive:B'));
    });

    test('prewarmRemotes warms up to maxRemotes and invalidators clear exact scope', () async {
      final fake = _ControllableRcloneService();
      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => NavigationPrefetchMode.balanced,
      );
      addTearDown(cache.dispose);

      cache.prewarmRemotes(const ['R1', 'R2', 'R3', 'R4'], maxRemotes: 3);
      await _flushMicrotasks();
      expect(fake.callLog, equals(['R1:', 'R2:', 'R3:']));

      cache.put('R1', 'Docs', const []);
      cache.put('R1', 'Docs/Sub', const []);
      cache.put('R1', 'Docs2', const []);

      // invalidateSubtree('R1', 'Docs') removes Docs & Docs/Sub but preserves Docs2 and R1 root
      cache.invalidateSubtree('R1', 'Docs');
      expect(cache.lookup('R1', 'Docs').state, CacheLookupState.miss);
      expect(cache.lookup('R1', 'Docs/Sub').state, CacheLookupState.miss);
      expect(cache.lookup('R1', 'Docs2').isFresh, isTrue);
      expect(cache.lookup('R1', '').isFresh, isTrue);

      // invalidateRemote('R1') clears all R1 entries while preserving R2
      cache.invalidateRemote('R1');
      expect(cache.lookup('R1', 'Docs2').state, CacheLookupState.miss);
      expect(cache.lookup('R1', '').state, CacheLookupState.miss);
      expect(cache.lookup('R2', '').isFresh, isTrue);
    });

    test('enforces maxTotalItems and maxSingleDirItems RAM bounds via LRU eviction', () {
      final fake = _ControllableRcloneService();
      final cache = DirectoryCacheService(
        readRclone: () => fake,
        readPrefetchMode: () => NavigationPrefetchMode.off,
        maxEntries: 50,
        maxTotalItems: 10,
        maxSingleDirItems: 6,
      );
      addTearDown(cache.dispose);

      List<CloudItem> makeItems(String prefix, int count) => List.generate(
            count,
            (i) => CloudItem(name: '${prefix}_$i', path: '${prefix}_$i', isDir: false, size: 1),
          );

      // Oversized single directory (> maxSingleDirItems) is not cached
      cache.put('R', 'huge', makeItems('h', 7));
      expect(cache.lookup('R', 'huge').state, CacheLookupState.miss);
      expect(cache.totalCachedItems, 0);

      // Two directories totaling 10 items fit cleanly
      cache.put('R', 'd1', makeItems('a', 5));
      cache.put('R', 'd2', makeItems('b', 5));
      expect(cache.totalCachedItems, 10);

      // Adding a 3rd directory (4 items) evicts LRU 'd1' so total items stay <= 10
      cache.put('R', 'd3', makeItems('c', 4));
      expect(cache.lookup('R', 'd1').state, CacheLookupState.miss);
      expect(cache.lookup('R', 'd2').isFresh, isTrue);
      expect(cache.lookup('R', 'd3').isFresh, isTrue);
      expect(cache.totalCachedItems, 9);
    });
  });
}
