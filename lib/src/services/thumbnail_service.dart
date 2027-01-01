import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/cloud_models.dart';
import '../models/settings_models.dart';
import '../models/shared_models.dart';
import '../providers/cloud_accounts_provider.dart';
import '../providers/settings_provider.dart';
import 'file_opener_service.dart';
import 'rclone_service.dart';

/// Semantic file category for thumbnail rendering and badge overlays.
enum ThumbnailFileKind {
  image,
  pdf,
  officeDoc,
  video,
  unsupported,
}

/// Resolved visual payload ready to display in a thumbnail widget.
class ThumbnailPayload {
  const ThumbnailPayload({
    this.bytes,
    this.localFilePath,
    required this.kind,
    required this.source,
  });

  /// In-memory encoded image bytes (JPEG/PNG/WebP/GIF) from a server-side API,
  /// EXIF range-read, disk thumbnail cache, or native PDF renderer.
  final Uint8List? bytes;

  /// Direct local file path (for local disk images or already-cached local image previews)
  /// to be decoded downsampled via Flutter's `ResizeImage(FileImage(...))`.
  final String? localFilePath;

  final ThumbnailFileKind kind;
  final String source;

  bool get hasVisual =>
      (bytes != null && bytes!.isNotEmpty) ||
      (localFilePath != null && localFilePath!.isNotEmpty);
}

/// Cancellable handle returned by [ThumbnailService.requestThumbnail].
class ThumbnailHandle {
  const ThumbnailHandle({
    required this.future,
    required this.cancel,
  });

  final Future<ThumbnailPayload?> future;
  final VoidCallback cancel;
}

class _MemoryThumbEntry {
  _MemoryThumbEntry({
    required this.payload,
    required this.remote,
    required this.approxBytes,
  });

  final ThumbnailPayload payload;
  final String remote;
  final int approxBytes;
}

class _NegativeEntry {
  const _NegativeEntry({
    required this.remote,
    required this.expiresAt,
  });

  final String remote;
  final DateTime expiresAt;
}

class _ThumbJob {
  _ThumbJob({
    required this.cacheKey,
    required this.task,
  });

  final String cacheKey;
  final Future<ThumbnailPayload?> Function() task;
  final List<Completer<ThumbnailPayload?>> subscribers = [];
  bool started = false;
}

/// Riverpod provider for [ThumbnailService].
final thumbnailServiceProvider = Provider<ThumbnailService>((ref) {
  final service = ThumbnailService(
    rcloneService: ref.watch(rcloneServiceProvider),
    fileOpenerService: ref.watch(fileOpenerServiceProvider),
    ref: ref,
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Zero-full-download file thumbnail engine with 2-tier caching (RAM LRU + bounded disk cache),
/// metered-network awareness, Crypt vault isolation, and cancellable viewport concurrency.
class ThumbnailService {
  ThumbnailService({
    required this.rcloneService,
    required this.fileOpenerService,
    this.ref,
    Future<Directory> Function()? getCacheBaseDir,
    this.isMeteredNetworkOverride,
    this.renderLocalPdfOverride,
    DateTime Function()? clock,
    this.maxConcurrent = 2,
    this.maxMemoryEntries = 200,
    this.maxMemoryBytes = 8 * 1024 * 1024,
    this.maxDiskBytes = FileOpenerService.maxThumbnailDiskCacheBytes,
  })  : _getCacheBaseDir =
            getCacheBaseDir ?? FileOpenerService.defaultCacheBaseDir,
        _clock = clock ?? DateTime.now;

  static const MethodChannel _platformChannel =
      MethodChannel('dev.leonardobani.unifycloud/thumbnails');
  static const int defaultMaxDimension = 256;
  static const int maxSmallImageBytes = 128 * 1024;
  static const int maxDropboxImageBytes = 20 * 1024 * 1024;
  static const int _maxLocalPdfRenderBytes = 64 * 1024 * 1024;
  static int _pdfRenderSeq = 0;
  static const Duration _meteredCacheTtl = Duration(seconds: 5);
  static const Duration _negativeUnsupportedTtl = Duration(minutes: 10);
  static const Duration _negativeTransientTtl = Duration(seconds: 30);
  static const int _maxNegativeEntries = 500;
  static final RegExp _unsafeRemoteCharRegex = RegExp('[^a-zA-Z0-9_-]');

  static const Set<String> _flutterLocalImageExts = {
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
    '.bmp',
    '.wbmp',
  };

  static const Set<String> _allImageExts = {
    ..._flutterLocalImageExts,
    '.ico',
    '.heic',
    '.heif',
    '.tif',
    '.tiff',
    '.avif',
    '.svg',
    '.ppm',
    '.psd',
    '.dng',
    '.raw',
    '.cr2',
    '.nef',
    '.arw',
  };

  static const Set<String> _dropboxImageExts = {
    '.jpg',
    '.jpeg',
    '.png',
    '.tif',
    '.tiff',
    '.gif',
    '.webp',
    '.ppm',
    '.bmp',
  };

  static const Set<String> _officeDocExts = {
    '.doc',
    '.docx',
    '.xls',
    '.xlsx',
    '.ppt',
    '.pptx',
    '.odt',
    '.ods',
    '.odp',
    '.rtf',
    '.gdoc',
    '.gsheet',
    '.gslides',
  };

  static const Set<String> _videoExts = {
    '.mp4',
    '.mov',
    '.m4v',
    '.mkv',
    '.webm',
    '.avi',
    '.3gp',
    '.wmv',
    '.flv',
  };

  final RcloneService rcloneService;
  final FileOpenerService fileOpenerService;
  final Ref? ref;
  final Future<Directory> Function() _getCacheBaseDir;
  final Future<bool> Function()? isMeteredNetworkOverride;
  final Future<Uint8List?> Function(String pdfPath, int maxSize)?
      renderLocalPdfOverride;
  final DateTime Function() _clock;
  final int maxConcurrent;
  final int maxMemoryEntries;
  final int maxMemoryBytes;
  final int maxDiskBytes;

  final LinkedHashMap<String, _MemoryThumbEntry> _memoryCache =
      LinkedHashMap<String, _MemoryThumbEntry>();
  int _currentMemoryBytes = 0;

  final LinkedHashMap<String, _NegativeEntry> _negativeCache =
      LinkedHashMap<String, _NegativeEntry>();

  final Map<String, _ThumbJob> _jobsByKey = {};
  final List<_ThumbJob> _pendingQueue = [];
  int _activeJobs = 0;
  int _diskWriteCounter = 0;
  int _tmpCounter = 0;
  bool _isPruningDiskCache = false;
  bool _disposed = false;

  bool? _cachedMeteredValue;
  DateTime? _cachedMeteredAt;

  String? _linuxPdfTool; // 'pdftoppm', 'gs', or '' (none)
  bool _linuxPdfToolChecked = false;

  /// Classifies a [CloudItem] into its semantic thumbnail kind.
  static ThumbnailFileKind classifyFile(CloudItem item) {
    if (item.isDir) return ThumbnailFileKind.unsupported;
    final ext = p.extension(item.name).toLowerCase();
    final mime = (item.mimeType ?? '').toLowerCase();

    if (ext == '.pdf' || mime == 'application/pdf') {
      return ThumbnailFileKind.pdf;
    }
    if (_allImageExts.contains(ext) || mime.startsWith('image/')) {
      return ThumbnailFileKind.image;
    }
    if (_videoExts.contains(ext) || mime.startsWith('video/')) {
      return ThumbnailFileKind.video;
    }
    if (_officeDocExts.contains(ext) ||
        item.name.trim().toLowerCase().endsWith('.link.html') ||
        mime == 'application/x-link-html' ||
        mime == 'application/x-link-desktop' ||
        mime == 'application/x-link-url' ||
        mime == 'application/x-link-webloc' ||
        SharedItem.isGoogleNativeMime(mime) ||
        mime.contains('officedocument') ||
        mime.contains('msword') ||
        mime.contains('ms-excel') ||
        mime.contains('ms-powerpoint') ||
        mime.contains('opendocument')) {
      return ThumbnailFileKind.officeDoc;
    }
    return ThumbnailFileKind.unsupported;
  }

  /// Whether Flutter's built-in image codec can directly decode [item] from local disk.
  static bool isFlutterDecodableLocalImage(CloudItem item) {
    final ext = p.extension(item.name).toLowerCase();
    return _flutterLocalImageExts.contains(ext);
  }

  /// Pre-filters whether a remote cloud backend can supply a zero-full-download thumbnail.
  static bool canFetchRemoteThumbnail({
    required String? remoteType,
    required CloudItem item,
    required ThumbnailFileKind kind,
  }) {
    if (item.isDir || kind == ThumbnailFileKind.unsupported) return false;
    final type = (remoteType ?? '').trim().toLowerCase();
    if (type.isEmpty || type == 'crypt' || type == 'local') return false;

    switch (type) {
      case 'drive':
      case 'onedrive':
      case 'webdav':
        return true;
      case 'dropbox':
        final ext = p.extension(item.name).toLowerCase();
        if (!_dropboxImageExts.contains(ext)) return false;
        if (item.size > maxDropboxImageBytes) return false;
        return true;
      case 's3':
      case 'sftp':
        final ext = p.extension(item.name).toLowerCase();
        if (ext == '.jpg' || ext == '.jpeg') return true;
        if ((ext == '.png' ||
                ext == '.webp' ||
                ext == '.gif' ||
                ext == '.bmp') &&
            item.size > 0 &&
            item.size <= maxSmallImageBytes) {
          return true;
        }
        return false;
      default:
        return false;
    }
  }

  /// Builds a deterministic cache key that auto-invalidates when file size or modTime changes.
  static String buildCacheKey({
    required String remote,
    required String canonicalPath,
    required CloudItem item,
    required int maxSize,
  }) {
    final modIso = item.modTime?.toUtc().toIso8601String() ?? '';
    final raw =
        '${remote.trim()}::${canonicalPath.trim()}::${item.size}::$modIso::$maxSize';
    return sha256.convert(utf8.encode(raw)).toString();
  }

  String? _resolveRemoteType(String remote, String? remoteTypeOverride) {
    if (remoteTypeOverride != null && remoteTypeOverride.trim().isNotEmpty) {
      return remoteTypeOverride.trim().toLowerCase();
    }
    final trimmed = remote.trim();
    if (trimmed.isEmpty) return 'local';
    if (fileOpenerService.isLocalRemote(trimmed)) return 'local';
    final baseName = SharedRemoteKey.baseRemote(trimmed);
    if (ref != null) {
      try {
        final remotes = ref!.read(cloudAccountsProvider).remotes;
        final match = remotes.where((r) => r.name == baseName).firstOrNull;
        if (match != null) {
          return match.type.trim().toLowerCase();
        }
      } catch (_) {}
    }
    return null;
  }

  ThumbnailMode _resolveEffectiveMode(ThumbnailMode? override) {
    if (override != null) return override;
    if (ref != null) {
      try {
        return ref!.read(settingsProvider).thumbnailMode;
      } catch (_) {}
    }
    return ThumbnailMode.wifiAndLocal;
  }

  /// Synchronous RAM cache check so widgets can render cached thumbnails on Frame 0.
  ThumbnailPayload? getCachedSync({
    required String remote,
    required CloudItem item,
    String? currentPath,
    String? remoteType,
    ThumbnailMode? modeOverride,
    int maxSize = defaultMaxDimension,
  }) {
    final mode = _resolveEffectiveMode(modeOverride);
    if (mode == ThumbnailMode.off) return null;
    final resolvedType = _resolveRemoteType(remote, remoteType);
    if (resolvedType == 'crypt') return null;

    final canonicalPath = resolveRemoteItemPath(item.path, currentPath);
    final key = buildCacheKey(
      remote: remote,
      canonicalPath: canonicalPath,
      item: item,
      maxSize: maxSize,
    );
    return _getFromMemory(key);
  }

  /// Lazily requests a thumbnail for [item] with cancellation support on widget dispose.
  ThumbnailHandle requestThumbnail({
    required String remote,
    required CloudItem item,
    String? currentPath,
    String? remoteType,
    ThumbnailMode? modeOverride,
    int maxSize = defaultMaxDimension,
  }) {
    final mode = _resolveEffectiveMode(modeOverride);
    final kind = classifyFile(item);
    final resolvedType = _resolveRemoteType(remote, remoteType);

    if (_disposed ||
        mode == ThumbnailMode.off ||
        item.isDir ||
        kind == ThumbnailFileKind.unsupported ||
        resolvedType == 'crypt') {
      return ThumbnailHandle(
        future: Future<ThumbnailPayload?>.value(),
        cancel: () {},
      );
    }

    final canonicalPath = resolveRemoteItemPath(item.path, currentPath);
    final cacheKey = buildCacheKey(
      remote: remote,
      canonicalPath: canonicalPath,
      item: item,
      maxSize: maxSize,
    );

    // 1. Instant RAM LRU hit.
    final memHit = _getFromMemory(cacheKey);
    if (memHit != null) {
      return ThumbnailHandle(
        future: Future<ThumbnailPayload?>.value(memHit),
        cancel: () {},
      );
    }

    // 2. Instant negative cache hit.
    if (_isNegativelyCached(cacheKey)) {
      return ThumbnailHandle(
        future: Future<ThumbnailPayload?>.value(),
        cancel: () {},
      );
    }

    // 3. Fast zero-network path for local disk images (resolved asynchronously so
    // scrolling local folders never blocks the UI thread with sync stat syscalls).
    if (resolvedType == 'local' && isFlutterDecodableLocalImage(item)) {
      var cancelled = false;
      final future = () async {
        if (_disposed || cancelled) return null;
        final localPath = await fileOpenerService.resolveLocalFilePathAsync(
          remote: remote,
          item: item,
          currentPath: currentPath,
        );
        if (_disposed || cancelled) return null;
        if (localPath != null) {
          final payload = ThumbnailPayload(
            localFilePath: localPath,
            kind: kind,
            source: 'local_file',
          );
          _putInMemory(cacheKey, remote, payload);
          return payload;
        }
        _putNegative(cacheKey, remote, _negativeUnsupportedTtl);
        return null;
      }();
      return ThumbnailHandle(
        future: future,
        cancel: () {
          cancelled = true;
        },
      );
    }

    // 4. Enqueue cancellable async job (deduplicated per cacheKey).
    final completer = Completer<ThumbnailPayload?>();
    final existing = _jobsByKey[cacheKey];
    if (existing != null) {
      existing.subscribers.add(completer);
    } else {
      final job = _ThumbJob(
        cacheKey: cacheKey,
        task: () => _resolveAsyncThumbnail(
          cacheKey: cacheKey,
          remote: remote,
          remoteType: resolvedType,
          canonicalPath: canonicalPath,
          currentPath: currentPath,
          item: item,
          kind: kind,
          mode: mode,
          maxSize: maxSize,
        ),
      );
      job.subscribers.add(completer);
      _jobsByKey[cacheKey] = job;
      _pendingQueue.add(job);
      _pumpQueue();
    }

    void cancel() {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
      final job = _jobsByKey[cacheKey];
      if (job == null) return;
      job.subscribers.remove(completer);
      if (job.subscribers.isEmpty && !job.started) {
        _pendingQueue.remove(job);
        _jobsByKey.remove(cacheKey);
      }
    }

    return ThumbnailHandle(future: completer.future, cancel: cancel);
  }

  void _pumpQueue() {
    if (_disposed) return;
    while (_activeJobs < maxConcurrent && _pendingQueue.isNotEmpty) {
      final job = _pendingQueue.removeAt(0);
      if (job.subscribers.isEmpty) {
        _jobsByKey.remove(job.cacheKey);
        continue;
      }
      job.started = true;
      _activeJobs++;
      unawaited(_runJob(job));
    }
  }

  Future<void> _runJob(_ThumbJob job) async {
    ThumbnailPayload? result;
    try {
      result = await job.task();
    } catch (_) {
      result = null;
    } finally {
      _activeJobs--;
      _jobsByKey.remove(job.cacheKey);
      for (final sub in List<Completer<ThumbnailPayload?>>.from(
        job.subscribers,
      )) {
        if (!sub.isCompleted) {
          sub.complete(result);
        }
      }
      job.subscribers.clear();
      _pumpQueue();
    }
  }

  Future<ThumbnailPayload?> _resolveAsyncThumbnail({
    required String cacheKey,
    required String remote,
    required String? remoteType,
    required String canonicalPath,
    required String? currentPath,
    required CloudItem item,
    required ThumbnailFileKind kind,
    required ThumbnailMode mode,
    required int maxSize,
  }) async {
    if (_disposed || remoteType == 'crypt') return null;

    // Step A: Local disk PDF rendering (0 network bytes).
    if (remoteType == 'local') {
      if (kind != ThumbnailFileKind.pdf) {
        _putNegative(cacheKey, remote, _negativeUnsupportedTtl);
        return null;
      }
      final diskHit = await _readFromDiskCache(remote, cacheKey, kind);
      if (diskHit != null) {
        _putInMemory(cacheKey, remote, diskHit);
        return diskHit;
      }
      final localPath = fileOpenerService.resolveLocalFilePath(
        remote: remote,
        item: item,
        currentPath: currentPath,
      );
      if (localPath == null) {
        _putNegative(cacheKey, remote, _negativeUnsupportedTtl);
        return null;
      }
      final pdfBytes = await _renderLocalPdf(localPath, maxSize);
      if (pdfBytes != null && pdfBytes.isNotEmpty) {
        final payload = ThumbnailPayload(
          bytes: pdfBytes,
          kind: kind,
          source: 'local_pdf',
        );
        _putInMemory(cacheKey, remote, payload);
        unawaited(_writeToDiskCache(remote, cacheKey, pdfBytes));
        return payload;
      }
      _putNegative(cacheKey, remote, _negativeUnsupportedTtl);
      return null;
    }

    // Steps B & C: Check Bounded Disk Thumbnail Cache and Already-Cached Regular
    // Preview concurrently (0 network bytes — works even on mobile data!).
    final (diskHit, cachedPreview) = await (
      _readFromDiskCache(remote, cacheKey, kind),
      fileOpenerService.findCachedRegularPreview(
        remote: remote,
        item: item,
        fullSrcPath: canonicalPath,
      ),
    ).wait;
    if (diskHit != null) {
      _putInMemory(cacheKey, remote, diskHit);
      return diskHit;
    }

    if (cachedPreview != null) {
      if (isFlutterDecodableLocalImage(item)) {
        final payload = ThumbnailPayload(
          localFilePath: cachedPreview.path,
          kind: kind,
          source: 'preview_cache',
        );
        _putInMemory(cacheKey, remote, payload);
        return payload;
      }
      if (kind == ThumbnailFileKind.pdf) {
        final pdfBytes = await _renderLocalPdf(cachedPreview.path, maxSize);
        if (pdfBytes != null && pdfBytes.isNotEmpty) {
          final payload = ThumbnailPayload(
            bytes: pdfBytes,
            kind: kind,
            source: 'preview_cache_pdf',
          );
          _putInMemory(cacheKey, remote, payload);
          unawaited(_writeToDiskCache(remote, cacheKey, pdfBytes));
          return payload;
        }
      }
    }

    // Step D: Provider eligibility pre-check (avoids unnecessary FFI calls).
    if (!canFetchRemoteThumbnail(
      remoteType: remoteType,
      item: item,
      kind: kind,
    )) {
      _putNegative(cacheKey, remote, _negativeUnsupportedTtl);
      return null;
    }

    // Step E: Metered / mobile-data gate for remote cloud fetches.
    if (mode == ThumbnailMode.wifiAndLocal) {
      final metered = await isMeteredNetwork();
      if (metered) {
        // Do NOT negatively cache: switching back to Wi-Fi should immediately load thumbnails.
        return null;
      }
    }

    // Step F: Zero-full-download Go FFI thumbnail fetch (Priority 3 - lowest).
    try {
      final apiRemote = SharedRemoteKey.baseRemote(remote);
      String? effectiveFileId = item.id;
      final remoteDriveId = item.remoteDriveId?.trim() ?? '';
      if (remoteDriveId.isNotEmpty &&
          effectiveFileId != null &&
          effectiveFileId.isNotEmpty &&
          !effectiveFileId.contains('#')) {
        effectiveFileId = '$remoteDriveId#$effectiveFileId';
      }
      final fetched = await rcloneService.getThumbnail(
        remote: apiRemote,
        filePath: canonicalPath,
        fileId: effectiveFileId,
        maxSize: maxSize,
      );
      if (fetched.hasBytes) {
        final payload = ThumbnailPayload(
          bytes: fetched.bytes,
          kind: kind,
          source: fetched.source,
        );
        _putInMemory(cacheKey, remote, payload);
        unawaited(_writeToDiskCache(remote, cacheKey, fetched.bytes!));
        return payload;
      }
      _putNegative(cacheKey, remote, _negativeUnsupportedTtl);
      return null;
    } catch (_) {
      _putNegative(cacheKey, remote, _negativeTransientTtl);
      return null;
    }
  }

  /// Checks whether the device is currently on a metered (e.g. cellular) connection.
  Future<bool> isMeteredNetwork() async {
    final now = _clock();
    if (_cachedMeteredValue != null &&
        _cachedMeteredAt != null &&
        now.difference(_cachedMeteredAt!) < _meteredCacheTtl) {
      return _cachedMeteredValue!;
    }

    bool metered = false;
    if (isMeteredNetworkOverride != null) {
      try {
        metered = await isMeteredNetworkOverride!();
      } catch (_) {
        metered = false;
      }
    } else if (Platform.isAndroid) {
      try {
        metered =
            await _platformChannel.invokeMethod<bool>('isMeteredNetwork') ??
                false;
      } catch (_) {
        metered = false;
      }
    }

    _cachedMeteredValue = metered;
    _cachedMeteredAt = now;
    return metered;
  }

  Future<Uint8List?> _renderLocalPdf(String pdfPath, int maxSize) async {
    if (renderLocalPdfOverride != null) {
      try {
        return await renderLocalPdfOverride!(pdfPath, maxSize);
      } catch (_) {
        return null;
      }
    }
    if (Platform.isAndroid) {
      File? stagedFile;
      try {
        final src = File(pdfPath);
        if (!await src.exists()) return null;
        final length = await src.length();
        if (length <= 0 || length > _maxLocalPdfRenderBytes) return null;
        final stageDir = Directory(
          p.join(Directory.systemTemp.path, 'uc_pdf_render'),
        );
        if (!stageDir.existsSync()) {
          await stageDir.create(recursive: true);
        }
        final stageName =
            'pdf_${DateTime.now().microsecondsSinceEpoch}_${_pdfRenderSeq++}.pdf';
        stagedFile = await src.copy(p.join(stageDir.path, stageName));
        return await _platformChannel.invokeMethod<Uint8List>(
          'renderPdfThumbnail',
          {'fileName': stageName, 'maxDimension': maxSize},
        );
      } catch (_) {
        return null;
      } finally {
        if (stagedFile != null) {
          try {
            if (await stagedFile.exists()) {
              await stagedFile.delete();
            }
          } catch (_) {}
        }
      }
    }
    if (Platform.isLinux) {
      return _renderLinuxPdfThumbnail(pdfPath, maxSize);
    }
    return null;
  }

  Future<String> _detectLinuxPdfTool() async {
    if (_linuxPdfToolChecked) return _linuxPdfTool ?? '';
    _linuxPdfToolChecked = true;
    for (final tool in const ['pdftoppm', 'gs']) {
      if (await _commandExistsOnPath(tool)) {
        _linuxPdfTool = tool;
        return tool;
      }
    }
    _linuxPdfTool = '';
    return '';
  }

  static Future<bool> _commandExistsOnPath(String command) async {
    final pathEnv = Platform.environment['PATH'] ?? '';
    if (pathEnv.isEmpty) return false;
    for (final dir in pathEnv.split(':')) {
      if (dir.isEmpty) continue;
      if (await File(p.join(dir, command)).exists()) {
        return true;
      }
    }
    return false;
  }

  Future<Uint8List?> _renderLinuxPdfThumbnail(
    String pdfPath,
    int maxSize,
  ) async {
    final safePdfPath = p.canonicalize(pdfPath);
    if (!safePdfPath.startsWith('/') || !await File(safePdfPath).exists()) {
      return null;
    }
    final tool = await _detectLinuxPdfTool();
    if (tool.isEmpty) return null;

    final root = await _getThumbnailCacheRoot();
    final tmpDir = Directory(p.join(root.path, '.pdf_tmp'));
    if (!await tmpDir.exists()) {
      await tmpDir.create(recursive: true);
      if (Platform.isLinux || Platform.isMacOS || Platform.isAndroid) {
        try {
          await Process.run('chmod', ['700', root.path])
              .timeout(const Duration(seconds: 2));
          await Process.run('chmod', ['700', tmpDir.path])
              .timeout(const Duration(seconds: 2));
        } catch (_) {}
      }
    }

    final stamp = '${DateTime.now().microsecondsSinceEpoch}_${++_tmpCounter}';
    final baseTemp = p.join(tmpDir.path, 'pdf_thumb_$stamp');
    final outFile = File('$baseTemp.jpg');

    Process? proc;
    try {
      if (tool == 'pdftoppm') {
        proc = await Process.start(
          'pdftoppm',
          [
            '-jpeg',
            '-f',
            '1',
            '-l',
            '1',
            '-scale-to',
            '$maxSize',
            '-singlefile',
            '--',
            safePdfPath,
            baseTemp,
          ],
        );
      } else {
        proc = await Process.start(
          'gs',
          [
            '-dNOPAUSE',
            '-dBATCH',
            '-dSAFER',
            '-sDEVICE=jpeg',
            '-dJPEGQ=82',
            '-dFirstPage=1',
            '-dLastPage=1',
            '-r72',
            '-dPDFFitPage',
            '-g${maxSize}x$maxSize',
            '-sOutputFile=${outFile.path}',
            '-f',
            safePdfPath,
          ],
        );
      }
      unawaited(proc.stdout.drain<void>().catchError((_) {}));
      unawaited(proc.stderr.drain<void>().catchError((_) {}));

      final exitCode = await proc.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          proc?.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
      if (exitCode != 0 || !await outFile.exists()) {
        return null;
      }
      final bytes = await outFile.readAsBytes();
      if (bytes.isEmpty || bytes.length > 512 * 1024) {
        return null;
      }
      return bytes;
    } catch (_) {
      try {
        proc?.kill(ProcessSignal.sigkill);
      } catch (_) {}
      return null;
    } finally {
      try {
        if (await outFile.exists()) {
          await outFile.delete();
        }
      } catch (_) {}
    }
  }

  ThumbnailPayload? _getFromMemory(String key) {
    final entry = _memoryCache.remove(key);
    if (entry == null) return null;
    _memoryCache[key] = entry; // Touch to MRU position.
    return entry.payload;
  }

  void _putInMemory(String key, String remote, ThumbnailPayload payload) {
    final existing = _memoryCache.remove(key);
    if (existing != null) {
      _currentMemoryBytes -= existing.approxBytes;
    }

    final approxBytes = payload.bytes?.length ?? 256;
    _memoryCache[key] = _MemoryThumbEntry(
      payload: payload,
      remote: remote.trim(),
      approxBytes: approxBytes,
    );
    _currentMemoryBytes += approxBytes;

    while (_memoryCache.length > maxMemoryEntries ||
        (_currentMemoryBytes > maxMemoryBytes && _memoryCache.length > 1)) {
      final oldestKey = _memoryCache.keys.first;
      final removed = _memoryCache.remove(oldestKey);
      if (removed != null) {
        _currentMemoryBytes -= removed.approxBytes;
      }
    }
  }

  bool _isNegativelyCached(String key) {
    final entry = _negativeCache[key];
    if (entry == null) return false;
    if (_clock().isAfter(entry.expiresAt)) {
      _negativeCache.remove(key);
      return false;
    }
    return true;
  }

  void _putNegative(String key, String remote, Duration ttl) {
    _negativeCache.remove(key);
    _negativeCache[key] = _NegativeEntry(
      remote: remote.trim(),
      expiresAt: _clock().add(ttl),
    );
    while (_negativeCache.length > _maxNegativeEntries) {
      _negativeCache.remove(_negativeCache.keys.first);
    }
  }

  String _sanitizedRemoteFolder(String remote) {
    final trimmed = remote.trim();
    if (trimmed.isEmpty) return '_local';
    return trimmed.replaceAll(_unsafeRemoteCharRegex, '_');
  }

  Future<Directory> _getThumbnailCacheRoot() async {
    final baseDir = await _getCacheBaseDir();
    return Directory(
      p.join(baseDir.path, FileOpenerService.thumbnailCacheFolderName),
    );
  }

  Future<ThumbnailPayload?> _readFromDiskCache(
    String remote,
    String cacheKey,
    ThumbnailFileKind kind,
  ) async {
    try {
      final root = await _getThumbnailCacheRoot();
      final remoteDir = p.join(root.path, _sanitizedRemoteFolder(remote));
      final file = File(p.join(remoteDir, '${cacheKey.substring(0, 32)}.thumb'));
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > 512 * 1024) return null;
      // Touch mtime best-effort for accurate LRU eviction.
      unawaited(file.setLastModified(_clock()).catchError((_) => file));
      return ThumbnailPayload(
        bytes: bytes,
        kind: kind,
        source: 'disk_cache',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeToDiskCache(
    String remote,
    String cacheKey,
    Uint8List bytes,
  ) async {
    if (_disposed || bytes.isEmpty || bytes.length > 512 * 1024) return;
    try {
      final root = await _getThumbnailCacheRoot();
      if (!await root.exists()) {
        await root.create(recursive: true);
        if (Platform.isLinux || Platform.isMacOS || Platform.isAndroid) {
          unawaited(
            Process.run('chmod', ['700', root.path])
                .timeout(const Duration(seconds: 2))
                .catchError(
                  (_) => ProcessResult(0, 0, '', ''),
                ),
          );
        }
      }
      final remoteDir =
          Directory(p.join(root.path, _sanitizedRemoteFolder(remote)));
      if (!await remoteDir.exists()) {
        await remoteDir.create(recursive: true);
      }
      final targetPath =
          p.join(remoteDir.path, '${cacheKey.substring(0, 32)}.thumb');
      final tmpFile = File('$targetPath.tmp_${++_tmpCounter}');
      await tmpFile.writeAsBytes(bytes);
      await tmpFile.rename(targetPath);

      _diskWriteCounter++;
      if (_diskWriteCounter % 25 == 0) {
        unawaited(_pruneDiskCacheIfNeeded());
      }
    } catch (_) {}
  }

  Future<void> _pruneDiskCacheIfNeeded() async {
    if (_isPruningDiskCache || _disposed) return;
    _isPruningDiskCache = true;
    try {
      final root = await _getThumbnailCacheRoot();
      if (!await root.exists()) return;
      final entries = <({File file, int size, DateTime modified})>[];
      var totalBytes = 0;
      await for (final entity
          in root.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            final stat = await entity.stat();
            entries.add((
              file: entity,
              size: stat.size,
              modified: stat.modified,
            ));
            totalBytes += stat.size;
          } catch (_) {}
        }
      }
      if (totalBytes <= maxDiskBytes) return;
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in entries) {
        if (totalBytes <= maxDiskBytes) break;
        try {
          await entry.file.delete();
          totalBytes -= entry.size;
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      _isPruningDiskCache = false;
    }
  }

  /// Cancels pending unstarted jobs and clears in-memory RAM & negative caches.
  void clearMemoryCache() {
    for (final job in List<_ThumbJob>.from(_pendingQueue)) {
      _jobsByKey.remove(job.cacheKey);
      for (final sub in job.subscribers) {
        if (!sub.isCompleted) {
          sub.complete(null);
        }
      }
      job.subscribers.clear();
    }
    _pendingQueue.clear();
    _memoryCache.clear();
    _currentMemoryBytes = 0;
    _negativeCache.clear();
    _cachedMeteredValue = null;
    _cachedMeteredAt = null;
  }

  /// Removes all cached RAM and disk thumbnails belonging to [remote]
  /// (and its virtual `__uc_shared__:` companion if present).
  Future<void> invalidateRemote(String remote) async {
    final target = remote.trim();
    final sharedTarget = SharedRemoteKey.forRemote(target);
    bool matchesTarget(String r) => r == target || r == sharedTarget;

    final memKeys = _memoryCache.entries
        .where((e) => matchesTarget(e.value.remote))
        .map((e) => e.key)
        .toList();
    for (final k in memKeys) {
      final removed = _memoryCache.remove(k);
      if (removed != null) {
        _currentMemoryBytes -= removed.approxBytes;
      }
    }
    final negKeys = _negativeCache.entries
        .where((e) => matchesTarget(e.value.remote))
        .map((e) => e.key)
        .toList();
    for (final k in negKeys) {
      _negativeCache.remove(k);
    }

    try {
      final root = await _getThumbnailCacheRoot();
      for (final folderRemote in {target, sharedTarget}) {
        final remoteDir =
            Directory(p.join(root.path, _sanitizedRemoteFolder(folderRemote)));
        if (await remoteDir.exists()) {
          await remoteDir.delete(recursive: true);
        }
      }
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    clearMemoryCache();
  }
}
