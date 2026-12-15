import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/device_mount.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/shared_models.dart';
import 'package:unifycloud/src/models/sync_rule_model.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/clipboard_provider.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/sync_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/background_service.dart';
import 'package:unifycloud/src/services/device_mounts_service.dart';
import 'package:unifycloud/src/services/directory_cache_service.dart';
import 'package:unifycloud/src/services/notification_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/tray_service.dart';

class _InMemoryStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> store = {};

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
      store[key];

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
      store.remove(key);
    } else {
      store[key] = value;
    }
  }
}

class _NoopNotificationService extends Fake implements AppNotificationService {
  @override
  Future<bool> requestPermissionsIfNeeded({bool force = false}) async => true;

  @override
  Future<void> showTransferProgress({
    required List<TransferJob> activeJobs,
    required String formattedSpeed,
    required int averagePercentage,
    Object? locale,
  }) async {}

  @override
  Future<void> cancelTransferProgress() async {}

  @override
  Future<void> showTransferCompleted({
    required List<TransferJob> completedJobs,
    Object? locale,
  }) async {}

  @override
  Future<void> showSyncProgress({
    required String ruleName,
    required int percentage,
    required String formattedSpeed,
    Object? locale,
  }) async {}

  @override
  Future<void> showSyncCompleted({
    required String ruleName,
    Object? locale,
  }) async {}

  @override
  Future<void> cancelSyncProgress() async {}
}

class _NoopBackgroundService extends Fake implements AppBackgroundService {
  @override
  Future<void> notifyTransferProgress({
    required int activeCount,
    required double totalSpeed,
    required int averagePercentage,
    required String formattedSpeed,
    String? customTitle,
    Object? locale,
  }) async {}

  @override
  Future<void> notifyTransfersIdle({Object? locale}) async {}

  @override
  Future<void> notifySyncProgress({
    required int activeCount,
    required double totalSpeed,
    required int averagePercentage,
    required String formattedSpeed,
    String? customTitle,
    Object? locale,
  }) async {}

  @override
  Future<void> notifySyncIdle({Object? locale}) async {}
}

class _NoopTrayService extends Fake implements TrayService {
  @override
  Future<void> updateTransferStatus({
    required int activeTransfers,
    String? formattedSpeed,
  }) async {}

  @override
  Future<void> updateSyncStatus({
    required int activeSyncs,
    String? ruleName,
    String? formattedSpeed,
    int? percentage,
  }) async {}
}

class _FakeAutoRefreshRcloneService extends Fake implements RcloneService {
  final Map<String, List<CloudItem>> directories = {};
  final Map<String, int> listCallsByKey = {};
  final Map<String, StorageQuota> quotasByRemote = {};
  final List<String> quotaQueryHistory = [];
  final List<TransferJob> backendJobs = [];
  final Map<String, TransferJob> syncJobs = {};
  final List<({String remote, String dirPath})> makeDirCalls = [];

  TransferStatus initialTransferStatus = TransferStatus.running;
  Completer<void>? nextListBlocker;
  int _jobSeq = 0;

  String _dirKey(String remote, String path) =>
      '${remote.trim()}::${DirectoryCacheService.normalizePath(path)}';

  int listCount(String remote, String path) =>
      listCallsByKey[_dirKey(remote, path)] ?? 0;

  void setDirectory(String remote, String path, List<CloudItem> items) {
    directories[_dirKey(remote, path)] = List<CloudItem>.from(items);
  }

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async {
    final key = _dirKey(remote, path);
    listCallsByKey[key] = (listCallsByKey[key] ?? 0) + 1;
    final blocker = nextListBlocker;
    if (blocker != null) {
      nextListBlocker = null;
      await blocker.future;
    }
    return List<CloudItem>.from(directories[key] ?? const []);
  }

  @override
  Future<List<CloudRemote>> listRemotes() async => const [
        CloudRemote(name: 'GoogleDrive', type: 'drive'),
        CloudRemote(name: 'OneDrive', type: 'onedrive'),
      ];

  @override
  Future<StorageQuota?> getRemoteAbout(String remote) async {
    quotaQueryHistory.add(remote);
    return quotasByRemote[remote] ??
        const StorageQuota(total: 1000, used: 250, free: 750);
  }

  @override
  Future<void> setRemoteConfig({
    required String remoteName,
    required String remoteType,
    Map<String, String> options = const {},
  }) async {}

  @override
  Future<bool> makeDir({
    required String remote,
    required String dirPath,
  }) async {
    makeDirCalls.add((remote: remote, dirPath: dirPath));
    final clean = DirectoryCacheService.normalizePath(dirPath);
    final rawParent = p.posix.dirname(clean);
    final parent = (rawParent == '.' || rawParent == '/') ? '' : rawParent;
    final name = p.posix.basename(clean);
    final parentKey = _dirKey(remote, parent);
    final current = List<CloudItem>.from(directories[parentKey] ?? const []);
    if (!current.any((i) => i.path == clean)) {
      current.add(CloudItem(name: name, path: clean, isDir: true, size: 0));
      directories[parentKey] = current;
    }
    return true;
  }

  @override
  Future<List<TransferJob>> getAllTransfers() async =>
      List<TransferJob>.from(backendJobs);

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    final job = TransferJob(
      id: 'job_${++_jobSeq}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      status: initialTransferStatus,
      percentage: initialTransferStatus == TransferStatus.completed ? 100 : 0,
    );
    backendJobs.insert(0, job);
    return job;
  }

  @override
  Future<TransferJob> startSharedTransfer(SharedTransferRequest request) async {
    final job = TransferJob(
      id: 'shared_job_${++_jobSeq}',
      srcRemote: SharedRemoteKey.forRemote(request.remote),
      srcPath: request.itemName,
      dstRemote: request.dstRemote,
      dstPath: request.dstPath,
      status: initialTransferStatus,
      percentage: initialTransferStatus == TransferStatus.completed ? 100 : 0,
    );
    backendJobs.insert(0, job);
    return job;
  }

  @override
  Future<TransferJob> startSync({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    String mode = 'sync',
  }) async {
    final id = 'sync_${++_jobSeq}';
    final job = TransferJob(
      id: id,
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      status: TransferStatus.running,
    );
    syncJobs[id] = job;
    return job;
  }

  @override
  Future<TransferJob?> getTransferProgress(String jobId) async {
    return syncJobs[jobId];
  }

  void completeJob(String jobId) {
    final idx = backendJobs.indexWhere((j) => j.id == jobId);
    if (idx != -1) {
      backendJobs[idx] = backendJobs[idx].copyWith(
        status: TransferStatus.completed,
        percentage: 100,
      );
    }
  }

  void completeAllBackendJobs() {
    for (var i = 0; i < backendJobs.length; i++) {
      if (backendJobs[i].isActive) {
        backendJobs[i] = backendJobs[i].copyWith(
          status: TransferStatus.completed,
          percentage: 100,
        );
      }
    }
  }
}

class _FakeDeviceMountsService extends Fake implements DeviceMountsService {
  _FakeDeviceMountsService(this.mounts);

  List<DeviceMount> mounts;
  int discoverCalls = 0;

  @override
  Future<List<DeviceMount>> discoverMounts({
    bool includeReadOnlyAndSystem = false,
  }) async {
    discoverCalls++;
    return mounts;
  }
}

class _SpyCloudAccountsNotifier extends CloudAccountsNotifier {
  _SpyCloudAccountsNotifier(this._seed);
  final List<CloudRemote> _seed;
  final List<Set<String>> quotaRefreshCalls = [];
  bool sawLoadingDuringQuotaRefresh = false;

  @override
  CloudAccountsState build() => CloudAccountsState(remotes: _seed);

  @override
  Future<void> refreshQuotasForRemotes(Set<String> remoteNames) async {
    quotaRefreshCalls.add(Set<String>.from(remoteNames));
    if (state.isLoading) sawLoadingDuringQuotaRefresh = true;
    await super.refreshQuotasForRemotes(remoteNames);
    if (state.isLoading) sawLoadingDuringQuotaRefresh = true;
  }
}

class _SpyDeviceMountsNotifier extends DeviceMountsNotifier {
  _SpyDeviceMountsNotifier(this._seed);
  final List<DeviceMount> _seed;
  int quietRefreshCalls = 0;
  bool sawLoadingDuringQuietRefresh = false;

  @override
  DeviceMountsState build() => DeviceMountsState(mounts: _seed);

  @override
  Future<void> refreshQuietly() async {
    quietRefreshCalls++;
    await super.refreshQuietly();
    if (state.isLoading) {
      sawLoadingDuringQuietRefresh = true;
    }
  }
}

ProviderContainer _createContainer({
  required _FakeAutoRefreshRcloneService rclone,
  Duration debounce = const Duration(milliseconds: 50),
  _SpyCloudAccountsNotifier? accountsNotifier,
  _SpyDeviceMountsNotifier? mountsNotifier,
  _FakeDeviceMountsService? mountsService,
  List<SyncRule>? initialSyncRules,
}) {
  return ProviderContainer(
    overrides: [
      rcloneServiceProvider.overrideWithValue(rclone),
      settingsProvider.overrideWith(
        () => SettingsNotifier(
          const AppSettings(
            navigationPrefetchMode: NavigationPrefetchMode.off,
            transferNotificationsEnabled: false,
            syncNotificationsEnabled: false,
            errorNotificationsEnabled: false,
          ),
        ),
      ),
      settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
      appNotificationServiceProvider
          .overrideWithValue(_NoopNotificationService()),
      appBackgroundServiceProvider.overrideWithValue(_NoopBackgroundService()),
      trayServiceProvider.overrideWithValue(_NoopTrayService()),
      transferProvider.overrideWith(
        () => TransferNotifier(refreshDebounceDuration: debounce),
      ),
      if (accountsNotifier != null)
        cloudAccountsProvider.overrideWith(() => accountsNotifier),
      if (mountsNotifier != null)
        deviceMountsProvider.overrideWith(() => mountsNotifier),
      if (mountsService != null)
        deviceMountsServiceProvider.overrideWithValue(mountsService),
      if (initialSyncRules != null)
        syncProvider.overrideWith(() => SyncNotifier(initialSyncRules)),
    ],
  );
}

void main() {
  group('Path & Internal Cache Helpers', () {
    test('DeviceMount.relativePosixPathForRoot enforces path boundaries', () {
      expect(
        DeviceMount.relativePosixPathForRoot(
          rootPath: '/home/alice',
          localPath: '/home/alice',
        ),
        '',
      );
      expect(
        DeviceMount.relativePosixPathForRoot(
          rootPath: '/home/alice/',
          localPath: '/home/alice/Downloads/2026',
        ),
        'Downloads/2026',
      );
      expect(
        DeviceMount.relativePosixPathForRoot(
          rootPath: '/home/alice',
          localPath: '/home/alice2/Downloads',
        ),
        isNull,
      );
      expect(
        DeviceMount.relativePosixPathForRoot(
          rootPath: '/',
          localPath: '/home/alice/Downloads',
        ),
        'home/alice/Downloads',
      );
    });

    test('TransferNotifier.isInternalCachePath ignores preview & thumbnail dirs', () {
      expect(
        TransferNotifier.isInternalCachePath(
          '/tmp/unifycloud_previews/Drive/photo.jpg',
        ),
        isTrue,
      );
      expect(
        TransferNotifier.isInternalCachePath(
          '/tmp/unifycloud_vault_previews/Vault/doc.pdf',
        ),
        isTrue,
      );
      expect(
        TransferNotifier.isInternalCachePath(
          r'C:\Users\alice\AppData\Local\Temp\unifycloud_thumbnails\hash.jpg',
        ),
        isTrue,
      );
      expect(
        TransferNotifier.isInternalCachePath('/home/alice/Downloads/report.pdf'),
        isFalse,
      );
    });
  });

  group('Auto-Refresh on Transfer Complete', () {
    test('Paste completion invalidates cache, auto-refreshes open pane, and quietly updates quota', () async {
      final rclone = _FakeAutoRefreshRcloneService();
      rclone.setDirectory('GoogleDrive', 'Work', const [
        CloudItem(
          name: 'existing.txt',
          path: 'Work/existing.txt',
          isDir: false,
          size: 100,
        ),
      ]);
      rclone.quotasByRemote['GoogleDrive'] =
          const StorageQuota(total: 1000, used: 600, free: 400);

      final accountsSpy = _SpyCloudAccountsNotifier(const [
        CloudRemote(
          name: 'GoogleDrive',
          type: 'drive',
          quota: StorageQuota(total: 1000, used: 200, free: 800),
        ),
        CloudRemote(
          name: 'OneDrive',
          type: 'onedrive',
          quota: StorageQuota(total: 2000, used: 100, free: 1900),
        ),
      ]);

      final container = _createContainer(
        rclone: rclone,
        accountsNotifier: accountsSpy,
      );
      addTearDown(container.dispose);

      // Initialize Home accounts & open destination folder in Explorer
      container.read(cloudAccountsProvider);
      await container
          .read(fileExplorerProvider.notifier)
          .openRemote('GoogleDrive', path: 'Work');
      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        ['existing.txt'],
      );
      expect(
        container
            .read(directoryCacheServiceProvider)
            .lookup('GoogleDrive', 'Work')
            .isFresh,
        isTrue,
      );

      // Copy from OneDrive and paste into currently viewed GoogleDrive:Work
      container.read(clipboardProvider.notifier).copy(
            const CloudItem(
              name: 'copied.pdf',
              path: 'Reports/copied.pdf',
              isDir: false,
              size: 400,
            ),
            'OneDrive',
          );
      final jobs = await container.read(clipboardProvider.notifier).pasteTo(
            targetRemote: 'GoogleDrive',
            targetPath: 'Work',
          );
      expect(jobs, hasLength(1));
      // No premature refresh before transfer completes
      expect(rclone.listCount('GoogleDrive', 'Work'), 1);

      // Backend finishes transfer and directory now includes copied.pdf
      rclone.setDirectory('GoogleDrive', 'Work', const [
        CloudItem(
          name: 'existing.txt',
          path: 'Work/existing.txt',
          isDir: false,
          size: 100,
        ),
        CloudItem(
          name: 'copied.pdf',
          path: 'Work/copied.pdf',
          isDir: false,
          size: 400,
        ),
      ]);
      rclone.completeJob(jobs.single.id);
      await container.read(transferProvider.notifier).loadTransfers();

      // Cache is evicted immediately on completion
      expect(
        container
            .read(directoryCacheServiceProvider)
            .lookup('GoogleDrive', 'Work')
            .hasData,
        isFalse,
      );

      // Wait for debounce + background refresh
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        ['existing.txt', 'copied.pdf'],
      );
      expect(rclone.listCount('GoogleDrive', 'Work'), 2);

      // Quiet Home quota update ran only for GoogleDrive without loading flicker
      expect(accountsSpy.quotaRefreshCalls, [{'GoogleDrive'}]);
      expect(accountsSpy.sawLoadingDuringQuotaRefresh, isFalse);
      final updatedDrive = container
          .read(cloudAccountsProvider)
          .remotes
          .firstWhere((r) => r.name == 'GoogleDrive');
      expect(updatedDrive.quota?.used, 600);
    });

    test('Dual-pane Copy refreshes destination only; Move refreshes both source & destination and prunes moved selection', () async {
      final rclone = _FakeAutoRefreshRcloneService();
      rclone.setDirectory('GoogleDrive', 'Docs', const [
        CloudItem(name: 'a.pdf', path: 'Docs/a.pdf', isDir: false, size: 10),
        CloudItem(
          name: 'keep.pdf',
          path: 'Docs/keep.pdf',
          isDir: false,
          size: 20,
        ),
      ]);
      rclone.setDirectory('OneDrive', 'Backup', const [
        CloudItem(
          name: 'old.txt',
          path: 'Backup/old.txt',
          isDir: false,
          size: 5,
        ),
      ]);

      final container = _createContainer(rclone: rclone);
      addTearDown(container.dispose);

      await container
          .read(fileExplorerProvider.notifier)
          .openRemote('GoogleDrive', path: 'Docs');
      await container
          .read(secondaryFileExplorerProvider.notifier)
          .openRemote('OneDrive', path: 'Backup');

      expect(rclone.listCount('GoogleDrive', 'Docs'), 1);
      expect(rclone.listCount('OneDrive', 'Backup'), 1);

      // 1. Copy Docs/a.pdf -> OneDrive:Backup
      final copyJob = await container.read(transferProvider.notifier).startTransfer(
            srcRemote: 'GoogleDrive',
            srcPath: 'Docs/a.pdf',
            dstRemote: 'OneDrive',
            dstPath: 'Backup/a.pdf',
          );
      rclone.setDirectory('OneDrive', 'Backup', const [
        CloudItem(
          name: 'old.txt',
          path: 'Backup/old.txt',
          isDir: false,
          size: 5,
        ),
        CloudItem(name: 'a.pdf', path: 'Backup/a.pdf', isDir: false, size: 10),
      ]);
      rclone.completeJob(copyJob.id);
      await container.read(transferProvider.notifier).loadTransfers();
      await Future<void>.delayed(const Duration(milliseconds: 120));

      // Right pane refreshed; left pane untouched
      expect(rclone.listCount('OneDrive', 'Backup'), 2);
      expect(rclone.listCount('GoogleDrive', 'Docs'), 1);
      expect(
        container
            .read(secondaryFileExplorerProvider)
            .items
            .map((i) => i.name)
            .toList(),
        ['old.txt', 'a.pdf'],
      );

      // 2. Move Docs/a.pdf -> OneDrive:Backup while user has both a.pdf & keep.pdf selected
      final leftNotifier = container.read(fileExplorerProvider.notifier);
      leftNotifier.enterSelectionMode();
      leftNotifier.toggleSelection('Docs/a.pdf');
      leftNotifier.toggleSelection('Docs/keep.pdf');

      final moveJob = await container.read(transferProvider.notifier).startTransfer(
            srcRemote: 'GoogleDrive',
            srcPath: 'Docs/a.pdf',
            dstRemote: 'OneDrive',
            dstPath: 'Backup/a.pdf',
            isMove: true,
          );
      rclone.setDirectory('GoogleDrive', 'Docs', const [
        CloudItem(
          name: 'keep.pdf',
          path: 'Docs/keep.pdf',
          isDir: false,
          size: 20,
        ),
      ]);
      rclone.completeJob(moveJob.id);
      await container.read(transferProvider.notifier).loadTransfers();
      await Future<void>.delayed(const Duration(milliseconds: 120));

      // Both panes refreshed; moved path pruned from selection while keep.pdf stays selected
      expect(rclone.listCount('GoogleDrive', 'Docs'), 2);
      expect(rclone.listCount('OneDrive', 'Backup'), 3);
      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        ['keep.pdf'],
      );
      expect(
        container.read(fileExplorerProvider).selectedPaths,
        {'Docs/keep.pdf'},
      );
      expect(container.read(fileExplorerProvider).selectionModeActive, isTrue);
    });

    test('Instant-completed startTransfer & copySharedItemToCloud still invalidate cache and auto-refresh open pane', () async {
      final rclone = _FakeAutoRefreshRcloneService()
        ..initialTransferStatus = TransferStatus.completed;
      rclone.setDirectory('GoogleDrive', 'Inbox', const []);

      final container = _createContainer(rclone: rclone);
      addTearDown(container.dispose);

      await container
          .read(fileExplorerProvider.notifier)
          .openRemote('GoogleDrive', path: 'Inbox');
      expect(container.read(fileExplorerProvider).items, isEmpty);

      // 1. Instant-completed startTransfer
      rclone.setDirectory('GoogleDrive', 'Inbox', const [
        CloudItem(
          name: 'instant.txt',
          path: 'Inbox/instant.txt',
          isDir: false,
          size: 12,
        ),
      ]);
      final instantJob =
          await container.read(transferProvider.notifier).startTransfer(
                srcRemote: 'OneDrive',
                srcPath: 'instant.txt',
                dstRemote: 'GoogleDrive',
                dstPath: 'Inbox/instant.txt',
              );
      expect(instantJob.status, TransferStatus.completed);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        ['instant.txt'],
      );

      // 2. Instant-completed copySharedItemToCloud (Shared with me -> My Cloud)
      rclone.setDirectory('GoogleDrive', 'Inbox', const [
        CloudItem(
          name: 'instant.txt',
          path: 'Inbox/instant.txt',
          isDir: false,
          size: 12,
        ),
        CloudItem(
          name: 'shared_doc.docx',
          path: 'Inbox/shared_doc.docx',
          isDir: false,
          size: 2048,
        ),
      ]);
      const sharedItem = SharedItem(
        id: 'file_123',
        remote: 'OneDrive',
        remoteType: 'onedrive',
        name: 'shared_doc.docx',
        path: 'shared_doc.docx',
        isDir: false,
        size: 2048,
      );
      final sharedJob = await container
          .read(transferProvider.notifier)
          .copySharedItemToCloud(
            item: sharedItem,
            dstRemote: 'GoogleDrive',
            dstPath: 'Inbox',
          );
      expect(sharedJob.status, TransferStatus.completed);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        ['instant.txt', 'shared_doc.docx'],
      );
    });

    test('Local DeviceMount download refreshes open local pane while preview-cache writes are ignored', () async {
      final rclone = _FakeAutoRefreshRcloneService()
        ..initialTransferStatus = TransferStatus.completed;
      const homeMount = DeviceMount(
        id: 'home',
        remoteName: '__uc_mount_home',
        label: 'Home Disk',
        mountPath: '/home/alice',
        kind: DeviceMountKind.internal,
        quota: StorageQuota(total: 10000, used: 4000, free: 6000),
      );
      final mountsService = _FakeDeviceMountsService([homeMount]);
      final mountsSpy = _SpyDeviceMountsNotifier([homeMount]);

      rclone.setDirectory('__uc_mount_home', 'Downloads', const []);

      final container = _createContainer(
        rclone: rclone,
        mountsNotifier: mountsSpy,
        mountsService: mountsService,
      );
      addTearDown(container.dispose);

      // Seed active mounts and open Home Disk -> Downloads in Explorer
      container.read(deviceMountsProvider);
      await container
          .read(fileExplorerProvider.notifier)
          .openRemote('__uc_mount_home', path: 'Downloads');
      expect(rclone.listCount('__uc_mount_home', 'Downloads'), 1);

      // 1. Internal preview/vault/thumbnail cache downloads must NOT refresh Explorer or mounts
      await container.read(transferProvider.notifier).startTransfer(
            srcRemote: 'GoogleDrive',
            srcPath: 'photo.jpg',
            dstRemote: '',
            dstPath: '/home/alice/.cache/unifycloud_previews/photo.jpg',
          );
      await container.read(transferProvider.notifier).startTransfer(
            srcRemote: 'Vault',
            srcPath: 'secret.pdf',
            dstRemote: '',
            dstPath: '/home/alice/unifycloud_vault_previews/secret.pdf',
          );
      await container.read(transferProvider.notifier).startTransfer(
            srcRemote: 'GoogleDrive',
            srcPath: 'thumb.jpg',
            dstRemote: '',
            dstPath: '/home/alice/.cache/unifycloud_thumbnails/thumb.jpg',
          );
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(rclone.listCount('__uc_mount_home', 'Downloads'), 1);
      expect(mountsSpy.quietRefreshCalls, 0);

      // 2. Real user download to /home/alice/Downloads/report.pdf refreshes the open local pane & mount quota
      rclone.setDirectory('__uc_mount_home', 'Downloads', const [
        CloudItem(
          name: 'report.pdf',
          path: 'Downloads/report.pdf',
          isDir: false,
          size: 512,
        ),
      ]);
      await container.read(transferProvider.notifier).startTransfer(
            srcRemote: 'GoogleDrive',
            srcPath: 'report.pdf',
            dstRemote: '',
            dstPath: '/home/alice/Downloads/report.pdf',
          );
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(rclone.listCount('__uc_mount_home', 'Downloads'), 2);
      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        ['report.pdf'],
      );
      expect(mountsSpy.quietRefreshCalls, 1);
      expect(mountsSpy.sawLoadingDuringQuietRefresh, isFalse);
    });

    test('Nested folder upload and empty folder upload refresh open ancestor folder pane', () async {
      final rclone = _FakeAutoRefreshRcloneService()
        ..initialTransferStatus = TransferStatus.completed;
      rclone.setDirectory('GoogleDrive', 'Work', const []);

      final container = _createContainer(rclone: rclone);
      addTearDown(container.dispose);

      await container
          .read(fileExplorerProvider.notifier)
          .openRemote('GoogleDrive', path: 'Work');
      expect(container.read(fileExplorerProvider).items, isEmpty);

      // 1. Nested file upload inside Work/NewFolder/Sub/a.txt refreshes ancestor Work
      rclone.setDirectory('GoogleDrive', 'Work', const [
        CloudItem(name: 'NewFolder', path: 'Work/NewFolder', isDir: true, size: 0),
      ]);
      await container.read(transferProvider.notifier).startTransfer(
            srcRemote: '',
            srcPath: '/tmp/NewFolder/Sub/a.txt',
            dstRemote: 'GoogleDrive',
            dstPath: 'Work/NewFolder/Sub/a.txt',
          );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        ['NewFolder'],
      );

      // 2. Empty folder upload via uploadDirectory also refreshes ancestor Work
      final tmpRoot = await Directory.systemTemp.createTemp('uc_empty_upload_');
      addTearDown(() async {
        if (await tmpRoot.exists()) {
          await tmpRoot.delete(recursive: true);
        }
      });
      final emptySub = Directory(p.join(tmpRoot.path, 'EmptyDir'));
      await emptySub.create();

      final jobs = await container.read(transferProvider.notifier).uploadDirectory(
            directory: emptySub,
            dstRemote: 'GoogleDrive',
            dstPath: 'Work',
          );
      expect(jobs, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        containsAll(['NewFolder', 'EmptyDir']),
      );
    });

    test('Multi-file batch coalesces into 1 refresh, preserves selection/search, and queues follow-up on overlap', () async {
      final rclone = _FakeAutoRefreshRcloneService();
      rclone.setDirectory('GoogleDrive', 'Batch', const [
        CloudItem(
          name: 'stay.txt',
          path: 'Batch/stay.txt',
          isDir: false,
          size: 10,
        ),
      ]);
      final accountsSpy = _SpyCloudAccountsNotifier(const [
        CloudRemote(name: 'GoogleDrive', type: 'drive'),
      ]);

      final container = _createContainer(
        rclone: rclone,
        debounce: const Duration(milliseconds: 60),
        accountsNotifier: accountsSpy,
      );
      addTearDown(container.dispose);

      container.read(cloudAccountsProvider);
      final explorer = container.read(fileExplorerProvider.notifier);
      await explorer.openRemote('GoogleDrive', path: 'Batch');
      explorer.enterSelectionMode();
      explorer.toggleSelection('Batch/stay.txt');
      explorer.setSearching(true);
      explorer.setSearchQuery('file');

      expect(rclone.listCount('GoogleDrive', 'Batch'), 1);

      // Start 8 transfers in parallel (settings default maxConcurrentTransfers = 4,
      // override higher or complete in wave)
      for (var i = 1; i <= 4; i++) {
        await container.read(transferProvider.notifier).startTransfer(
              srcRemote: 'OneDrive',
              srcPath: 'file_$i.txt',
              dstRemote: 'GoogleDrive',
              dstPath: 'Batch/file_$i.txt',
            );
      }

      // Complete all 4 together
      rclone.setDirectory('GoogleDrive', 'Batch', [
        const CloudItem(
          name: 'stay.txt',
          path: 'Batch/stay.txt',
          isDir: false,
          size: 10,
        ),
        for (var i = 1; i <= 4; i++)
          CloudItem(
            name: 'file_$i.txt',
            path: 'Batch/file_$i.txt',
            isDir: false,
            size: 10,
          ),
      ]);
      rclone.completeAllBackendJobs();
      await container.read(transferProvider.notifier).loadTransfers();

      await Future<void>.delayed(const Duration(milliseconds: 130));

      // All 4 completions coalesced into 1 single refresh (total listCount == 2)
      expect(rclone.listCount('GoogleDrive', 'Batch'), 2);
      expect(container.read(fileExplorerProvider).items, hasLength(5));
      expect(
        container.read(fileExplorerProvider).selectedPaths,
        {'Batch/stay.txt'},
      );
      expect(container.read(fileExplorerProvider).selectionModeActive, isTrue);
      expect(container.read(fileExplorerProvider).isSearching, isTrue);
      expect(container.read(fileExplorerProvider).searchQuery, 'file');
      // Quota refreshed once at batch idle
      expect(accountsSpy.quotaRefreshCalls, hasLength(1));

      // Overlapping refresh test: block in-flight refresh, trigger another while in-flight
      final inFlightGate = Completer<void>();
      rclone.nextListBlocker = inFlightGate;

      final firstRefresh = explorer.refreshInBackground();
      await Future<void>.delayed(Duration.zero);

      // Update backend listing while first refresh is in flight and trigger overlapping refresh
      rclone.setDirectory('GoogleDrive', 'Batch', const [
        CloudItem(
          name: 'stay.txt',
          path: 'Batch/stay.txt',
          isDir: false,
          size: 10,
        ),
        CloudItem(
          name: 'final_after_overlap.txt',
          path: 'Batch/final_after_overlap.txt',
          isDir: false,
          size: 99,
        ),
      ]);
      unawaited(explorer.refreshInBackground());
      unawaited(explorer.refreshInBackground());

      inFlightGate.complete();
      await firstRefresh;
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Exactly one follow-up refresh ran (2 -> 3 for blocked + 1 follow-up = 4)
      expect(rclone.listCount('GoogleDrive', 'Batch'), 4);
      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        ['stay.txt', 'final_after_overlap.txt'],
      );
    });

    test('SyncNotifier completion invalidates and auto-refreshes open remote & local Explorer panes + quotas', () async {
      final tmpDir = await Directory.systemTemp.createTemp('uc_sync_refresh_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });
      final syncedLocalDir = Directory(p.join(tmpDir.path, 'SyncedLocal'));
      await syncedLocalDir.create(recursive: true);

      final rclone = _FakeAutoRefreshRcloneService();
      rclone.setDirectory('GoogleDrive', 'SyncDocs/Sub', const []);
      rclone.setDirectory('__uc_mount_tmp', 'SyncedLocal', const []);

      final tmpMount = DeviceMount(
        id: 'tmp',
        remoteName: '__uc_mount_tmp',
        label: 'Tmp Disk',
        mountPath: tmpDir.path,
        kind: DeviceMountKind.internal,
        quota: const StorageQuota(total: 5000, used: 1000, free: 4000),
      );
      final mountsService = _FakeDeviceMountsService([tmpMount]);
      final mountsSpy = _SpyDeviceMountsNotifier([tmpMount]);
      final accountsSpy = _SpyCloudAccountsNotifier(const [
        CloudRemote(name: 'GoogleDrive', type: 'drive'),
      ]);

      final rule = SyncRule(
        id: 'rule_1',
        name: 'Docs Sync',
        localPath: syncedLocalDir.path,
        remote: 'GoogleDrive',
        remotePath: 'SyncDocs',
        direction: SyncDirection.bidirectional,
      );

      final container = _createContainer(
        rclone: rclone,
        accountsNotifier: accountsSpy,
        mountsNotifier: mountsSpy,
        mountsService: mountsService,
        initialSyncRules: [rule],
      );
      addTearDown(container.dispose);

      container.read(cloudAccountsProvider);
      container.read(deviceMountsProvider);

      // Left pane viewing descendant inside synced remote; Right pane viewing synced local folder
      await container
          .read(fileExplorerProvider.notifier)
          .openRemote('GoogleDrive', path: 'SyncDocs/Sub');
      await container
          .read(secondaryFileExplorerProvider.notifier)
          .openRemote('__uc_mount_tmp', path: 'SyncedLocal');

      expect(rclone.listCount('GoogleDrive', 'SyncDocs/Sub'), 1);
      expect(rclone.listCount('__uc_mount_tmp', 'SyncedLocal'), 1);

      // Update listings & mark sync job completed before first 500ms monitor poll
      final syncFuture =
          container.read(syncProvider.notifier).executeSync(rule.id);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      rclone.setDirectory('GoogleDrive', 'SyncDocs/Sub', const [
        CloudItem(
          name: 'synced_remote.md',
          path: 'SyncDocs/Sub/synced_remote.md',
          isDir: false,
          size: 42,
        ),
      ]);
      rclone.setDirectory('__uc_mount_tmp', 'SyncedLocal', const [
        CloudItem(
          name: 'synced_local.md',
          path: 'SyncedLocal/synced_local.md',
          isDir: false,
          size: 42,
        ),
      ]);
      final jobId = rclone.syncJobs.keys.single;
      rclone.syncJobs[jobId] = rclone.syncJobs[jobId]!.copyWith(
        status: TransferStatus.completed,
        percentage: 100,
      );

      final ok = await syncFuture;
      expect(ok, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Both panes automatically refreshed
      expect(rclone.listCount('GoogleDrive', 'SyncDocs/Sub'), 2);
      expect(rclone.listCount('__uc_mount_tmp', 'SyncedLocal'), 2);
      expect(
        container.read(fileExplorerProvider).items.map((i) => i.name).toList(),
        ['synced_remote.md'],
      );
      expect(
        container
            .read(secondaryFileExplorerProvider)
            .items
            .map((i) => i.name)
            .toList(),
        ['synced_local.md'],
      );
      // Both cloud and local mount quotas quietly updated
      expect(accountsSpy.quotaRefreshCalls, [{'GoogleDrive'}]);
      expect(mountsSpy.quietRefreshCalls, 1);
    });
  });
}
