import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import '../models/quick_peek_models.dart';
import '../models/settings_models.dart';
import '../models/shared_models.dart';
import 'file_opener_service.dart';
import 'rclone_service.dart';
import 'thumbnail_service.dart';

class _HdPreviewCacheEntry {
  const _HdPreviewCacheEntry({
    required this.bytes,
    required this.source,
  });

  final Uint8List bytes;
  final String source;
}

class _OriginalCacheEntry {
  const _OriginalCacheEntry({
    required this.file,
    required this.source,
  });

  final File file;
  final String source;
}

/// Coordinates fast photo loading, caching, adjacent prefetching, cancellation,
/// and Crypt E2E vault zero-leak cleanup for [PhotoQuickPeekScreen].
class QuickPeekLoader {
  QuickPeekLoader({
    required this.rcloneService,
    required this.fileOpenerService,
    required this.thumbnailService,
    required this.qualityMode,
    this.maxHdMemoryEntries = 12,
    this.maxHdMemoryBytes = 16 * 1024 * 1024,
    this.autoOriginalThresholdBytes = 1536 * 1024, // 1.5 MB
    this.maxOriginalPrefetchBytes = 25 * 1024 * 1024, // 25 MB
  });

  static const int hdPreviewDimension = 1600;

  final RcloneService rcloneService;
  final FileOpenerService fileOpenerService;
  final ThumbnailService thumbnailService;
  final QuickPeekQualityMode qualityMode;
  final int maxHdMemoryEntries;
  final int maxHdMemoryBytes;
  final int autoOriginalThresholdBytes;
  final int maxOriginalPrefetchBytes;

  static const int maxOriginalCacheEntries = 64;

  final LinkedHashMap<String, _HdPreviewCacheEntry> _hdCache =
      LinkedHashMap<String, _HdPreviewCacheEntry>();
  int _currentHdBytes = 0;

  final LinkedHashMap<String, _OriginalCacheEntry> _originalCache =
      LinkedHashMap<String, _OriginalCacheEntry>();
  final Map<String, PreviewFetchCancellationToken> _activeLoadTokens = {};
  final Map<String, PreviewFetchCancellationToken> _prefetchTokens = {};

  bool _touchedVault = false;
  bool _disposed = false;

  int get hdCacheEntryCount => _hdCache.length;
  int get hdCacheByteCount => _currentHdBytes;
  int get originalCacheEntryCount => _originalCache.length;
  bool get touchedVault => _touchedVault;

  void _putOriginalInMemory(String key, _OriginalCacheEntry entry) {
    _originalCache.remove(key);
    _originalCache[key] = entry;
    while (_originalCache.length > maxOriginalCacheEntries) {
      _originalCache.remove(_originalCache.keys.first);
    }
  }

  /// Synchronous Frame-0 display lookup: returns an already-loaded full original,
  /// cached HD preview, or existing 256 px thumbnail placeholder with zero I/O.
  PhotoQuickPeekLoadResult? getInitialDisplaySync(PhotoQuickPeekEntry entry) {
    if (_disposed) return null;
    final key = entry.stableKey;

    final orig = _originalCache[key];
    if (orig != null && orig.file.existsSync()) {
      return PhotoQuickPeekLoadResult.fullOriginal(
        localFile: orig.file,
        source: orig.source,
      );
    }

    if (qualityMode == QuickPeekQualityMode.hdPreview ||
        !FileOpenerService.isFlutterDecodableImage(entry.item)) {
      final hd = _getHdFromMemory(key);
      if (hd != null) {
        return PhotoQuickPeekLoadResult.hdPreview(
          bytes: hd.bytes,
          source: hd.source,
          canUpgradeToOriginal:
              FileOpenerService.isFlutterDecodableImage(entry.item) &&
                  entry.canDownload,
        );
      }
    }

    if (!entry.isCryptVault) {
      final thumb = thumbnailService.getCachedSync(
        remote: entry.remote,
        item: entry.item,
        currentPath: entry.currentPath,
        remoteType: entry.remoteType,
      );
      if (thumb != null && thumb.hasVisual) {
        return PhotoQuickPeekLoadResult.thumbnailPlaceholder(
          bytes: thumb.bytes,
          localFile:
              thumb.localFilePath != null ? File(thumb.localFilePath!) : null,
          source: thumb.source,
        );
      }
    }

    return null;
  }

  /// Loads [entry] according to [qualityMode] (or forces full resolution when
  /// [forceOriginal] is `true`, e.g. on zoom > 1.8x or tapping the quality pill).
  Future<PhotoQuickPeekLoadResult?> loadEntry(
    PhotoQuickPeekEntry entry, {
    bool forceOriginal = false,
  }) async {
    if (_disposed) return null;

    final key = entry.stableKey;
    if (entry.isCryptVault) {
      _touchedVault = true;
    }

    // Check session cache first.
    final cachedOrig = _originalCache[key];
    if (cachedOrig != null && await cachedOrig.file.exists()) {
      return PhotoQuickPeekLoadResult.fullOriginal(
        localFile: cachedOrig.file,
        source: cachedOrig.source,
      );
    }

    final isDecodable = FileOpenerService.isFlutterDecodableImage(entry.item);

    if (!forceOriginal &&
        (qualityMode == QuickPeekQualityMode.hdPreview || !isDecodable)) {
      final hd = _getHdFromMemory(key);
      if (hd != null) {
        return PhotoQuickPeekLoadResult.hdPreview(
          bytes: hd.bytes,
          source: hd.source,
          canUpgradeToOriginal: isDecodable && entry.canDownload,
        );
      }
    }

    // Cancel any previous active load for the same key and register a fresh token.
    final prevToken = _activeLoadTokens.remove(key);
    if (prevToken != null) {
      unawaited(prevToken.cancel());
    }
    final token = PreviewFetchCancellationToken();
    _activeLoadTokens[key] = token;

    try {
      // 1. Non-Flutter-decodable cloud photos (e.g. .heic / .heif / RAW / TIFF):
      //    always render via server-side 1600 px JPEG preview.
      if (!isDecodable) {
        if (entry.isCryptVault ||
            !FileOpenerService.supportsServerHdPreview(entry.remoteType)) {
          return const PhotoQuickPeekLoadResult.unsupportedFormat();
        }
        final hd = await _fetchHdPreview(entry);
        if (_disposed || token.isCancelled) return null;
        if (hd != null) {
          _putHdInMemory(key, hd);
          return PhotoQuickPeekLoadResult.hdPreview(
            bytes: hd.bytes,
            source: hd.source,
            canUpgradeToOriginal: false,
          );
        }
        return const PhotoQuickPeekLoadResult.unsupportedFormat();
      }

      // 2. Fast HD preview mode (Data Saver): reuse local/cached original first
      //    (0 network bytes), otherwise fetch ~1600 px server preview and fall back
      //    to full original for small images or unsupported providers.
      if (!forceOriginal &&
          qualityMode == QuickPeekQualityMode.hdPreview &&
          !entry.isCryptVault &&
          !entry.isLocal) {
        final existingOriginal = await fileOpenerService.findCachedPreviewFile(
          item: entry.item,
          remote: entry.remote,
          currentPath: entry.currentPath,
          sharedItem: entry.sharedItem,
        );
        if (_disposed || token.isCancelled) return null;
        if (existingOriginal != null) {
          _putOriginalInMemory(
            key,
            _OriginalCacheEntry(
              file: existingOriginal,
              source: 'preview_cache',
            ),
          );
          return PhotoQuickPeekLoadResult.fullOriginal(
            localFile: existingOriginal,
            source: 'preview_cache',
          );
        }

        final isSmallImage = entry.item.size > 0 &&
            entry.item.size <= autoOriginalThresholdBytes;
        if (!isSmallImage &&
            FileOpenerService.supportsServerHdPreview(entry.remoteType)) {
          final hd = await _fetchHdPreview(entry);
          if (_disposed || token.isCancelled) return null;
          if (hd != null) {
            _putHdInMemory(key, hd);
            return PhotoQuickPeekLoadResult.hdPreview(
              bytes: hd.bytes,
              source: hd.source,
              canUpgradeToOriginal: entry.canDownload,
            );
          }
        }
      }

      // 3. Full-resolution original (default mode, local disks, vaults, S3/SFTP,
      //    small files, forced zoom upgrade, or HD fallback).
      return await _loadFullOriginal(entry, token);
    } catch (e) {
      if (_disposed || token.isCancelled) return null;
      return PhotoQuickPeekLoadResult.error(e.toString());
    } finally {
      if (identical(_activeLoadTokens[key], token)) {
        _activeLoadTokens.remove(key);
      }
    }
  }

  /// Cancels any active load for [entry] (e.g. when user swipes away mid-download).
  void cancelLoad(PhotoQuickPeekEntry entry) {
    final token = _activeLoadTokens.remove(entry.stableKey);
    if (token != null) {
      unawaited(token.cancel());
    }
  }

  /// Silently prefetches immediate adjacent photos (`index + 1`, `index - 1`)
  /// on unmetered networks. Automatically skipped for single-photo sessions and
  /// Crypt E2E vaults.
  Future<void> prefetchAdjacent(
    List<PhotoQuickPeekEntry> entries,
    int currentIndex,
  ) async {
    if (_disposed || entries.length <= 1) return;

    final targetIndices = <int>[];
    if (currentIndex + 1 < entries.length) targetIndices.add(currentIndex + 1);
    if (currentIndex - 1 >= 0) targetIndices.add(currentIndex - 1);

    final keepKeys = targetIndices.map((i) => entries[i].stableKey).toSet();
    final staleKeys = _prefetchTokens.keys
        .where((k) => !keepKeys.contains(k))
        .toList(growable: false);
    for (final k in staleKeys) {
      final token = _prefetchTokens.remove(k);
      if (token != null) {
        unawaited(token.cancel());
      }
    }

    if (targetIndices.isEmpty) return;

    final metered = await thumbnailService.isMeteredNetwork();
    if (_disposed || metered) return;

    for (final idx in targetIndices) {
      if (_disposed) return;
      final neighbor = entries[idx];
      // Never speculatively fetch videos or decrypt Crypt vault photos.
      if (neighbor.isVideo || neighbor.isCryptVault || neighbor.isLocal) {
        continue;
      }

      final key = neighbor.stableKey;
      if (_originalCache.containsKey(key) || _prefetchTokens.containsKey(key)) {
        continue;
      }

      final isDecodable =
          FileOpenerService.isFlutterDecodableImage(neighbor.item);
      if (qualityMode == QuickPeekQualityMode.hdPreview || !isDecodable) {
        if (_hdCache.containsKey(key)) continue;
        if (!FileOpenerService.supportsServerHdPreview(neighbor.remoteType)) {
          if (!isDecodable) continue;
        } else {
          final token = PreviewFetchCancellationToken();
          _prefetchTokens[key] = token;
          unawaited(
            _fetchHdPreview(neighbor).then((hd) {
              if (!_disposed && !token.isCancelled && hd != null) {
                _putHdInMemory(key, hd);
              }
            }).catchError((_) {}).whenComplete(() {
              if (identical(_prefetchTokens[key], token)) {
                _prefetchTokens.remove(key);
              }
            }),
          );
          continue;
        }
      }

      if (!isDecodable) continue;
      if (neighbor.item.size > maxOriginalPrefetchBytes) continue;

      final token = PreviewFetchCancellationToken();
      _prefetchTokens[key] = token;
      unawaited(
        fileOpenerService
            .fetchPreviewFile(
              item: neighbor.item,
              remote: neighbor.remote,
              currentPath: neighbor.currentPath,
              sharedItem: neighbor.sharedItem,
              cancelToken: token,
            )
            .then((file) {
          if (!_disposed && !token.isCancelled && file != null) {
            _putOriginalInMemory(
              key,
              _OriginalCacheEntry(
                file: file,
                source: 'preview_cache',
              ),
            );
          }
        }).catchError((_) {}).whenComplete(() {
          if (identical(_prefetchTokens[key], token)) {
            _prefetchTokens.remove(key);
          }
        }),
      );
    }
  }

  /// Invalidates any session cache entry for [entry] (e.g. after rename/delete).
  void evictEntry(PhotoQuickPeekEntry entry) {
    final key = entry.stableKey;
    _originalCache.remove(key);
    final removed = _hdCache.remove(key);
    if (removed != null) {
      _currentHdBytes -= removed.bytes.length;
    }
    final active = _activeLoadTokens.remove(key);
    if (active != null) unawaited(active.cancel());
    final prefetch = _prefetchTokens.remove(key);
    if (prefetch != null) unawaited(prefetch.cancel());
  }

  Future<PhotoQuickPeekLoadResult?> _loadFullOriginal(
    PhotoQuickPeekEntry entry,
    PreviewFetchCancellationToken token,
  ) async {
    final file = await fileOpenerService.fetchPreviewFile(
      item: entry.item,
      remote: entry.remote,
      currentPath: entry.currentPath,
      sharedItem: entry.sharedItem,
      cancelToken: token,
    );
    if (_disposed || token.isCancelled) return null;
    if (file == null) {
      return const PhotoQuickPeekLoadResult.error('Unable to load image');
    }

    final String source;
    if (entry.isLocal) {
      source = 'local_file';
    } else if (entry.isCryptVault) {
      source = 'vault_ephemeral';
    } else {
      source = 'full_original';
    }

    _putOriginalInMemory(
      entry.stableKey,
      _OriginalCacheEntry(
        file: file,
        source: source,
      ),
    );
    return PhotoQuickPeekLoadResult.fullOriginal(
      localFile: file,
      source: source,
    );
  }

  Future<_HdPreviewCacheEntry?> _fetchHdPreview(
    PhotoQuickPeekEntry entry,
  ) async {
    if (entry.isCryptVault || entry.isLocal) return null;
    try {
      final apiRemote = SharedRemoteKey.baseRemote(entry.remote);
      final fetched = await rcloneService.getThumbnail(
        remote: apiRemote,
        filePath: entry.canonicalPath,
        fileId: entry.effectiveThumbnailId,
        maxSize: hdPreviewDimension,
        allowRangeFallback: false,
      );
      if (fetched.hasBytes) {
        return _HdPreviewCacheEntry(
          bytes: fetched.bytes!,
          source: fetched.source,
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  _HdPreviewCacheEntry? _getHdFromMemory(String key) {
    final existing = _hdCache.remove(key);
    if (existing == null) return null;
    _hdCache[key] = existing; // Touch MRU
    return existing;
  }

  void _putHdInMemory(String key, _HdPreviewCacheEntry value) {
    final prev = _hdCache.remove(key);
    if (prev != null) {
      _currentHdBytes -= prev.bytes.length;
    }
    _hdCache[key] = value;
    _currentHdBytes += value.bytes.length;

    while (_hdCache.length > maxHdMemoryEntries ||
        (_currentHdBytes > maxHdMemoryBytes && _hdCache.length > 1)) {
      final oldestKey = _hdCache.keys.first;
      final removed = _hdCache.remove(oldestKey);
      if (removed != null) {
        _currentHdBytes -= removed.bytes.length;
      }
    }
  }

  /// Cancels all in-flight transfers, clears bounded HD RAM cache, and wipes
  /// ephemeral `0700` Crypt vault previews if any vault photo was viewed.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    final tokens = <PreviewFetchCancellationToken>[
      ..._activeLoadTokens.values,
      ..._prefetchTokens.values,
    ];
    _activeLoadTokens.clear();
    _prefetchTokens.clear();
    for (final token in tokens) {
      unawaited(token.cancel());
    }

    _hdCache.clear();
    _currentHdBytes = 0;
    _originalCache.clear();

    if (_touchedVault) {
      await fileOpenerService.clearVaultPreviews();
    }
  }
}
