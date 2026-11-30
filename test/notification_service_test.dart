import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/sync_rule_model.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/sync_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/background_service.dart';
import 'package:unifycloud/src/services/bug_report_service.dart';
import 'package:unifycloud/src/services/notification_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/tray_service.dart';

class _RecordedNotification {
  const _RecordedNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.channelId,
    required this.ongoing,
    required this.autoCancel,
    required this.silent,
    required this.highPriority,
    required this.progress,
    required this.indeterminate,
    required this.payload,
  });

  final int id;
  final String title;
  final String body;
  final String channelId;
  final bool ongoing;
  final bool autoCancel;
  final bool silent;
  final bool highPriority;
  final int? progress;
  final bool indeterminate;
  final String? payload;
}

class _FakeNotificationBackend implements NotificationBackend {
  bool initialized = false;
  int permissionRequests = 0;
  NotificationTapCallback? tapHandler;
  final List<_RecordedNotification> shown = [];
  final List<int> cancelled = [];

  @override
  Future<bool> initialize({NotificationTapCallback? onNotificationTap}) async {
    initialized = true;
    tapHandler = onNotificationTap;
    return true;
  }

  @override
  Future<bool> requestPermissions() async {
    permissionRequests++;
    return true;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelName,
    required String channelDescription,
    bool ongoing = false,
    bool autoCancel = true,
    bool silent = false,
    bool highPriority = false,
    int? progress,
    int maxProgress = 100,
    bool indeterminate = false,
    String? payload,
  }) async {
    shown.add(
      _RecordedNotification(
        id: id,
        title: title,
        body: body,
        channelId: channelId,
        ongoing: ongoing,
        autoCancel: autoCancel,
        silent: silent,
        highPriority: highPriority,
        progress: progress,
        indeterminate: indeterminate,
        payload: payload,
      ),
    );
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
  }
}

class _FakeRcloneTransferService extends Fake implements RcloneService {
  List<TransferJob> nextJobs = [];

  @override
  Future<List<TransferJob>> getAllTransfers() async => nextJobs;

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    final job = TransferJob(
      id: 'job_1',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      status: TransferStatus.running,
      percentage: 10,
      speed: 2048,
    );
    nextJobs = [job];
    return job;
  }
}

class _NoopBackgroundService extends Fake implements AppBackgroundService {
  @override
  Future<void> notifyTransferProgress({
    required int activeCount,
    required double totalSpeed,
    required int averagePercentage,
    required String formattedSpeed,
    String? customTitle,
    Locale? locale,
  }) async {}

  @override
  Future<void> notifyTransfersIdle({Locale? locale}) async {}
}

class _NoopTrayService extends Fake implements TrayService {
  @override
  Future<void> updateTransferStatus({
    required int activeTransfers,
    String? formattedSpeed,
  }) async {}
}

void main() {
  group('AppNotificationService Tests', () {
    test('formats persistent silent progress notifications per direction and throttles', () async {
      var now = DateTime.utc(2026, 11, 30, 12);
      final backend = _FakeNotificationBackend();
      final service = AppNotificationService(
        backend: backend,
        clock: () => now,
        isSupportedOverride: true,
      );

      const download = TransferJob(
        id: 'd1',
        srcRemote: 'GoogleDrive',
        srcPath: 'Docs/report.pdf',
        dstRemote: '',
        dstPath: '/tmp/report.pdf',
        status: TransferStatus.running,
        percentage: 45,
      );
      const upload = TransferJob(
        id: 'u1',
        srcRemote: '',
        srcPath: '/tmp/backup.zip',
        dstRemote: 'OneDrive',
        dstPath: 'Backups/backup.zip',
        status: TransferStatus.running,
        percentage: 20,
      );

      // Single download keeps stable count-based persistent & silent title (no filename flash)
      await service.showTransferProgress(
        activeJobs: const [download],
        formattedSpeed: '1.2 MB/s',
        averagePercentage: 45,
      );
      expect(backend.shown, hasLength(1));
      var n = backend.shown.last;
      expect(n.id, AppNotificationService.transferProgressNotificationId);
      expect(n.title, 'UnifyCloud: 1 active transfer');
      expect(n.body, '1.2 MB/s • 45% completed');
      expect(n.ongoing, isTrue);
      expect(n.autoCancel, isFalse);
      expect(n.silent, isTrue);
      expect(n.progress, 45);
      expect(n.indeterminate, isFalse);

      // Same signature within < 900ms is throttled
      now = now.add(const Duration(milliseconds: 300));
      await service.showTransferProgress(
        activeJobs: const [download],
        formattedSpeed: '1.3 MB/s',
        averagePercentage: 50,
      );
      expect(backend.shown, hasLength(1));

      // After >= 900ms, update keeps steady non-flashing title
      now = now.add(const Duration(seconds: 1));
      await service.showTransferProgress(
        activeJobs: const [upload],
        formattedSpeed: '2.0 MB/s',
        averagePercentage: 20,
      );
      n = backend.shown.last;
      expect(n.title, 'UnifyCloud: 1 active transfer');
      expect(n.ongoing, isTrue);
      expect(n.autoCancel, isFalse);

      // Cancel clears transfer notification ID 9876
      await service.cancelTransferProgress();
      expect(backend.cancelled, contains(AppNotificationService.transferProgressNotificationId));

      // Completion notifications respect direction
      await service.showTransferCompleted(completedJobs: const [download]);
      expect(backend.shown.last.title, 'Downloaded report.pdf');
      await service.showTransferCompleted(completedJobs: const [upload]);
      expect(backend.shown.last.title, 'Uploaded backup.zip');
      await service.showTransferCompleted(completedJobs: const [download, upload]);
      expect(backend.shown.last.title, '2 transfers completed');
    });

    test('notifyError registers GitLab payload for big errors and deduplicates repeats', () async {
      var now = DateTime.utc(2026, 11, 30, 12);
      final backend = _FakeNotificationBackend();
      final bugReports = BugReportService();
      final service = AppNotificationService(
        backend: backend,
        bugReports: bugReports,
        clock: () => now,
        isSupportedOverride: true,
      );

      await service.notifyError(
        title: 'Transfer failed: big.iso',
        error: StateError('Unexpected panic in FFI'),
        source: 'Download',
      );
      expect(backend.shown, hasLength(1));
      final first = backend.shown.last;
      expect(first.highPriority, isTrue);
      expect(first.channelId, AppNotificationService.criticalErrorChannelId);
      expect(first.payload, startsWith(AppNotificationService.gitlabPayloadPrefix));
      final reportId = first.payload!.substring(
        AppNotificationService.gitlabPayloadPrefix.length,
      );
      expect(bugReports.getReport(reportId), isNotNull);

      // Identical error within 60s is deduplicated
      now = now.add(const Duration(seconds: 10));
      await service.notifyError(
        title: 'Transfer failed: big.iso',
        error: StateError('Unexpected panic in FFI'),
        source: 'Download',
      );
      expect(backend.shown, hasLength(1));

      // Expected network error uses transfer payload instead of GitLab bug prompt
      now = now.add(const Duration(seconds: 5));
      await service.notifyError(
        title: 'Transfer failed: doc.pdf',
        error: Exception('SocketException: Failed host lookup'),
        source: 'Upload',
      );
      expect(backend.shown, hasLength(2));
      expect(backend.shown.last.payload, AppNotificationService.transferPayload);
    });
  });

  group('TransferNotifier Notification Integration Tests', () {
    test('dispatches persistent progress, completion summary, and error notifications across lifecycle',
        () async {
      final backend = _FakeNotificationBackend();
      final bugReports = BugReportService();
      var now = DateTime.utc(2026, 11, 30, 12);
      final notifService = AppNotificationService(
        backend: backend,
        bugReports: bugReports,
        clock: () => now,
        isSupportedOverride: true,
      );
      final rclone = _FakeRcloneTransferService();

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(rclone),
          bugReportServiceProvider.overrideWithValue(bugReports),
          appNotificationServiceProvider.overrideWithValue(notifService),
          appBackgroundServiceProvider.overrideWithValue(_NoopBackgroundService()),
          trayServiceProvider.overrideWithValue(_NoopTrayService()),
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      await notifier.startTransfer(
        srcRemote: 'MyDrive',
        srcPath: 'Videos/clip.mp4',
        dstRemote: '',
        dstPath: '/downloads/clip.mp4',
      );
      await Future<void>.delayed(Duration.zero);

      expect(backend.permissionRequests, 1);
      expect(
        backend.shown.any(
          (n) => n.title == 'UnifyCloud: 1 active transfer' && n.ongoing,
        ),
        isTrue,
      );

      // Job completes -> cancels persistent bar and posts completion notification
      now = now.add(const Duration(seconds: 2));
      rclone.nextJobs = [
        rclone.nextJobs.first.copyWith(
          status: TransferStatus.completed,
          percentage: 100,
        ),
      ];
      await notifier.loadTransfers();
      await Future<void>.delayed(Duration.zero);

      expect(
        backend.cancelled,
        contains(AppNotificationService.transferProgressNotificationId),
      );
      expect(backend.shown.any((n) => n.title == 'Downloaded clip.mp4'), isTrue);

      // Failed generic job -> posts critical error notification with GitLab payload
      await notifier.startTransfer(
        srcRemote: '',
        srcPath: '/tmp/broken.bin',
        dstRemote: 'MyDrive',
        dstPath: 'broken.bin',
      );
      now = now.add(const Duration(seconds: 2));
      rclone.nextJobs = [
        const TransferJob(
          id: 'job_1',
          srcRemote: '',
          srcPath: '/tmp/broken.bin',
          dstRemote: 'MyDrive',
          dstPath: 'broken.bin',
          status: TransferStatus.failed,
          error: 'Unhandled backend crash in rclone pipe',
        ),
      ];
      await notifier.loadTransfers();
      await Future<void>.delayed(Duration.zero);

      expect(
        backend.shown.any(
          (n) =>
              n.title == 'Transfer failed: broken.bin' &&
              n.payload != null &&
              n.payload!.startsWith(AppNotificationService.gitlabPayloadPrefix),
        ),
        isTrue,
      );
    });
  });

  group('Sync & Auth Notification Integration Tests', () {
    test('showSyncProgress, showSyncCompleted, and notifyAuthExpired behave accurately', () async {
      final now = DateTime.utc(2026, 11, 30, 12);
      final backend = _FakeNotificationBackend();
      final service = AppNotificationService(
        backend: backend,
        clock: () => now,
        isSupportedOverride: true,
      );

      await service.showSyncProgress(
        ruleName: 'PhotosBackup',
        percentage: 35,
        formattedSpeed: '4.0 MB/s',
      );
      expect(backend.shown, hasLength(1));
      expect(backend.shown.last.id, AppNotificationService.syncProgressNotificationId);
      expect(backend.shown.last.title, 'Syncing: PhotosBackup');
      expect(backend.shown.last.ongoing, isTrue);
      expect(backend.shown.last.autoCancel, isFalse);
      expect(backend.shown.last.silent, isTrue);
      expect(backend.shown.last.payload, AppNotificationService.syncPayload);

      await service.cancelSyncProgress();
      expect(
        backend.cancelled,
        contains(AppNotificationService.syncProgressNotificationId),
      );

      await service.showSyncCompleted(ruleName: 'PhotosBackup');
      expect(backend.shown.last.id, AppNotificationService.syncCompletedNotificationId);
      expect(backend.shown.last.title, 'Sync completed: PhotosBackup');
      expect(backend.shown.last.payload, AppNotificationService.syncPayload);

      await service.notifyAuthExpired(remoteName: 'GoogleDrive');
      expect(backend.shown.last.title, 'Sign-in expired: GoogleDrive');
      expect(backend.shown.last.payload, AppNotificationService.homePayload);
      expect(backend.shown.last.highPriority, isTrue);

      // Deduplicates identical auth expired alerts within 60s
      final countBefore = backend.shown.length;
      await service.notifyAuthExpired(remoteName: 'GoogleDrive');
      expect(backend.shown.length, countBefore);
    });

    test('SyncNotifier posts missing folder alert safely without GitLab prompt', () async {
      final backend = _FakeNotificationBackend();
      final notifService = AppNotificationService(
        backend: backend,
        isSupportedOverride: true,
      );
      const missingRule = SyncRule(
        id: 'rule_missing',
        name: 'MissingSync',
        localPath: '/nonexistent/path/for/unifycloud/sync_test',
        remote: 'Drive',
        remotePath: 'Backups',
      );

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(_MemorySecureStorage()),
          rcloneServiceProvider.overrideWithValue(_FakeRcloneTransferService()),
          appNotificationServiceProvider.overrideWithValue(notifService),
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
          syncProvider.overrideWith(() => SyncNotifier([missingRule])),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container.read(syncProvider.notifier).executeSync('rule_missing');
      await Future<void>.delayed(Duration.zero);

      expect(ok, isFalse);
      expect(
        backend.shown.any(
          (n) =>
              n.title == 'Sync failed: MissingSync' &&
              n.payload == AppNotificationService.syncPayload,
        ),
        isTrue,
      );
    });
  });
}

class _MemorySecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }
}
