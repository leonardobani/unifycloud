import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../l10n/l10n_extension.dart';
import '../models/cloud_error.dart';
import '../models/transfer_models.dart';
import '../services/background_service.dart';
import '../services/directory_cache_service.dart';
import '../services/file_opener_service.dart';
import '../services/notification_service.dart';
import '../services/rclone_service.dart';
import '../services/tray_service.dart';
import 'settings_provider.dart';

class TransferState {

  const TransferState({
    this.transfers = const [],
    this.isPolling = false,
  });
  final List<TransferJob> transfers;
  final bool isPolling;

  TransferState copyWith({
    List<TransferJob>? transfers,
    bool? isPolling,
  }) {
    return TransferState(
      transfers: transfers ?? this.transfers,
      isPolling: isPolling ?? this.isPolling,
    );
  }

  List<TransferJob> get activeTransfers =>
      transfers.where((t) => t.isActive).toList();

  int get activeCount => activeTransfers.length;

  double get totalSpeed =>
      activeTransfers.fold(0.0, (sum, t) => sum + t.speed);

  String get formattedTotalSpeed {
    if (totalSpeed <= 0) return '0 B/s';
    if (totalSpeed < 1024) return '${totalSpeed.toStringAsFixed(0)} B/s';
    if (totalSpeed < 1024 * 1024) {
      return '${(totalSpeed / 1024).toStringAsFixed(1)} KB/s';
    }
    if (totalSpeed < 1024 * 1024 * 1024) {
      return '${(totalSpeed / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(totalSpeed / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB/s';
  }

  double get averageProgress {
    final active = activeTransfers;
    if (active.isEmpty) return 0.0;
    final totalPercentage =
        active.fold<int>(0, (sum, t) => sum + t.percentage);
    return totalPercentage / (active.length * 100);
  }
}

final transferProvider =
    NotifierProvider<TransferNotifier, TransferState>(TransferNotifier.new);

class TransferNotifier extends Notifier<TransferState> {
  Timer? _pollingTimer;
  final Map<String, TransferStatus> _lastKnownStatuses = {};
  final List<TransferJob> _completedInBatch = [];

  @override
  TransferState build() {
    _lastKnownStatuses.clear();
    _completedInBatch.clear();
    ref.onDispose(() {
      _pollingTimer?.cancel();
    });
    // Initial fetch of existing transfers
    Future.microtask(loadTransfers);
    return const TransferState();
  }

  RcloneService get _rclone => ref.read(rcloneServiceProvider);

  Future<void> loadTransfers() async {
    try {
      final jobs = (await _rclone.getAllTransfers())
          .where((job) => !job.id.startsWith('sync_'))
          .toList();
      _recordTransitions(jobs);
      state = state.copyWith(transfers: jobs);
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
      unawaited(ref.read(appNotificationServiceProvider).requestPermissionsIfNeeded());
    } catch (_) {}

    final job = await _rclone.startTransfer(
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
    );

    _lastKnownStatuses[job.id] = job.status;
    state = state.copyWith(
      transfers: [job, ...state.transfers.where((t) => t.id != job.id)],
    );

    _startPolling();
    return job;
  }

  Future<void> cancelTransfer(String jobId) async {
    await _rclone.cancelTransfer(jobId);
    await loadTransfers();
  }

  Future<void> clearCompleted() async {
    await _rclone.clearCompletedTransfers();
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
    if (!directory.existsSync()) {
      throw FileSystemException('Directory does not exist', directory.path);
    }

    final rootDirName = p.basename(directory.path);
    final cloudRoot = dstPath.isEmpty ? rootDirName : '$dstPath/$rootDirName';

    // Ensure the root remote directory exists (covers empty directories)
    try {
      await _rclone.makeDir(remote: dstRemote, dirPath: cloudRoot);
    } catch (_) {
      // Ignored if cloud backend handles directories implicitly
    }

    final launchedJobs = <TransferJob>[];
    final entities = directory.listSync(recursive: true, followLinks: false);

    for (final entity in entities) {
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

  /// Downloads a cloud file to the local system downloads or documents directory (or user-defined custom directory).
  Future<TransferJob> downloadFile({
    required String srcRemote,
    required String srcPath,
    String? customTargetDir,
  }) async {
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

    final fileName = sanitizeLocalFileName(srcPath, fallback: 'downloaded_file');
    final localDestination = p.normalize(p.join(targetDir.path, fileName));
    if (!p.isWithin(targetDir.path, localDestination)) {
      throw ArgumentError('Invalid destination filename derived from: $srcPath');
    }

    return startTransfer(
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: '',
      dstPath: localDestination,
    );
  }

  /// Downloads multiple cloud files to the local downloads or custom directory.
  Future<List<TransferJob>> downloadFiles({
    required String srcRemote,
    required List<String> srcPaths,
    String? customTargetDir,
  }) async {
    final jobs = <TransferJob>[];
    for (final path in srcPaths) {
      final job = await downloadFile(
        srcRemote: srcRemote,
        srcPath: path,
        customTargetDir: customTargetDir,
      );
      jobs.add(job);
    }
    return jobs;
  }

  void _recordTransitions(List<TransferJob> jobs) {
    final settings = ref.read(settingsProvider);
    final l10n = resolveAppLocalizations(settings.locale);

    for (final job in jobs) {
      final previous = _lastKnownStatuses[job.id];
      if (previous != job.status) {
        if (job.status == TransferStatus.completed &&
            previous != null &&
            previous != TransferStatus.completed) {
          _completedInBatch.add(job);
          _invalidateTransferCache(job);
        } else if (job.status == TransferStatus.failed &&
            previous != TransferStatus.failed &&
            settings.errorNotificationsEnabled) {
          final errorText = job.error ?? l10n.transferFailedFallback;
          if (CloudErrorType.fromError(errorText) == CloudErrorType.authExpired) {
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
  }

  void _invalidateTransferCache(TransferJob job) {
    try {
      final cache = ref.read(directoryCacheServiceProvider);
      if (job.dstRemote.isNotEmpty) {
        final dstDir = p.dirname(DirectoryCacheService.normalizePath(job.dstPath));
        cache.invalidateDirectory(
          job.dstRemote,
          (dstDir == '.' || dstDir == '/') ? '' : dstDir,
        );
      }
      if (job.isMove && job.srcRemote.isNotEmpty) {
        final srcDir = p.dirname(DirectoryCacheService.normalizePath(job.srcPath));
        cache.invalidateDirectory(
          job.srcRemote,
          (srcDir == '.' || srcDir == '/') ? '' : srcDir,
        );
      }
    } catch (_) {}
  }

  void _checkPollingStatus() {
    _updateBackgroundMetrics();
    if (state.activeTransfers.isNotEmpty) {
      _startPolling();
    } else {
      _stopPolling();
    }
  }

  void _updateBackgroundMetrics() {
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
        ref.read(appBackgroundServiceProvider).notifyTransfersIdle(locale: locale);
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
        try {
          final jobs = (await _rclone.getAllTransfers())
              .where((job) => !job.id.startsWith('sync_'))
              .toList();
          _recordTransitions(jobs);
          state = state.copyWith(transfers: jobs);
          _updateBackgroundMetrics();
          if (state.activeTransfers.isEmpty) {
            _stopPolling();
          }
        } catch (_) {
          _stopPolling();
        }
      },
    );
  }

  void _stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
    state = state.copyWith(isPolling: false);
    _updateBackgroundMetrics();
  }
}
