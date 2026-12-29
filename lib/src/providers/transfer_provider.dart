import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../l10n/l10n_extension.dart';
import '../models/cloud_error.dart';
import '../models/cloud_models.dart';
import '../models/device_mount.dart';
import '../models/shared_models.dart';
import '../models/transfer_models.dart';
import '../services/background_service.dart';
import '../services/directory_cache_service.dart';
import '../services/file_opener_service.dart';
import '../services/local_cloud_doc_service.dart';
import '../services/notification_service.dart';
import '../services/rclone_service.dart';
import '../services/tray_service.dart';
import 'cloud_accounts_provider.dart';
import 'device_mounts_provider.dart';
import 'file_explorer_provider.dart';
import 'settings_provider.dart';

class _ActiveTransferMetrics {
  const _ActiveTransferMetrics({
    required this.activeTransfers,
    required this.totalSpeed,
    required this.averageProgress,
  });

  final List<TransferJob> activeTransfers;
  final double totalSpeed;
  final double averageProgress;
}

class TransferState {
  const TransferState({
    this.transfers = const [],
    this.isPolling = false,
  });

  final List<TransferJob> transfers;
  final bool isPolling;

  static final Expando<_ActiveTransferMetrics> _metricsCache =
      Expando<_ActiveTransferMetrics>('TransferState.metrics');

  _ActiveTransferMetrics get _metrics {
    final cached = _metricsCache[this];
    if (cached != null) return cached;

    final active = <TransferJob>[];
    var speedSum = 0.0;
    var pctSum = 0;
    for (final t in transfers) {
      if (t.isActive) {
        active.add(t);
        speedSum += t.speed;
        pctSum += t.percentage;
      }
    }
    final computed = _ActiveTransferMetrics(
      activeTransfers: List<TransferJob>.unmodifiable(active),
      totalSpeed: speedSum,
      averageProgress: active.isEmpty ? 0.0 : pctSum / (active.length * 100),
    );
    _metricsCache[this] = computed;
    return computed;
  }

  TransferState copyWith({
    List<TransferJob>? transfers,
    bool? isPolling,
  }) {
    return TransferState(
      transfers: transfers ?? this.transfers,
      isPolling: isPolling ?? this.isPolling,
    );
  }

  List<TransferJob> get activeTransfers => _metrics.activeTransfers;

  int get activeCount => _metrics.activeTransfers.length;

  double get totalSpeed => _metrics.totalSpeed;

  String get formattedTotalSpeed {
    final speed = totalSpeed;
    if (speed <= 0) return '0 B/s';
    if (speed < 1024) return '${speed.toStringAsFixed(0)} B/s';
    if (speed < 1024 * 1024) {
      return '${(speed / 1024).toStringAsFixed(1)} KB/s';
    }
    if (speed < 1024 * 1024 * 1024) {
      return '${(speed / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(speed / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB/s';
  }

  double get averageProgress => _metrics.averageProgress;
}

class _PendingTransferSpec {
  _PendingTransferSpec({
    required this.pendingId,
    required this.srcRemote,
    required this.srcPath,
    required this.dstRemote,
    required this.dstPath,
    required this.isMove,
    this.sharedRequest,
  });

  final String pendingId;
  final String srcRemote;
  final String srcPath;
  final String dstRemote;
  final String dstPath;
  final bool isMove;
  final SharedTransferRequest? sharedRequest;

  TransferJob toQueuedJob() => TransferJob(
        id: pendingId,
        srcRemote: srcRemote,
        srcPath: srcPath,
        dstRemote: dstRemote,
        dstPath: dstPath,
        isMove: isMove,
      );
}

class _TransferRefreshTarget {
  const _TransferRefreshTarget({
    required this.remote,
    required this.dirPath,
    this.matchAncestors = true,
    this.matchDescendants = false,
  });

  final String remote;
  final String dirPath;
  final bool matchAncestors;
  final bool matchDescendants;
}

final transferProvider =
    NotifierProvider<TransferNotifier, TransferState>(TransferNotifier.new);

class TransferNotifier extends Notifier<TransferState> {
  TransferNotifier({
    this.refreshDebounceDuration = const Duration(milliseconds: 350),
  });

  static const String _pendingPrefix = 'pending_';

  final Duration refreshDebounceDuration;

  Timer? _pollingTimer;
  Timer? _refreshDebounceTimer;
  bool _isPollingInFlight = false;
  bool _isDrainingPending = false;
  int _pendingSeq = 0;
  final Map<String, TransferStatus> _lastKnownStatuses = {};
  final Set<String> _handledCompletedJobIds = {};
  final List<TransferJob> _completedInBatch = [];
  final Queue<_PendingTransferSpec> _pendingQueue = Queue();
  final Map<String, _TransferRefreshTarget> _pendingRefreshTargets = {};
  final Set<String> _pendingQuotaRemotes = {};
  bool _pendingLocalQuotaRefresh = false;

  @override
  TransferState build() {
    _lastKnownStatuses.clear();
    _handledCompletedJobIds.clear();
    _completedInBatch.clear();
    _pendingQueue.clear();
    _pendingRefreshTargets.clear();
    _pendingQuotaRemotes.clear();
    _pendingLocalQuotaRefresh = false;
    _refreshDebounceTimer?.cancel();
    _refreshDebounceTimer = null;
    _isPollingInFlight = false;
    _isDrainingPending = false;
    ref.onDispose(() {
      _pollingTimer?.cancel();
      _pollingTimer = null;
      _refreshDebounceTimer?.cancel();
      _refreshDebounceTimer = null;
      _pendingQueue.clear();
      _pendingRefreshTargets.clear();
      _pendingQuotaRemotes.clear();
      _pendingLocalQuotaRefresh = false;
      _handledCompletedJobIds.clear();
    });
    // Initial fetch of existing transfers
    Future.microtask(loadTransfers);
    return const TransferState();
  }

  RcloneService get _rclone => ref.read(rcloneServiceProvider);

  int get _maxConcurrentTransfers {
    try {
      return ref.read(settingsProvider).maxConcurrentTransfers.clamp(1, 16);
    } catch (_) {
      return 4;
    }
  }

  int _activeBackendCount(List<TransferJob> jobs) {
    var count = 0;
    for (final j in jobs) {
      if (!j.id.startsWith(_pendingPrefix) && j.isActive) {
        count++;
      }
    }
    return count;
  }

  List<TransferJob> _mergeWithPending(List<TransferJob> backendJobs) {
    if (_pendingQueue.isEmpty) return backendJobs;
    return [
      ..._pendingQueue.map((spec) => spec.toQueuedJob()),
      ...backendJobs,
    ];
  }

  Future<void> _drainPendingQueue(List<TransferJob> currentBackendJobs) async {
    if (_isDrainingPending || _pendingQueue.isEmpty || !ref.mounted) return;
    _isDrainingPending = true;
    try {
      final maxConc = _maxConcurrentTransfers;
      var activeCount = _activeBackendCount(currentBackendJobs);
      final updatedBackend = List<TransferJob>.from(currentBackendJobs);

      while (activeCount < maxConc && _pendingQueue.isNotEmpty && ref.mounted) {
        final spec = _pendingQueue.removeFirst();
        try {
          final job = spec.sharedRequest != null
              ? await _rclone.startSharedTransfer(spec.sharedRequest!)
              : await _rclone.startTransfer(
                  srcRemote: spec.srcRemote,
                  srcPath: spec.srcPath,
                  dstRemote: spec.dstRemote,
                  dstPath: spec.dstPath,
                  isMove: spec.isMove,
                );
          if (!ref.mounted) return;
          _lastKnownStatuses[job.id] = job.status;
          updatedBackend.insert(0, job);
          if (job.status == TransferStatus.completed) {
            _handleJobCompleted(job);
          } else if (job.isActive) {
            activeCount++;
          }
        } catch (e) {
          if (!ref.mounted) return;
          updatedBackend.insert(
            0,
            TransferJob(
              id: spec.pendingId,
              srcRemote: spec.srcRemote,
              srcPath: spec.srcPath,
              dstRemote: spec.dstRemote,
              dstPath: spec.dstPath,
              isMove: spec.isMove,
              status: TransferStatus.failed,
              error: e.toString(),
            ),
          );
        }
      }

      if (ref.mounted) {
        state = state.copyWith(transfers: _mergeWithPending(updatedBackend));
      }
    } finally {
      _isDrainingPending = false;
    }
  }

  Future<void> loadTransfers() async {
    if (!ref.mounted) return;
    try {
      final jobs = (await _rclone.getAllTransfers())
          .where((job) => !job.id.startsWith('sync_'))
          .toList();
      if (!ref.mounted) return;
      _recordTransitions(jobs);
      state = state.copyWith(transfers: _mergeWithPending(jobs));
      await _drainPendingQueue(jobs);
      if (!ref.mounted) return;
      _checkPollingStatus();
    } catch (_) {
      // Ignored or handled in UI
    }
  }

  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    try {
      unawaited(
        ref.read(appNotificationServiceProvider).requestPermissionsIfNeeded(),
      );
    } catch (_) {}

    final maxConc = _maxConcurrentTransfers;
    final currentActive = _activeBackendCount(state.transfers);

    // Enforce maxConcurrentTransfers by queueing excess transfers in Dart
    // until a Go slot frees up.
    if (currentActive >= maxConc || _pendingQueue.isNotEmpty) {
      final spec = _PendingTransferSpec(
        pendingId: '$_pendingPrefix${++_pendingSeq}',
        srcRemote: srcRemote,
        srcPath: srcPath,
        dstRemote: dstRemote,
        dstPath: dstPath,
        isMove: isMove,
      );
      _pendingQueue.addLast(spec);
      final queuedJob = spec.toQueuedJob();
      state = state.copyWith(
        transfers: [queuedJob, ...state.transfers],
      );
      _startPolling();
      return queuedJob;
    }

    final job = await _rclone.startTransfer(
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
    );
    if (!ref.mounted) return job;

    _lastKnownStatuses[job.id] = job.status;
    state = state.copyWith(
      transfers: [job, ...state.transfers.where((t) => t.id != job.id)],
    );

    if (job.status == TransferStatus.completed) {
      _handleJobCompleted(job);
    }

    _checkPollingStatus();
    return job;
  }

  Future<void> cancelTransfer(String jobId) async {
    if (jobId.startsWith(_pendingPrefix)) {
      _pendingQueue.removeWhere((spec) => spec.pendingId == jobId);
      final updated = state.transfers
          .map(
            (t) => t.id == jobId
                ? t.copyWith(status: TransferStatus.cancelled)
                : t,
          )
          .toList();
      state = state.copyWith(transfers: updated);
      _checkPollingStatus();
      return;
    }
    await _rclone.cancelTransfer(jobId);
    await loadTransfers();
  }

  Future<void> clearCompleted() async {
    await _rclone.clearCompletedTransfers();
    _lastKnownStatuses.removeWhere(
      (_, status) =>
          status == TransferStatus.completed ||
          status == TransferStatus.failed ||
          status == TransferStatus.cancelled,
    );
    _handledCompletedJobIds
        .removeWhere((id) => !_lastKnownStatuses.containsKey(id));
    await loadTransfers();
  }

  /// Retries a previously failed or stopped transfer job using its original parameters.
  Future<TransferJob?> retryTransfer(String jobId) async {
    final existing = state.transfers.where((t) => t.id == jobId).firstOrNull;
    if (existing == null) return null;

    return startTransfer(
      srcRemote: existing.srcRemote,
      srcPath: existing.srcPath,
      dstRemote: existing.dstRemote,
      dstPath: existing.dstPath,
      isMove: existing.isMove,
    );
  }

  /// Uploads a single local file to [dstRemote]:[dstPath], preserving its filename.
  Future<TransferJob> uploadFile({
    required File file,
    required String dstRemote,
    required String dstPath,
  }) async {
    final fileName = p.basename(file.path);
    final targetDstPath = dstPath.isEmpty ? fileName : '$dstPath/$fileName';
    return startTransfer(
      srcRemote: '',
      srcPath: file.path,
      dstRemote: dstRemote,
      dstPath: targetDstPath,
    );
  }

  /// Uploads multiple local files to [dstRemote]:[dstPath], preserving their filenames.
  Future<List<TransferJob>> uploadFiles({
    required List<File> files,
    required String dstRemote,
    required String dstPath,
  }) async {
    final launchedJobs = <TransferJob>[];
    for (final file in files) {
      if (!ref.mounted) break;
      final job = await uploadFile(
        file: file,
        dstRemote: dstRemote,
        dstPath: dstPath,
      );
      launchedJobs.add(job);
    }
    return launchedJobs;
  }

  /// Opens the native file picker to select one or more local files and upload them to [dstRemote]:[dstPath].
  Future<List<TransferJob>> pickAndUploadFiles({
    required String dstRemote,
    required String dstPath,
    String dialogTitle = 'Select files to upload to Cloud',
  }) async {
    final result = await FilePicker.pickFiles(
      dialogTitle: dialogTitle,
    );

    if (result.isEmpty) {
      return [];
    }

    final files = <File>[];
    for (final file in result) {
      final localPath = file.path;
      if (localPath != null && localPath.isNotEmpty) {
        files.add(File(localPath));
      }
    }

    return uploadFiles(
      files: files,
      dstRemote: dstRemote,
      dstPath: dstPath,
    );
  }

  /// Uploads all files in a local directory recursively to [dstRemote]:[dstPath],
  /// preserving the directory tree structure under a root folder named after the local folder.
  Future<List<TransferJob>> uploadDirectory({
    required Directory directory,
    required String dstRemote,
    required String dstPath,
  }) async {
    if (!await directory.exists()) {
      throw FileSystemException('Directory does not exist', directory.path);
    }

    final rootDirName = p.basename(directory.path);
    final cloudRoot = dstPath.isEmpty ? rootDirName : '$dstPath/$rootDirName';

    // Ensure the root remote directory exists (covers empty directories)
    var createdRootDir = false;
    try {
      await _rclone.makeDir(remote: dstRemote, dirPath: cloudRoot);
      createdRootDir = true;
    } catch (_) {
      // Ignored if cloud backend handles directories implicitly
    }

    final launchedJobs = <TransferJob>[];
    await for (final entity
        in directory.list(recursive: true, followLinks: false)) {
      if (!ref.mounted) break;
      if (entity is File) {
        final relativePath = p.relative(entity.path, from: directory.path);
        final normalizedRelPath = p.split(relativePath).join('/');
        final targetDstPath = '$cloudRoot/$normalizedRelPath';

        final job = await startTransfer(
          srcRemote: '',
          srcPath: entity.path,
          dstRemote: dstRemote,
          dstPath: targetDstPath,
        );
        launchedJobs.add(job);
      } else if (entity is Directory) {
        final relativePath = p.relative(entity.path, from: directory.path);
        final normalizedRelPath = p.split(relativePath).join('/');
        final subDirDstPath = '$cloudRoot/$normalizedRelPath';
        try {
          await _rclone.makeDir(remote: dstRemote, dirPath: subDirDstPath);
        } catch (_) {}
      }
    }

    if (createdRootDir && ref.mounted) {
      final cleanDstDir = DirectoryCacheService.normalizePath(dstPath);
      try {
        final cache = ref.read(directoryCacheServiceProvider);
        _invalidateDirectoryAndAncestors(cache, dstRemote, cleanDstDir);
      } catch (_) {}
      if (launchedJobs.isEmpty) {
        _addPendingRefreshTarget(
          remote: dstRemote,
          dirPath: cleanDstDir,
        );
        _scheduleAffectedPaneRefresh();
      }
    }

    return launchedJobs;
  }

  /// Opens the native directory picker to select a local folder and upload it recursively to [dstRemote]:[dstPath].
  Future<List<TransferJob>> pickAndUploadFolder({
    required String dstRemote,
    required String dstPath,
    String dialogTitle = 'Select folder to upload to Cloud',
  }) async {
    // Directory() and rclone require a filesystem path rather than an Android SAF content:// URI.
    // ignore: deprecated_member_use
    final selectedDir = await FilePicker.getDirectoryPath(
      dialogTitle: dialogTitle,
    );

    if (selectedDir == null || selectedDir.trim().isEmpty) {
      return [];
    }

    return uploadDirectory(
      directory: Directory(selectedDir.trim()),
      dstRemote: dstRemote,
      dstPath: dstPath,
    );
  }

  Future<Directory> _resolveDownloadDirectory(String? customTargetDir) async {
    final customPath =
        customTargetDir ?? ref.read(settingsProvider).customDownloadPath;
    Directory targetDir;
    if (customPath != null && customPath.trim().isNotEmpty) {
      targetDir = Directory(customPath.trim());
    } else {
      Directory? sysDir;
      try {
        sysDir = await getDownloadsDirectory();
      } catch (_) {
        sysDir = null;
      }
      try {
        targetDir = sysDir ?? await getApplicationDocumentsDirectory();
      } catch (_) {
        targetDir = Directory.systemTemp;
      }
    }
    await targetDir.create(recursive: true);
    return targetDir;
  }

  /// Starts a streaming transfer for a Shared with me item and registers it
  /// in the live transfer bar / notification watcher.
  Future<TransferJob> startSharedTransfer(SharedTransferRequest request) async {
    try {
      unawaited(
        ref.read(appNotificationServiceProvider).requestPermissionsIfNeeded(),
      );
    } catch (_) {}

    final maxConc = _maxConcurrentTransfers;
    final currentActive = _activeBackendCount(state.transfers);
    if (currentActive >= maxConc || _pendingQueue.isNotEmpty) {
      final spec = _PendingTransferSpec(
        pendingId: '$_pendingPrefix${++_pendingSeq}',
        srcRemote: SharedRemoteKey.forRemote(request.remote),
        srcPath: (request.itemPath != null && request.itemPath!.isNotEmpty)
            ? request.itemPath!
            : request.itemName,
        dstRemote: request.dstRemote,
        dstPath: request.dstPath,
        isMove: false,
        sharedRequest: request,
      );
      _pendingQueue.addLast(spec);
      final queuedJob = spec.toQueuedJob();
      state = state.copyWith(
        transfers: [queuedJob, ...state.transfers],
      );
      _startPolling();
      return queuedJob;
    }

    final job = await _rclone.startSharedTransfer(request);
    if (!ref.mounted) return job;

    _lastKnownStatuses[job.id] = job.status;
    state = state.copyWith(
      transfers: [job, ...state.transfers.where((t) => t.id != job.id)],
    );

    if (job.status == TransferStatus.completed) {
      _handleJobCompleted(job);
    }

    _checkPollingStatus();
    return job;
  }

  /// Downloads (or exports, for native Google Docs) a [SharedItem] into the user's
  /// downloads directory with live Transfer Bar progress tracking.
  Future<TransferJob> downloadSharedItem(
    SharedItem item, {
    String? customTargetDir,
  }) async {
    final targetDir = await _resolveDownloadDirectory(customTargetDir);
    final fileName = sanitizeLocalFileName(
      item.effectiveDownloadName,
      fallback: 'shared_file',
    );
    final localDestination = p.normalize(p.join(targetDir.path, fileName));
    if (!p.isWithin(targetDir.path, localDestination)) {
      throw ArgumentError(
        'Invalid destination filename derived from: ${item.name}',
      );
    }

    final job = await startSharedTransfer(
      SharedTransferRequest.fromSharedItem(
        item: item,
        dstRemote: '',
        dstPath: localDestination,
      ),
    );

    _recordDownloadedWebDocProvenance(
      localPath: localDestination,
      remote: item.virtualRemote,
      remoteTypeOverride: item.remoteType,
      remotePath: item.effectiveStoragePath,
      itemName: item.effectiveDownloadName,
      fileId: item.id,
      remoteDriveId: item.remoteDriveId,
      mimeType: item.mimeType,
      webUrl: item.webUrl,
    );

    return job;
  }

  /// Streams a [SharedItem] directly into one of the user's own connected clouds.
  Future<TransferJob> copySharedItemToCloud({
    required SharedItem item,
    required String dstRemote,
    String dstPath = '',
  }) async {
    final cleanDir = dstPath.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final fileName = sanitizeLocalFileName(
      item.effectiveDownloadName,
      fallback: 'shared_file',
    );
    final fullDstPath = cleanDir.isEmpty ? fileName : '$cleanDir/$fileName';

    return startSharedTransfer(
      SharedTransferRequest.fromSharedItem(
        item: item,
        dstRemote: dstRemote.trim(),
        dstPath: fullDstPath,
      ),
    );
  }

  /// Downloads a cloud file to the local system downloads or documents directory (or user-defined custom directory).
  Future<TransferJob> downloadFile({
    required String srcRemote,
    required String srcPath,
    String? customTargetDir,
    String? fileId,
    String? remoteDriveId,
    String? mimeType,
    String? webUrl,
  }) async {
    final targetDir = await _resolveDownloadDirectory(customTargetDir);

    final fileName =
        sanitizeLocalFileName(srcPath, fallback: 'downloaded_file');
    final localDestination = p.normalize(p.join(targetDir.path, fileName));
    if (!p.isWithin(targetDir.path, localDestination)) {
      throw ArgumentError('Invalid destination filename derived from: $srcPath');
    }

    final job = await startTransfer(
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: '',
      dstPath: localDestination,
    );

    _recordDownloadedWebDocProvenance(
      localPath: localDestination,
      remote: srcRemote,
      remotePath: srcPath,
      itemName: fileName,
      fileId: fileId,
      remoteDriveId: remoteDriveId,
      mimeType: mimeType,
      webUrl: webUrl,
    );

    return job;
  }

  void _recordDownloadedWebDocProvenance({
    required String localPath,
    required String remote,
    required String remotePath,
    required String itemName,
    String? remoteTypeOverride,
    String? fileId,
    String? remoteDriveId,
    String? mimeType,
    String? webUrl,
  }) {
    if (!ref.mounted) return;
    try {
      final base = SharedRemoteKey.baseRemote(remote);
      var remoteType = (remoteTypeOverride ?? '').trim().toLowerCase();
      if (remoteType.isEmpty) {
        final match = ref
            .read(cloudAccountsProvider)
            .remotes
            .where((r) => r.name == base)
            .firstOrNull;
        remoteType = match?.type.trim().toLowerCase() ?? '';
      }
      if (remoteType != 'drive' && remoteType != 'onedrive') return;

      final probeItem = CloudItem(
        name: itemName,
        path: remotePath,
        isDir: false,
        size: 0,
        mimeType: mimeType,
      );
      if (!FileOpenerService.isNativeWebAppEligible(
        remoteType: remoteType,
        item: probeItem,
      )) {
        return;
      }

      unawaited(
        ref.read(localCloudDocRegistryProvider.notifier).recordDownload(
              localPath: localPath,
              remote: remote,
              remoteType: remoteType,
              remotePath: remotePath,
              fileId: fileId,
              remoteDriveId: remoteDriveId,
              webUrl: webUrl,
            ),
      );
    } catch (_) {}
  }

  /// Downloads multiple cloud files to the local downloads or custom directory.
  Future<List<TransferJob>> downloadFiles({
    required String srcRemote,
    required List<String> srcPaths,
    String? customTargetDir,
    List<CloudItem>? items,
  }) async {
    final jobs = <TransferJob>[];
    for (var i = 0; i < srcPaths.length; i++) {
      if (!ref.mounted) break;
      final meta = (items != null && i < items.length) ? items[i] : null;
      final job = await downloadFile(
        srcRemote: srcRemote,
        srcPath: srcPaths[i],
        customTargetDir: customTargetDir,
        fileId: meta?.id,
        remoteDriveId: meta?.remoteDriveId,
        mimeType: meta?.mimeType,
        webUrl: meta?.webUrl,
      );
      jobs.add(job);
    }
    return jobs;
  }

  void _recordTransitions(List<TransferJob> jobs) {
    final settings = ref.read(settingsProvider);
    final l10n = resolveAppLocalizations(settings.locale);
    final presentIds = <String>{};

    for (final job in jobs) {
      presentIds.add(job.id);
      final previous = _lastKnownStatuses[job.id];
      if (previous != job.status) {
        if (job.status == TransferStatus.completed &&
            previous != null &&
            previous != TransferStatus.completed) {
          _handleJobCompleted(job);
        } else if (job.status == TransferStatus.failed &&
            previous != TransferStatus.failed &&
            settings.errorNotificationsEnabled) {
          final errorText = job.error ?? l10n.transferFailedFallback;
          if (CloudErrorType.fromError(errorText) ==
              CloudErrorType.authExpired) {
            final remoteName = job.srcRemote.isNotEmpty
                ? job.srcRemote
                : (job.dstRemote.isNotEmpty ? job.dstRemote : 'Cloud');
            unawaited(
              ref.read(appNotificationServiceProvider).notifyAuthExpired(
                    remoteName: remoteName,
                    locale: settings.locale,
                  ),
            );
          } else {
            final source = job.isUpload
                ? 'Upload'
                : (job.isDownload ? 'Download' : 'CloudTransfer');
            unawaited(
              ref.read(appNotificationServiceProvider).notifyError(
                    title: l10n.transferFailedNotificationTitle(job.fileName),
                    error: errorText,
                    source: source,
                    locale: settings.locale,
                  ),
            );
          }
        }
        _lastKnownStatuses[job.id] = job.status;
      }
    }

    // Prune status entries for jobs that have been cleared or pruned from Go.
    _lastKnownStatuses.removeWhere((id, _) => !presentIds.contains(id));
    _handledCompletedJobIds.removeWhere((id) => !presentIds.contains(id));
  }

  /// Returns `true` when [rawPath] points inside UnifyCloud's internal preview,
  /// vault preview, or thumbnail cache folders (which should never trigger
  /// Explorer refreshes or mount quota reloads).
  static bool isInternalCachePath(String rawPath) {
    final normalized = rawPath.replaceAll(r'\', '/');
    for (final segment in normalized.split('/')) {
      final lower = segment.trim().toLowerCase();
      if (lower == FileOpenerService.regularCacheFolderName ||
          lower == FileOpenerService.vaultCacheFolderName ||
          lower == FileOpenerService.thumbnailCacheFolderName) {
        return true;
      }
    }
    return false;
  }

  void _handleJobCompleted(TransferJob job) {
    if (!ref.mounted) return;
    if (_handledCompletedJobIds.contains(job.id)) return;
    _handledCompletedJobIds.add(job.id);
    _completedInBatch.add(job);

    final targets = _collectAffectedTargets(job);
    _invalidateTargetsInCache(job, targets);

    for (final target in targets) {
      _addPendingRefreshTarget(
        remote: target.remote,
        dirPath: target.dirPath,
        matchAncestors: target.matchAncestors,
        matchDescendants: target.matchDescendants,
      );
    }

    _recordAffectedQuotaSources(job);

    if (targets.isNotEmpty ||
        _pendingQuotaRemotes.isNotEmpty ||
        _pendingLocalQuotaRefresh) {
      _scheduleAffectedPaneRefresh();
    }
  }

  List<_TransferRefreshTarget> _collectAffectedTargets(TransferJob job) {
    final targets = <_TransferRefreshTarget>[];

    // 1. Destination directory (cloud remote, device mount, or local path).
    final dstRemote = job.dstRemote.trim();
    if (dstRemote.isNotEmpty) {
      final cleanDst = DirectoryCacheService.normalizePath(job.dstPath);
      final rawDstDir = cleanDst.isEmpty ? '' : p.posix.dirname(cleanDst);
      final dstDir = (rawDstDir == '.' || rawDstDir == '/') ? '' : rawDstDir;
      targets.add(
        _TransferRefreshTarget(
          remote: dstRemote,
          dirPath: dstDir,
        ),
      );
    } else if (job.dstPath.trim().isNotEmpty &&
        !isInternalCachePath(job.dstPath)) {
      final localDir = p.dirname(p.normalize(job.dstPath.trim()));
      targets.addAll(
        _resolveLocalDirectoryTargets(localDir, matchAncestors: true),
      );
    }

    // 2. Source directory for moves (so moved items vanish from open source panes).
    if (job.isMove) {
      final srcRemote = job.srcRemote.trim();
      if (srcRemote.isNotEmpty) {
        final cleanSrc = DirectoryCacheService.normalizePath(job.srcPath);
        final rawSrcDir = cleanSrc.isEmpty ? '' : p.posix.dirname(cleanSrc);
        final srcDir = (rawSrcDir == '.' || rawSrcDir == '/') ? '' : rawSrcDir;
        targets.add(
          _TransferRefreshTarget(
            remote: srcRemote,
            dirPath: srcDir,
            matchAncestors: false,
          ),
        );
      } else if (job.srcPath.trim().isNotEmpty &&
          !isInternalCachePath(job.srcPath)) {
        final localDir = p.dirname(p.normalize(job.srcPath.trim()));
        targets.addAll(
          _resolveLocalDirectoryTargets(localDir, matchAncestors: false),
        );
      }
    }

    return targets;
  }

  List<_TransferRefreshTarget> _resolveLocalDirectoryTargets(
    String localDirPath, {
    required bool matchAncestors,
  }) {
    final results = <_TransferRefreshTarget>[];
    final seenRemotes = <String>{};

    try {
      if (ref.read(deviceMountsProvider.exists)) {
        final mounts = ref.read(deviceMountsProvider).mounts;
        for (final mount in mounts) {
          final rel = mount.relativePosixPath(localDirPath);
          if (rel != null && seenRemotes.add(mount.remoteName)) {
            results.add(
              _TransferRefreshTarget(
                remote: mount.remoteName,
                dirPath: rel,
                matchAncestors: matchAncestors,
              ),
            );
          }
        }
      }
    } catch (_) {}

    try {
      if (ref.read(cloudAccountsProvider.exists)) {
        final remotes = ref.read(cloudAccountsProvider).remotes;
        for (final remote in remotes) {
          if (remote.type.trim().toLowerCase() != 'local') continue;
          if (seenRemotes.contains(remote.name)) continue;
          final configuredRoot = remote.remote?.trim() ?? '';
          final rootPath = configuredRoot.isNotEmpty
              ? configuredRoot
              : (Platform.isWindows ? '' : '/');
          if (rootPath.isEmpty) continue;
          final rel = DeviceMount.relativePosixPathForRoot(
            rootPath: rootPath,
            localPath: localDirPath,
          );
          if (rel != null && seenRemotes.add(remote.name)) {
            results.add(
              _TransferRefreshTarget(
                remote: remote.name,
                dirPath: rel,
                matchAncestors: matchAncestors,
              ),
            );
          }
        }
      }
    } catch (_) {}

    return results;
  }

  void _invalidateTargetsInCache(
    TransferJob job,
    List<_TransferRefreshTarget> targets,
  ) {
    try {
      final cache = ref.read(directoryCacheServiceProvider);
      final cleanDstRemote = job.dstRemote.trim();
      final cleanDstPath = DirectoryCacheService.normalizePath(job.dstPath);
      final cleanSrcRemote = job.srcRemote.trim();
      final cleanSrcPath = DirectoryCacheService.normalizePath(job.srcPath);

      for (final target in targets) {
        if (target.matchAncestors) {
          _invalidateDirectoryAndAncestors(
            cache,
            target.remote,
            target.dirPath,
          );
          if (cleanDstRemote == target.remote && cleanDstPath.isNotEmpty) {
            cache.invalidateSubtree(target.remote, cleanDstPath);
          }
        } else {
          cache.invalidateDirectory(target.remote, target.dirPath);
          if (job.isMove &&
              cleanSrcRemote == target.remote &&
              cleanSrcPath.isNotEmpty) {
            cache.invalidateSubtree(target.remote, cleanSrcPath);
          }
        }
      }
    } catch (_) {}
  }

  void _invalidateDirectoryAndAncestors(
    DirectoryCacheService cache,
    String remote,
    String dirPath,
  ) {
    final cleanRemote = remote.trim();
    if (cleanRemote.isEmpty) return;
    var current = DirectoryCacheService.normalizePath(dirPath);
    cache.invalidateDirectory(cleanRemote, current);
    while (current.isNotEmpty) {
      final parent = p.posix.dirname(current);
      current = (parent == '.' || parent == '/') ? '' : parent;
      cache.invalidateDirectory(cleanRemote, current);
    }
  }

  void _recordAffectedQuotaSources(TransferJob job) {
    final dstRemote = job.dstRemote.trim();
    if (dstRemote.isNotEmpty) {
      if (DeviceMount.isDeviceMountRemoteName(dstRemote)) {
        _pendingLocalQuotaRefresh = true;
      } else if (!SharedRemoteKey.isSharedRemote(dstRemote)) {
        _pendingQuotaRemotes.add(dstRemote);
      }
    } else if (job.dstPath.trim().isNotEmpty &&
        !isInternalCachePath(job.dstPath)) {
      _pendingLocalQuotaRefresh = true;
    }

    if (job.isMove) {
      final srcRemote = job.srcRemote.trim();
      if (srcRemote.isNotEmpty) {
        if (DeviceMount.isDeviceMountRemoteName(srcRemote)) {
          _pendingLocalQuotaRefresh = true;
        } else if (!SharedRemoteKey.isSharedRemote(srcRemote)) {
          _pendingQuotaRemotes.add(srcRemote);
        }
      } else if (job.srcPath.trim().isNotEmpty &&
          !isInternalCachePath(job.srcPath)) {
        _pendingLocalQuotaRefresh = true;
      }
    }
  }

  void _addPendingRefreshTarget({
    required String remote,
    required String dirPath,
    bool matchAncestors = true,
    bool matchDescendants = false,
  }) {
    final cleanRemote = remote.trim();
    if (cleanRemote.isEmpty) return;
    final cleanDir = DirectoryCacheService.normalizePath(dirPath);
    final key = '$cleanRemote::$cleanDir';
    final existing = _pendingRefreshTargets[key];
    _pendingRefreshTargets[key] = _TransferRefreshTarget(
      remote: cleanRemote,
      dirPath: cleanDir,
      matchAncestors: (existing?.matchAncestors ?? false) || matchAncestors,
      matchDescendants:
          (existing?.matchDescendants ?? false) || matchDescendants,
    );
  }

  void _scheduleAffectedPaneRefresh() {
    if (!ref.mounted) return;
    _refreshDebounceTimer?.cancel();
    _refreshDebounceTimer = Timer(refreshDebounceDuration, () {
      _refreshDebounceTimer = null;
      if (!ref.mounted) return;
      final isBatchIdle =
          state.activeTransfers.isEmpty && _pendingQueue.isEmpty;
      _flushAffectedPaneRefreshes(refreshQuotas: isBatchIdle);
    });
  }

  void _flushAffectedPaneRefreshes({bool refreshQuotas = false}) {
    if (!ref.mounted) return;

    if (_pendingRefreshTargets.isNotEmpty) {
      final targets = _pendingRefreshTargets.values.toList(growable: false);
      _pendingRefreshTargets.clear();
      _refreshMatchingExplorerPane(fileExplorerProvider, targets);
      _refreshMatchingExplorerPane(secondaryFileExplorerProvider, targets);
    }

    if (refreshQuotas) {
      if (_pendingQuotaRemotes.isNotEmpty) {
        final remotes = Set<String>.from(_pendingQuotaRemotes);
        _pendingQuotaRemotes.clear();
        try {
          if (ref.read(cloudAccountsProvider.exists)) {
            unawaited(
              ref
                  .read(cloudAccountsProvider.notifier)
                  .refreshQuotasForRemotes(remotes),
            );
          }
        } catch (_) {}
      }
      if (_pendingLocalQuotaRefresh) {
        _pendingLocalQuotaRefresh = false;
        try {
          if (ref.read(deviceMountsProvider.exists)) {
            unawaited(
              ref.read(deviceMountsProvider.notifier).refreshQuietly(),
            );
          }
        } catch (_) {}
      }
    }
  }

  void _refreshMatchingExplorerPane(
    NotifierProvider<FileExplorerNotifier, FileExplorerState> provider,
    List<_TransferRefreshTarget> targets,
  ) {
    try {
      if (!ref.read(provider.exists)) return;
      final notifier = ref.read(provider.notifier);
      final matches = targets.any(
        (t) => notifier.isViewingAffectedTarget(
          remote: t.remote,
          dirPath: t.dirPath,
          matchAncestors: t.matchAncestors,
          matchDescendants: t.matchDescendants,
        ),
      );
      if (matches) {
        unawaited(notifier.refreshInBackground());
      }
    } catch (_) {}
  }

  void _checkPollingStatus() {
    if (state.activeTransfers.isNotEmpty || _pendingQueue.isNotEmpty) {
      _startPolling();
    } else {
      _stopPolling();
    }
  }

  void _updateBackgroundMetrics() {
    if (!ref.mounted) return;
    try {
      final settings = ref.read(settingsProvider);
      final locale = settings.locale;
      final notifService = ref.read(appNotificationServiceProvider);
      final active = state.activeTransfers;

      if (active.isNotEmpty) {
        final pct = (state.averageProgress * 100).round();
        final l10n = resolveAppLocalizations(locale);
        final stableTitle = AppNotificationService.buildTransferProgressTitle(
          state.activeCount,
          l10n,
        );
        ref.read(appBackgroundServiceProvider).notifyTransferProgress(
              activeCount: state.activeCount,
              totalSpeed: state.totalSpeed,
              averagePercentage: pct,
              formattedSpeed: state.formattedTotalSpeed,
              customTitle: stableTitle,
              locale: locale,
            );
        if (settings.transferNotificationsEnabled) {
          unawaited(
            notifService.showTransferProgress(
              activeJobs: active,
              formattedSpeed: state.formattedTotalSpeed,
              averagePercentage: pct,
              locale: locale,
            ),
          );
        }
        ref.read(trayServiceProvider).updateTransferStatus(
              activeTransfers: state.activeCount,
              formattedSpeed: state.formattedTotalSpeed,
            );
      } else {
        ref
            .read(appBackgroundServiceProvider)
            .notifyTransfersIdle(locale: locale);
        unawaited(notifService.cancelTransferProgress());
        if (_completedInBatch.isNotEmpty) {
          final completed = List<TransferJob>.from(_completedInBatch);
          _completedInBatch.clear();
          if (settings.transferNotificationsEnabled) {
            unawaited(
              notifService.showTransferCompleted(
                completedJobs: completed,
                locale: locale,
              ),
            );
          }
        }
        ref.read(trayServiceProvider).updateTransferStatus(
              activeTransfers: 0,
            );
      }
    } catch (_) {}
  }

  void _startPolling() {
    _updateBackgroundMetrics();
    if (_pollingTimer != null && _pollingTimer!.isActive) return;

    state = state.copyWith(isPolling: true);
    _pollingTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) async {
        if (!ref.mounted || _isPollingInFlight) return;
        _isPollingInFlight = true;
        try {
          final jobs = (await _rclone.getAllTransfers())
              .where((job) => !job.id.startsWith('sync_'))
              .toList();
          if (!ref.mounted) return;
          _recordTransitions(jobs);
          state = state.copyWith(transfers: _mergeWithPending(jobs));
          await _drainPendingQueue(jobs);
          if (!ref.mounted) return;
          if (state.activeTransfers.isEmpty && _pendingQueue.isEmpty) {
            _stopPolling();
          } else {
            _updateBackgroundMetrics();
          }
        } catch (_) {
          if (ref.mounted) {
            _stopPolling();
          }
        } finally {
          _isPollingInFlight = false;
        }
      },
    );
  }

  void _stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
    if (!ref.mounted) return;
    if (state.isPolling) {
      state = state.copyWith(isPolling: false);
    }
    _updateBackgroundMetrics();
    // If a debounce timer is already running, let it finish its cloud indexing
    // beat and flush both pane refreshes + Home quotas together. Otherwise
    // flush any deferred batch-end updates (e.g., quiet Home quota refreshes).
    if (_refreshDebounceTimer == null || !_refreshDebounceTimer!.isActive) {
      _flushAffectedPaneRefreshes(refreshQuotas: true);
    }
  }
}
