import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/cloud_error.dart';
import '../models/cloud_models.dart';
import '../models/settings_models.dart';
import '../providers/settings_provider.dart';
import 'rclone_service.dart';

/// Freshness classification of a cached directory listing.
enum CacheLookupState {
  miss,
  fresh,
  stale,
}

/// Immutable RAM-only cache entry for a single listed directory.
class DirectoryCacheEntry {
  DirectoryCacheEntry({
    required List<CloudItem> items,
    required this.fetchedAt,
  }) : items = List<CloudItem>.unmodifiable(items);

  final List<CloudItem> items;
  final DateTime fetchedAt;
}

/// Result of looking up a `(remote, path)` entry in [DirectoryCacheService].
class DirectoryCacheLookup {
  const DirectoryCacheLookup({
    required this.state,
    this.items,
  });

  const DirectoryCacheLookup.miss()
      : state = CacheLookupState.miss,
        items = null;

  final CacheLookupState state;
  final List<CloudItem>? items;

  bool get hasData => items != null;
  bool get isFresh => state == CacheLookupState.fresh;
  bool get isStale => state == CacheLookupState.stale;
}

class _PrefetchRequest {
  _PrefetchRequest({
    required this.remote,
    required this.path,
    required this.priority,
    required this.generation,
    required this.remainingDepth,
    required this.maxGrandchildren,
    required this.showHiddenFiles,
  });

  final String remote;
  final String path;
  final int priority;
  final int generation;
  final int remainingDepth;
  final int maxGrandchildren;
  final bool showHiddenFiles;

  String get key => DirectoryCacheService.cacheKey(remote, path);
}

/// Shared Riverpod provider for the RAM-only directory LRU cache & speculative prefetcher.
final directoryCacheServiceProvider = Provider<DirectoryCacheService>((ref) {
  final service = DirectoryCacheService(
    readRclone: () => ref.read(rcloneServiceProvider),
    readPrefetchMode: () => ref.read(settingsProvider).navigationPrefetchMode,
  );
  ref.onDispose(service.dispose);
  return service;
});

/// RAM-only LRU directory listing cache with Stale-While-Revalidate (SWR),
/// in-flight request deduplication, rate-limit cooldown, and speculative
/// subfolder / hover / remote-root prefetching.
class DirectoryCacheService {
  DirectoryCacheService({
    required this.readRclone,
    required this.readPrefetchMode,
    DateTime Function()? clock,
    this.maxEntries = 250,
    this.maxTotalItems = 25000,
    this.maxSingleDirItems = 10000,
    this.freshTtl = const Duration(seconds: 60),
    this.maxStaleAge = const Duration(minutes: 10),
    this.maxConcurrentPrefetchesPerRemote = 2,
    this.maxTotalConcurrentPrefetches = 4,
    this.rateLimitCooldown = const Duration(seconds: 60),
  }) : _clock = clock ?? DateTime.now;

  final RcloneService Function() readRclone;
  final NavigationPrefetchMode Function() readPrefetchMode;
  final DateTime Function() _clock;
  final int maxEntries;
  final int maxTotalItems;
  final int maxSingleDirItems;
  final Duration freshTtl;
  final Duration maxStaleAge;
  final int maxConcurrentPrefetchesPerRemote;
  final int maxTotalConcurrentPrefetches;
  final Duration rateLimitCooldown;

  final LinkedHashMap<String, DirectoryCacheEntry> _cache = LinkedHashMap();
  final Map<String, Future<List<CloudItem>>> _inFlight = {};
  final List<_PrefetchRequest> _prefetchQueue = [];
  final Set<String> _queuedKeys = {};
  final Map<String, int> _activePrefetchesPerRemote = {};
  final Map<String, DateTime> _remoteCooldownUntil = {};

  int _totalItems = 0;
  int _activeTotalPrefetches = 0;
  int _generation = 0;
  bool _disposed = false;

  /// Normalizes directory paths so `"/Docs/2026/"` and `"Docs//2026"` share the same key.
  static String normalizePath(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty || trimmed == '/') return '';
    final segments = trimmed
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    return segments.join('/');
  }

  /// Canonical cache key for `(remote, path)`.
  static String cacheKey(String remote, String path) =>
      '${remote.trim()}::${normalizePath(path)}';

  /// Current number of cached directories in RAM.
  int get length => _cache.length;

  /// Current total number of cached [CloudItem]s held across all entries in RAM.
  int get totalCachedItems => _totalItems;

  /// Number of currently active in-flight directory listing requests.
  int get inFlightCount => _inFlight.length;

  /// Number of pending queued background prefetches.
  int get pendingPrefetchCount => _prefetchQueue.length;

  void _removeKey(String key) {
    final removed = _cache.remove(key);
    if (removed != null) {
      _totalItems = (_totalItems - removed.items.length).clamp(0, 1 << 30);
    }
  }

  /// Looks up `(remote, path)` in the RAM LRU cache without triggering network I/O.
  DirectoryCacheLookup lookup(String remote, String path) {
    final key = cacheKey(remote, path);
    final entry = _cache[key];
    if (entry == null) {
      return const DirectoryCacheLookup.miss();
    }

    final age = _clock().difference(entry.fetchedAt);
    if (age > maxStaleAge) {
      _removeKey(key);
      return const DirectoryCacheLookup.miss();
    }

    // Touch LRU position (move to most-recently-used tail)
    _cache.remove(key);
    _cache[key] = entry;

    if (age <= freshTtl) {
      return DirectoryCacheLookup(
        state: CacheLookupState.fresh,
        items: entry.items,
      );
    }
    return DirectoryCacheLookup(
      state: CacheLookupState.stale,
      items: entry.items,
    );
  }

  /// Inserts or refreshes a directory listing in the bounded LRU cache.
  /// Enforces both [maxEntries] and [maxTotalItems] RAM budgets.
  void put(String remote, String path, List<CloudItem> items) {
    if (_disposed) return;
    final key = cacheKey(remote, path);
    _removeKey(key);
    if (items.length > maxSingleDirItems) {
      // Skip caching single mega-directories to prevent OOM on mobile devices.
      return;
    }
    final entry = DirectoryCacheEntry(
      items: items,
      fetchedAt: _clock(),
    );
    _cache[key] = entry;
    _totalItems += entry.items.length;

    while (_cache.length > maxEntries ||
        (_totalItems > maxTotalItems && _cache.length > 1)) {
      _removeKey(_cache.keys.first);
    }
  }

  /// Fetches `(remote, path)` via [RcloneService], joining any already in-flight
  /// request for the same directory unless [forceRefresh] is true.
  Future<List<CloudItem>> fetchDirectory({
    required String remote,
    String path = '',
    bool forceRefresh = false,
    int priority = ListDirectoryPriority.foreground,
  }) {
    final cleanRemote = remote.trim();
    final cleanPath = normalizePath(path);
    final key = cacheKey(cleanRemote, cleanPath);

    if (!forceRefresh) {
      final existing = _inFlight[key];
      if (existing != null) {
        return existing;
      }
    }

    late final Future<List<CloudItem>> requestFuture;
    requestFuture = _invokeList(
      remote: cleanRemote,
      path: cleanPath,
      priority: priority,
    ).then((items) {
      if (identical(_inFlight[key], requestFuture)) {
        put(cleanRemote, cleanPath, items);
      }
      return List<CloudItem>.unmodifiable(items);
    }).whenComplete(() {
      if (identical(_inFlight[key], requestFuture)) {
        _inFlight.remove(key);
      }
    });

    _inFlight[key] = requestFuture;
    return requestFuture;
  }

  Future<List<CloudItem>> _invokeList({
    required String remote,
    required String path,
    required int priority,
  }) {
    final rclone = readRclone();
    // Use priority worker pool on the concrete RcloneService while remaining
    // 100% compatible with Fake/Mock RcloneService subclasses in tests.
    if (rclone.runtimeType == RcloneService) {
      return rclone.listDirectoryWithPriority(
        remote: remote,
        path: path,
        priority: priority,
      );
    }
    return rclone.listDirectory(remote: remote, path: path);
  }

  /// Advances the navigation generation and drops stale queued low-priority prefetches.
  void cancelStalePrefetches() {
    _generation++;
    _prefetchQueue.removeWhere((req) {
      final stale = req.priority >= ListDirectoryPriority.prefetch &&
          req.generation < _generation;
      if (stale) {
        _queuedKeys.remove(req.key);
      }
      return stale;
    });
  }

  /// Schedules speculative background prefetching for child directories of `(remote, parentPath)`.
  void scheduleSubfolderPrefetch({
    required String remote,
    required String parentPath,
    required List<CloudItem> items,
    bool showHiddenFiles = false,
  }) {
    if (_disposed || remote.trim().isEmpty) return;
    final mode = readPrefetchMode();
    if (mode == NavigationPrefetchMode.off) return;
    if (_isRemoteInCooldown(remote)) return;

    cancelStalePrefetches();
    final currentGen = _generation;

    final childDirs = items
        .where(
          (item) =>
              item.isDir && (showHiddenFiles || !item.name.startsWith('.')),
        )
        .toList(growable: false);
    if (childDirs.isEmpty) return;

    final int maxDepth1;
    final int depth2Levels;
    final int maxGrandchildren;

    if (mode == NavigationPrefetchMode.aggressive) {
      maxDepth1 = 24;
      depth2Levels = 1;
      maxGrandchildren = 8;
    } else {
      // Balanced: top 12 subfolders; peek Depth 2 only on lean directories (<= 4 folders)
      maxDepth1 = 12;
      depth2Levels = childDirs.length <= 4 ? 1 : 0;
      maxGrandchildren = 6;
    }

    final cleanParent = normalizePath(parentPath);
    for (final dir in childDirs.take(maxDepth1)) {
      final childPath = _resolveChildPath(cleanParent, dir);
      _enqueuePrefetch(
        _PrefetchRequest(
          remote: remote.trim(),
          path: childPath,
          priority: ListDirectoryPriority.prefetch,
          generation: currentGen,
          remainingDepth: depth2Levels,
          maxGrandchildren: maxGrandchildren,
          showHiddenFiles: showHiddenFiles,
        ),
      );
    }
    _pumpPrefetchQueue();
  }

  /// Prioritizes prefetching a single folder (e.g. triggered by desktop hover intent).
  void prefetchSingleFolder({
    required String remote,
    required String path,
    int priority = ListDirectoryPriority.hover,
  }) {
    if (_disposed || remote.trim().isEmpty) return;
    final mode = readPrefetchMode();
    if (mode == NavigationPrefetchMode.off) return;
    if (_isRemoteInCooldown(remote)) return;

    final cleanRemote = remote.trim();
    final cleanPath = normalizePath(path);
    final key = cacheKey(cleanRemote, cleanPath);

    if (lookup(cleanRemote, cleanPath).isFresh || _inFlight.containsKey(key)) {
      return;
    }

    // If already queued at lower priority, promote it to the front
    final existingIdx = _prefetchQueue.indexWhere((r) => r.key == key);
    if (existingIdx != -1) {
      final existing = _prefetchQueue.removeAt(existingIdx);
      _prefetchQueue.insert(
        0,
        _PrefetchRequest(
          remote: existing.remote,
          path: existing.path,
          priority: priority,
          generation: _generation,
          remainingDepth: existing.remainingDepth,
          maxGrandchildren: existing.maxGrandchildren,
          showHiddenFiles: existing.showHiddenFiles,
        ),
      );
      _pumpPrefetchQueue();
      return;
    }

    _enqueuePrefetch(
      _PrefetchRequest(
        remote: cleanRemote,
        path: cleanPath,
        priority: priority,
        generation: _generation,
        remainingDepth: 0,
        maxGrandchildren: 0,
        showHiddenFiles: false,
      ),
      insertFront: true,
    );
    _pumpPrefetchQueue();
  }

  /// Quietly pre-warms root directories of connected remotes (e.g. right after Home loads).
  void prewarmRemotes(Iterable<String> remotes, {int maxRemotes = 6}) {
    if (_disposed) return;
    final mode = readPrefetchMode();
    if (mode == NavigationPrefetchMode.off) return;

    final currentGen = _generation;
    var count = 0;
    for (final rawRemote in remotes) {
      if (count >= maxRemotes) break;
      final remote = rawRemote.trim();
      if (remote.isEmpty || _isRemoteInCooldown(remote)) continue;
      count++;
      _enqueuePrefetch(
        _PrefetchRequest(
          remote: remote,
          path: '',
          priority: ListDirectoryPriority.prefetch,
          generation: currentGen,
          remainingDepth: 0,
          maxGrandchildren: 0,
          showHiddenFiles: false,
        ),
      );
    }
    _pumpPrefetchQueue();
  }

  String _resolveChildPath(String cleanParent, CloudItem dir) {
    final raw = normalizePath(dir.path);
    if (raw.isEmpty) {
      return cleanParent.isEmpty ? dir.name : '$cleanParent/${dir.name}';
    }
    if (cleanParent.isNotEmpty &&
        !raw.startsWith('$cleanParent/') &&
        raw != cleanParent) {
      return '$cleanParent/$raw';
    }
    return raw;
  }

  void _enqueuePrefetch(_PrefetchRequest req, {bool insertFront = false}) {
    final key = req.key;
    if (_queuedKeys.contains(key) || _inFlight.containsKey(key)) return;
    if (lookup(req.remote, req.path).isFresh) return;

    _queuedKeys.add(key);
    if (insertFront) {
      _prefetchQueue.insert(0, req);
    } else {
      _prefetchQueue.add(req);
    }
  }

  bool _isRemoteInCooldown(String remote) {
    final until = _remoteCooldownUntil[remote.trim()];
    if (until == null) return false;
    if (_clock().isBefore(until)) {
      return true;
    }
    _remoteCooldownUntil.remove(remote.trim());
    return false;
  }

  /// Exposed for tests to verify whether rate-limit/auth backoff is active for [remote].
  bool isRemoteInCooldown(String remote) => _isRemoteInCooldown(remote);

  bool _shouldTriggerCooldown(Object error) {
    final type = CloudErrorType.fromError(error);
    if (type == CloudErrorType.authExpired) {
      return true;
    }
    final msg = error.toString().toLowerCase();
    return msg.contains('429') ||
        msg.contains('rate limit') ||
        msg.contains('ratelimit') ||
        msg.contains('too many requests') ||
        msg.contains('throttl') ||
        msg.contains('quota exceeded') ||
        msg.contains('userratelimitexceeded');
  }

  void _pumpPrefetchQueue() {
    if (_disposed) return;
    if (readPrefetchMode() == NavigationPrefetchMode.off) {
      _prefetchQueue.clear();
      _queuedKeys.clear();
      return;
    }

    while (_activeTotalPrefetches < maxTotalConcurrentPrefetches &&
        _prefetchQueue.isNotEmpty) {
      final idx = _prefetchQueue.indexWhere((req) {
        if (_isRemoteInCooldown(req.remote)) return false;
        final activeForRemote = _activePrefetchesPerRemote[req.remote] ?? 0;
        return activeForRemote < maxConcurrentPrefetchesPerRemote;
      });
      if (idx == -1) {
        // Drop any queued items whose remote just entered cooldown
        _prefetchQueue.removeWhere((req) {
          final drop = _isRemoteInCooldown(req.remote);
          if (drop) _queuedKeys.remove(req.key);
          return drop;
        });
        break;
      }

      final req = _prefetchQueue.removeAt(idx);
      _queuedKeys.remove(req.key);

      // Skip if stale generation or became fresh while waiting in queue
      if (req.priority >= ListDirectoryPriority.prefetch &&
          req.generation < _generation) {
        continue;
      }
      if (lookup(req.remote, req.path).isFresh) {
        continue;
      }

      _activeTotalPrefetches++;
      _activePrefetchesPerRemote[req.remote] =
          (_activePrefetchesPerRemote[req.remote] ?? 0) + 1;

      unawaited(_runPrefetchRequest(req));
    }
  }

  Future<void> _runPrefetchRequest(_PrefetchRequest req) async {
    try {
      final items = await fetchDirectory(
        remote: req.remote,
        path: req.path,
        priority: req.priority,
      );

      // Smart Depth-2 lookahead if still on the same navigation generation
      if (!_disposed &&
          req.remainingDepth > 0 &&
          req.generation == _generation &&
          !_isRemoteInCooldown(req.remote) &&
          readPrefetchMode() != NavigationPrefetchMode.off) {
        final subDirs = items
            .where(
              (item) =>
                  item.isDir &&
                  (req.showHiddenFiles || !item.name.startsWith('.')),
            )
            .take(req.maxGrandchildren);
        for (final sub in subDirs) {
          final grandPath = _resolveChildPath(req.path, sub);
          _enqueuePrefetch(
            _PrefetchRequest(
              remote: req.remote,
              path: grandPath,
              priority: ListDirectoryPriority.prefetch,
              generation: req.generation,
              remainingDepth: req.remainingDepth - 1,
              maxGrandchildren: req.maxGrandchildren,
              showHiddenFiles: req.showHiddenFiles,
            ),
          );
        }
      }
    } catch (e) {
      if (_shouldTriggerCooldown(e)) {
        _remoteCooldownUntil[req.remote] = _clock().add(rateLimitCooldown);
        _prefetchQueue.removeWhere((pending) {
          final drop = pending.remote == req.remote;
          if (drop) _queuedKeys.remove(pending.key);
          return drop;
        });
      }
      // Background prefetches never surface noisy UI errors.
    } finally {
      _activeTotalPrefetches =
          (_activeTotalPrefetches - 1).clamp(0, maxTotalConcurrentPrefetches);
      final remaining = (_activePrefetchesPerRemote[req.remote] ?? 1) - 1;
      if (remaining <= 0) {
        _activePrefetchesPerRemote.remove(req.remote);
      } else {
        _activePrefetchesPerRemote[req.remote] = remaining;
      }
      if (!_disposed) {
        _pumpPrefetchQueue();
      }
    }
  }

  /// Invalidates a single cached directory entry `(remote, path)`.
  void invalidateDirectory(String remote, String path) {
    final key = cacheKey(remote, path);
    _removeKey(key);
    _inFlight.remove(key);
    _prefetchQueue.removeWhere((req) {
      final match = req.key == key;
      if (match) _queuedKeys.remove(req.key);
      return match;
    });
  }

  /// Invalidates `(remote, path)` and all cached descendant directories under it.
  void invalidateSubtree(String remote, String path) {
    final cleanRemote = remote.trim();
    final cleanPath = normalizePath(path);
    if (cleanPath.isEmpty) {
      invalidateRemote(cleanRemote);
      return;
    }

    final exactKey = cacheKey(cleanRemote, cleanPath);
    final childPrefix = '$exactKey/';
    final keysToRemove = _cache.keys
        .where((k) => k == exactKey || k.startsWith(childPrefix))
        .toList(growable: false);
    for (final k in keysToRemove) {
      _removeKey(k);
    }
    _inFlight.removeWhere((k, _) => k == exactKey || k.startsWith(childPrefix));
    _prefetchQueue.removeWhere((req) {
      final match = req.key == exactKey || req.key.startsWith(childPrefix);
      if (match) _queuedKeys.remove(req.key);
      return match;
    });
  }

  /// Invalidates every cached directory and pending prefetch belonging to [remote].
  void invalidateRemote(String remote) {
    final cleanRemote = remote.trim();
    final prefix = '$cleanRemote::';
    final keysToRemove = _cache.keys
        .where((k) => k.startsWith(prefix))
        .toList(growable: false);
    for (final k in keysToRemove) {
      _removeKey(k);
    }
    _inFlight.removeWhere((k, _) => k.startsWith(prefix));
    _remoteCooldownUntil.remove(cleanRemote);
    _prefetchQueue.removeWhere((req) {
      final match = req.remote == cleanRemote;
      if (match) _queuedKeys.remove(req.key);
      return match;
    });
  }

  /// Clears all RAM cache entries, cooldowns, and queued prefetches.
  void clearAll() {
    _cache.clear();
    _totalItems = 0;
    _inFlight.clear();
    _remoteCooldownUntil.clear();
    _prefetchQueue.clear();
    _queuedKeys.clear();
    _generation++;
  }

  /// Releases pending queue state on provider disposal.
  void dispose() {
    _disposed = true;
    clearAll();
  }
}
