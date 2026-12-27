import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/device_mount.dart';
import 'package:unifycloud/src/models/sync_rule_model.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/sync_provider.dart';
import 'package:unifycloud/src/services/background_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';

class _InMemorySecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> store = {};
  bool throwOnRead = false;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (throwOnRead) throw Exception('Storage read error');
    return store[key];
  }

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

class _FakeSyncRcloneService extends Fake implements RcloneService {
  final List<Map<String, dynamic>> startSyncCalls = [];
  final List<String> cancelledJobIds = [];
  final Map<String, List<TransferJob?>> progressSequences = {};
  bool throwOnStartSync = false;
  bool throwOnProgress = false;
  int _counter = 0;

  @override
  Future<TransferJob> startSync({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    String mode = 'sync',
  }) async {
    if (throwOnStartSync) {
      throw Exception('Remote unreachable');
    }
    _counter++;
    final id = 'sync_job_$_counter';
    startSyncCalls.add({
      'id': id,
      'srcRemote': srcRemote,
      'srcPath': srcPath,
      'dstRemote': dstRemote,
      'dstPath': dstPath,
      'mode': mode,
    });
    return TransferJob(
      id: id,
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      status: TransferStatus.running,
    );
  }

  @override
  Future<TransferJob?> getTransferProgress(String jobId) async {
    if (throwOnProgress) throw Exception('Progress RPC error');
    final seq = progressSequences[jobId];
    if (seq != null && seq.isNotEmpty) {
      return seq.removeAt(0);
    }
    return TransferJob(
      id: jobId,
      srcRemote: '',
      srcPath: '',
      dstRemote: 'gdrive',
      dstPath: 'Backup',
      status: TransferStatus.completed,
      percentage: 100,
    );
  }

  @override
  Future<bool> cancelTransfer(String jobId) async {
    cancelledJobIds.add(jobId);
    return true;
  }
}

class _FakeRecordingBgService extends Fake implements AppBackgroundService {
  int syncProgressCalls = 0;
  int syncIdleCalls = 0;

  @override
  Future<void> notifySyncProgress({
    required int activeCount,
    required double totalSpeed,
    required int averagePercentage,
    required String formattedSpeed,
    String? customTitle,
    Object? locale,
  }) async {
    syncProgressCalls++;
  }

  @override
  Future<void> notifySyncIdle({Object? locale}) async {
    syncIdleCalls++;
  }
}

class _FixedDeviceMountsNotifier extends DeviceMountsNotifier {
  _FixedDeviceMountsNotifier(this._initialState);
  final DeviceMountsState _initialState;

  @override
  DeviceMountsState build() => _initialState;

  @override
  Future<void> refresh() async {
    state = _initialState;
  }
}

void main() {
  group('SyncNotifier Persistence & CRUD Tests', () {
    test('loads persisted rules from storage on startup and falls back safely on corrupt JSON', () async {
      final storage = _InMemorySecureStorage();
      const savedRule = SyncRule(
        id: 'persisted_1',
        name: 'Saved Rule',
        localPath: '/tmp/docs',
        remote: 'gdrive',
        remotePath: 'Docs',
        mode: SyncMode.sync,
      );
      storage.store[SyncNotifier.syncRulesStorageKey] = jsonEncode([savedRule.toJson()]);

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(_FakeSyncRcloneService()),
        ],
      );
      addTearDown(container.dispose);

      container.read(syncProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(syncProvider), equals([savedRule]));

      // Corrupt JSON keeps initial rules safely
      storage.store[SyncNotifier.syncRulesStorageKey] = '{bad_json';
      final fallbackContainer = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(_FakeSyncRcloneService()),
          syncProvider.overrideWith(() => SyncNotifier(const [savedRule])),
        ],
      );
      addTearDown(fallbackContainer.dispose);
      fallbackContainer.read(syncProvider);
      await Future<void>.delayed(Duration.zero);
      expect(fallbackContainer.read(syncProvider), equals([savedRule]));
    });

    test('performs CRUD, persists across container restarts, and cancels active job on deleteRule', () async {
      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService();
      const initialRule = SyncRule(
        id: 'rule_1',
        name: 'Active Rule',
        localPath: '/non/existent/path',
        remote: 'gdrive',
        remotePath: 'Backup/Test',
        activeJobId: 'active_job_42',
      );

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          syncProvider.overrideWith(() => SyncNotifier([initialRule])),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      // Add
      const rule2 = SyncRule(
        id: 'rule_2',
        name: 'Second Rule',
        localPath: '/tmp',
        remote: 'onedrive',
        remotePath: 'Docs',
      );
      await notifier.addRule(rule2);
      expect(container.read(syncProvider), hasLength(2));

      // Toggle false -> true
      await notifier.toggleRuleEnabled('rule_2');
      expect(container.read(syncProvider).last.isEnabled, isFalse);
      await notifier.toggleRuleEnabled('rule_2');
      expect(container.read(syncProvider).last.isEnabled, isTrue);

      // Update
      await notifier.updateRule(rule2.copyWith(name: 'Updated Rule'));
      expect(container.read(syncProvider).last.name, equals('Updated Rule'));

      // Delete rule with activeJobId cancels transfer first
      await notifier.deleteRule('rule_1');
      expect(fakeRclone.cancelledJobIds, equals(['active_job_42']));
      expect(container.read(syncProvider).map((r) => r.id), equals(['rule_2']));

      // Deleting non-existent ID is a safe no-op
      await notifier.deleteRule('does_not_exist');
      expect(container.read(syncProvider).map((r) => r.id), equals(['rule_2']));

      // Verify persistence in a fresh container
      final container2 = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
        ],
      );
      addTearDown(container2.dispose);
      container2.read(syncProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container2.read(syncProvider).single.name, equals('Updated Rule'));
    });
  });

  group('SyncNotifier Execution, Monitoring & Cancellation Tests', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('unifycloud_sync_unit_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('executeSync handles unknown rule, already-running rule, missing dir, and startSync failure', () async {
      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService()..throwOnStartSync = true;

      final rules = [
        const SyncRule(
          id: 'running_rule',
          name: 'Already Running',
          localPath: '/tmp',
          remote: 'gdrive',
          remotePath: 'Docs',
          lastStatus: SyncStatus.inProgress,
        ),
        const SyncRule(
          id: 'missing_dir',
          name: 'Missing Dir',
          localPath: '/definitely/missing/dir/999',
          remote: 'gdrive',
          remotePath: 'Docs',
        ),
        SyncRule(
          id: 'err_rule',
          name: 'Error Rule',
          localPath: tempDir.path,
          remote: 'gdrive',
          remotePath: 'Docs',
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          syncProvider.overrideWith(() => SyncNotifier(rules)),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      expect(await notifier.executeSync('unknown_id'), isFalse);
      expect(await notifier.executeSync('running_rule'), isFalse);
      expect(fakeRclone.startSyncCalls, isEmpty);

      expect(await notifier.executeSync('missing_dir'), isFalse);
      final missingState = container.read(syncProvider).firstWhere((r) => r.id == 'missing_dir');
      expect(missingState.lastStatus, equals(SyncStatus.failed));
      expect(missingState.lastError, contains('Local folder not found'));

      expect(await notifier.executeSync('err_rule'), isFalse);
      final errState = container.read(syncProvider).firstWhere((r) => r.id == 'err_rule');
      expect(errState.lastStatus, equals(SyncStatus.failed));
      expect(errState.lastError, equals('Remote unreachable'));
      expect(errState.activeJobId, isNull);
    });

    test('executeSync monitors completed, failed, cancelled, and null-progress jobs accurately', () async {
      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService();

      fakeRclone.progressSequences['sync_job_1'] = [
        const TransferJob(
          id: 'sync_job_1',
          srcRemote: '',
          srcPath: '',
          dstRemote: 'gdrive',
          dstPath: 'Backup',
          status: TransferStatus.completed,
        ),
      ];
      fakeRclone.progressSequences['sync_job_2'] = [
        const TransferJob(
          id: 'sync_job_2',
          srcRemote: '',
          srcPath: '',
          dstRemote: 'gdrive',
          dstPath: 'Backup',
          status: TransferStatus.failed,
          error: 'Quota exceeded',
        ),
      ];
      fakeRclone.progressSequences['sync_job_3'] = [
        const TransferJob(
          id: 'sync_job_3',
          srcRemote: '',
          srcPath: '',
          dstRemote: 'gdrive',
          dstPath: 'Backup',
          status: TransferStatus.cancelled,
        ),
      ];

      final rule = SyncRule(
        id: 'monitored_rule',
        name: 'Monitored',
        localPath: tempDir.path,
        remote: 'gdrive',
        remotePath: 'Backup',
        mode: SyncMode.sync,
      );

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          syncProvider.overrideWith(() => SyncNotifier([rule])),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      // 1. Completed
      expect(await notifier.executeSync('monitored_rule'), isTrue);
      var current = container.read(syncProvider).single;
      expect(current.lastStatus, equals(SyncStatus.completed));
      expect(current.lastSyncTime, isNotNull);
      expect(current.activeJobId, isNull);
      expect(fakeRclone.startSyncCalls.last['mode'], equals('sync'));

      // 2. Failed job
      expect(await notifier.executeSync('monitored_rule'), isFalse);
      current = container.read(syncProvider).single;
      expect(current.lastStatus, equals(SyncStatus.failed));
      expect(current.lastError, equals('Quota exceeded'));
      expect(current.activeJobId, isNull);

      // 3. Cancelled job resets to idle
      expect(await notifier.executeSync('monitored_rule'), isFalse);
      current = container.read(syncProvider).single;
      expect(current.lastStatus, equals(SyncStatus.idle));
      expect(current.activeJobId, isNull);
    });

    test('cancelSync cancels active job and syncAllRules triggers only enabled rules', () async {
      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService();

      final rules = [
        SyncRule(
          id: 'r_cancel',
          name: 'To Cancel',
          localPath: tempDir.path,
          remote: 'gdrive',
          remotePath: 'A',
          isEnabled: false,
          lastStatus: SyncStatus.inProgress,
          activeJobId: 'running_job_9',
        ),
        SyncRule(
          id: 'r_enabled',
          name: 'Enabled Rule',
          localPath: tempDir.path,
          remote: 'onedrive',
          remotePath: 'B',
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          syncProvider.overrideWith(() => SyncNotifier(rules)),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      // cancelSync
      await notifier.cancelSync('r_cancel');
      expect(fakeRclone.cancelledJobIds, equals(['running_job_9']));
      final cancelledRule = container.read(syncProvider).firstWhere((r) => r.id == 'r_cancel');
      expect(cancelledRule.lastStatus, equals(SyncStatus.idle));
      expect(cancelledRule.activeJobId, isNull);

      // syncAllRules skips disabled r_cancel and executes r_enabled
      await notifier.syncAllRules();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(fakeRclone.startSyncCalls, hasLength(1));
      expect(fakeRclone.startSyncCalls.single['dstRemote'], equals('onedrive'));
    });

    test('executeSync works end-to-end against real FFI RcloneService', () async {
      final srcDir = Directory('${tempDir.path}/src')..createSync();
      final dstDir = Directory('${tempDir.path}/dst')..createSync();
      File('${srcDir.path}/file1.txt').writeAsStringSync('Hello Sync!');

      final rclone = RcloneService();
      await rclone.init();

      final rule = SyncRule(
        id: 'rule_real_sync',
        name: 'Local Test Sync',
        localPath: srcDir.path,
        remote: '',
        remotePath: dstDir.path,
      );

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(_InMemorySecureStorage()),
          syncProvider.overrideWith(() => SyncNotifier([rule])),
          rcloneServiceProvider.overrideWithValue(rclone),
        ],
      );
      addTearDown(container.dispose);

      final success = await container.read(syncProvider.notifier).executeSync('rule_real_sync');
      expect(success, isTrue);
      expect(File('${dstDir.path}/file1.txt').readAsStringSync(), equals('Hello Sync!'));
    });

    test('heals stale inProgress rules loaded from storage when Go job is gone', () async {
      final storage = _InMemorySecureStorage();
      final staleRule = SyncRule(
        id: 'stale_1',
        name: 'Interrupted Backup',
        localPath: tempDir.path,
        remote: 'gdrive',
        remotePath: 'Backup',
        lastStatus: SyncStatus.inProgress,
        activeJobId: 'missing_job_999',
      );
      storage.store[SyncNotifier.syncRulesStorageKey] = jsonEncode([staleRule.toJson()]);

      final fakeRclone = _FakeSyncRcloneService();
      fakeRclone.progressSequences['missing_job_999'] = [null];

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          syncProvider.overrideWith(SyncNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      container.read(syncProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final healed = container.read(syncProvider).single;
      expect(healed.lastStatus, equals(SyncStatus.failed));
      expect(healed.activeJobId, isNull);
      expect(healed.lastError, contains('interrupted'));
      final persisted = jsonDecode(storage.store[SyncNotifier.syncRulesStorageKey]!) as List;
      expect(persisted.single['active_job_id'], isNull);
      expect(persisted.single['last_status'], equals('failed'));
    });

    test('_monitorJob recovers rule to failed after 3 consecutive null polls or RPC exceptions', () async {
      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService();
      fakeRclone.progressSequences['sync_job_1'] = [null, null, null];

      final rule = SyncRule(
        id: 'poll_fail_rule',
        name: 'Poll Fail',
        localPath: tempDir.path,
        remote: 'gdrive',
        remotePath: 'Docs',
      );

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          syncProvider.overrideWith(() => SyncNotifier([rule])),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      expect(await notifier.executeSync('poll_fail_rule'), isFalse);
      final afterNulls = container.read(syncProvider).single;
      expect(afterNulls.lastStatus, equals(SyncStatus.failed));
      expect(afterNulls.activeJobId, isNull);
      expect(afterNulls.lastError, isNotEmpty);

      // Now verify exception recovery after 3 consecutive throws
      fakeRclone.throwOnProgress = true;
      expect(await notifier.executeSync('poll_fail_rule'), isFalse);
      final afterThrows = container.read(syncProvider).single;
      expect(afterThrows.lastStatus, equals(SyncStatus.failed));
      expect(afterThrows.activeJobId, isNull);
      expect(afterThrows.lastError, contains('Progress RPC error'));
    });

    test('cancelSync recovers stuck inProgress rule even when activeJobId is null', () async {
      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService();
      final stuckRule = SyncRule(
        id: 'stuck_null_id',
        name: 'Stuck Rule',
        localPath: tempDir.path,
        remote: 'gdrive',
        remotePath: 'Docs',
        lastStatus: SyncStatus.inProgress,
      );

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          syncProvider.overrideWith(() => SyncNotifier([stuckRule])),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      await notifier.cancelSync('stuck_null_id');
      final recovered = container.read(syncProvider).single;
      expect(recovered.lastStatus, equals(SyncStatus.idle));
      expect(recovered.activeJobId, isNull);
    });

    test('syncAllRules executes enabled rules strictly sequentially and notifies background service', () async {
      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService();
      final bgService = _FakeRecordingBgService();

      // Rule 1 stays running for 2 polls (~1s), only then completes
      fakeRclone.progressSequences['sync_job_1'] = [
        const TransferJob(
          id: 'sync_job_1',
          srcRemote: '',
          srcPath: '',
          dstRemote: 'gdrive',
          dstPath: 'First',
          status: TransferStatus.running,
          bytes: 50,
          totalBytes: 100,
          percentage: 50,
          speed: 100,
        ),
        const TransferJob(
          id: 'sync_job_1',
          srcRemote: '',
          srcPath: '',
          dstRemote: 'gdrive',
          dstPath: 'First',
          status: TransferStatus.completed,
          percentage: 100,
        ),
      ];
      fakeRclone.progressSequences['sync_job_2'] = [
        const TransferJob(
          id: 'sync_job_2',
          srcRemote: '',
          srcPath: '',
          dstRemote: 'onedrive',
          dstPath: 'Second',
          status: TransferStatus.completed,
          percentage: 100,
        ),
      ];

      final rules = [
        SyncRule(
          id: 'seq_1',
          name: 'First Backup',
          localPath: tempDir.path,
          remote: 'gdrive',
          remotePath: 'First',
        ),
        SyncRule(
          id: 'seq_2',
          name: 'Second Backup',
          localPath: tempDir.path,
          remote: 'onedrive',
          remotePath: 'Second',
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          appBackgroundServiceProvider.overrideWithValue(bgService),
          syncProvider.overrideWith(() => SyncNotifier(rules)),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      final futureAll = notifier.syncAllRules();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      // Rule 2 MUST NOT have started while Rule 1 is still running
      expect(fakeRclone.startSyncCalls, hasLength(1));
      expect(fakeRclone.startSyncCalls.single['dstRemote'], equals('gdrive'));

      await futureAll;
      expect(fakeRclone.startSyncCalls, hasLength(2));
      expect(fakeRclone.startSyncCalls[1]['dstRemote'], equals('onedrive'));
      expect(bgService.syncProgressCalls, greaterThanOrEqualTo(2));
      expect(bgService.syncIdleCalls, greaterThanOrEqualTo(2));
    });

    test('executeSync validates Device Disk availability and read-only state', () async {
      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService();
      const missingDiskRule = '__uc_mount_usb1';
      const roDiskRemote = '__uc_mount_ro1';

      final rules = [
        SyncRule(
          id: 'disk_missing',
          name: 'Unplugged USB',
          localPath: tempDir.path,
          remote: missingDiskRule,
          remotePath: 'Backup',
        ),
        SyncRule(
          id: 'disk_ro',
          name: 'ReadOnly Disk',
          localPath: tempDir.path,
          remote: roDiskRemote,
          remotePath: 'Backup',
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          deviceMountsProvider.overrideWith(
            () => _FixedDeviceMountsNotifier(
              const DeviceMountsState(
                mounts: [
                  DeviceMount(
                    id: 'ro1',
                    remoteName: roDiskRemote,
                    label: 'ReadOnlyVol',
                    mountPath: '/mnt/ro',
                    kind: DeviceMountKind.usb,
                    isReadOnly: true,
                    isEditable: false,
                  ),
                ],
              ),
            ),
          ),
          syncProvider.overrideWith(() => SyncNotifier(rules)),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      expect(await notifier.executeSync('disk_missing'), isFalse);
      expect(
        container.read(syncProvider).firstWhere((r) => r.id == 'disk_missing').lastStatus,
        equals(SyncStatus.failed),
      );
      expect(
        container.read(syncProvider).firstWhere((r) => r.id == 'disk_missing').lastError,
        contains('not connected'),
      );

      expect(await notifier.executeSync('disk_ro'), isFalse);
      expect(
        container.read(syncProvider).firstWhere((r) => r.id == 'disk_ro').lastError,
        contains('read-only'),
      );
      expect(fakeRclone.startSyncCalls, isEmpty);
    });

    test('executeSync dispatches Reverse (Remote -> Local) and Bidirectional (bisync) correctly', () async {
      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService();
      final reverseLocalDir = Directory('${tempDir.path}/not_created_yet');
      final biLocalDir = Directory('${tempDir.path}/bi_local')..createSync();
      final workdir = Directory('${tempDir.path}/bisync_work')..createSync();

      final rules = [
        SyncRule(
          id: 'rev_rule',
          name: 'Reverse Drive Mirror',
          localPath: reverseLocalDir.path,
          remote: 'gdrive',
          remotePath: 'CloudNotes',
          mode: SyncMode.sync,
          direction: SyncDirection.remoteToLocal,
        ),
        SyncRule(
          id: 'bi_rule',
          name: 'Two-Way Notes',
          localPath: biLocalDir.path,
          remote: 'gdrive',
          remotePath: 'SharedNotes',
          mode: SyncMode.bisync,
          direction: SyncDirection.bidirectional,
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          syncProvider.overrideWith(() => SyncNotifier(rules, workdir.path)),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      // Reverse sync creates missing local directory and swaps src/dst
      expect(await notifier.executeSync('rev_rule'), isTrue);
      expect(reverseLocalDir.existsSync(), isTrue);
      expect(fakeRclone.startSyncCalls.first['srcRemote'], equals('gdrive'));
      expect(fakeRclone.startSyncCalls.first['srcPath'], equals('CloudNotes'));
      expect(fakeRclone.startSyncCalls.first['dstRemote'], equals(''));
      expect(fakeRclone.startSyncCalls.first['dstPath'], equals(reverseLocalDir.path));
      expect(fakeRclone.startSyncCalls.first['mode'], equals('sync'));

      // Bidirectional sync dispatches bisync|<workdir>
      expect(await notifier.executeSync('bi_rule'), isTrue);
      expect(fakeRclone.startSyncCalls[1]['srcRemote'], equals(''));
      expect(fakeRclone.startSyncCalls[1]['srcPath'], equals(biLocalDir.path));
      expect(fakeRclone.startSyncCalls[1]['dstRemote'], equals('gdrive'));
      expect(fakeRclone.startSyncCalls[1]['dstPath'], equals('SharedNotes'));
      expect(fakeRclone.startSyncCalls[1]['mode'], equals('bisync|${workdir.path}'));
    });

    test('executeSync performs real end-to-end Reverse Mirror & Two-Way Mirror via FFI', () async {
      final rclone = RcloneService();
      await rclone.init();

      final cloudRoot = Directory('${tempDir.path}/ffi_cloud')..createSync();
      final cloudNotes = Directory('${cloudRoot.path}/Notes')..createSync();
      final localRev = Directory('${tempDir.path}/ffi_local_rev')..createSync();
      final localBi = Directory('${tempDir.path}/ffi_local_bi')..createSync();
      final cloudShared = Directory('${cloudRoot.path}/Shared')..createSync();
      final bisyncWork = Directory('${tempDir.path}/ffi_bisync_work')..createSync();

      await rclone.setRemoteConfig(
        remoteName: 'ffi_cloud_test',
        remoteType: 'local',
        options: {'root': cloudRoot.path},
      );
      addTearDown(() async {
        try {
          await rclone.deleteRemote('ffi_cloud_test');
        } catch (_) {}
      });

      File('${cloudNotes.path}/from_drive.txt').writeAsStringSync('drive-content');
      File('${localRev.path}/stale_local.txt').writeAsStringSync('delete-me');

      File('${localBi.path}/pc.txt').writeAsStringSync('pc-v1');
      File('${cloudShared.path}/phone.txt').writeAsStringSync('phone-v1');

      final rules = [
        SyncRule(
          id: 'ffi_rev',
          name: 'FFI Reverse',
          localPath: localRev.path,
          remote: 'ffi_cloud_test',
          remotePath: 'Notes',
          mode: SyncMode.sync,
          direction: SyncDirection.remoteToLocal,
        ),
        SyncRule(
          id: 'ffi_bi',
          name: 'FFI Bisync',
          localPath: localBi.path,
          remote: 'ffi_cloud_test',
          remotePath: 'Shared',
          mode: SyncMode.bisync,
          direction: SyncDirection.bidirectional,
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(_InMemorySecureStorage()),
          rcloneServiceProvider.overrideWithValue(rclone),
          syncProvider.overrideWith(() => SyncNotifier(rules, bisyncWork.path)),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncProvider.notifier);

      // 1. Reverse mirror makes local identical to remote
      expect(await notifier.executeSync('ffi_rev'), isTrue);
      expect(File('${localRev.path}/from_drive.txt').readAsStringSync(), equals('drive-content'));
      expect(File('${localRev.path}/stale_local.txt').existsSync(), isFalse);

      // 2. Two-way mirror pass 1 merges both sides
      expect(await notifier.executeSync('ffi_bi'), isTrue);
      expect(File('${localBi.path}/phone.txt').readAsStringSync(), equals('phone-v1'));
      expect(File('${cloudShared.path}/pc.txt').readAsStringSync(), equals('pc-v1'));

      // 3. Edit on cloud (phone) and edit on PC -> pass 2 mirrors both updates
      final future = DateTime.now().add(const Duration(seconds: 5));
      File('${cloudShared.path}/phone.txt')
        ..writeAsStringSync('phone-v2')
        ..setLastModifiedSync(future);
      File('${localBi.path}/pc.txt')
        ..writeAsStringSync('pc-v2')
        ..setLastModifiedSync(future);

      expect(await notifier.executeSync('ffi_bi'), isTrue);
      expect(File('${localBi.path}/phone.txt').readAsStringSync(), equals('phone-v2'));
      expect(File('${cloudShared.path}/pc.txt').readAsStringSync(), equals('pc-v2'));
    });

    test('runDueRulesOnce executes due rules, skips manual/not-due rules, and updates nextDueAt', () async {
      final tempDir = Directory.systemTemp.createTempSync('uc_sync_once_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final storage = _InMemorySecureStorage();
      final fakeRclone = _FakeSyncRcloneService();
      final now = DateTime.now();

      final dueRule = SyncRule(
        id: 'due_1',
        name: 'Due Hourly',
        localPath: tempDir.path,
        remote: 'gdrive',
        remotePath: 'Due',
        lastSyncTime: now.subtract(const Duration(hours: 2)),
      );
      final notDueRule = SyncRule(
        id: 'not_due_1',
        name: 'Recent Hourly',
        localPath: tempDir.path,
        remote: 'gdrive',
        remotePath: 'Recent',
        lastSyncTime: now.subtract(const Duration(minutes: 5)),
      );
      final manualRule = SyncRule(
        id: 'manual_1',
        name: 'Manual Only',
        localPath: tempDir.path,
        remote: 'gdrive',
        remotePath: 'Manual',
        frequency: SyncFrequency.manual,
      );

      storage.store[SyncNotifier.syncRulesStorageKey] = jsonEncode([
        dueRule.toJson(),
        notDueRule.toJson(),
        manualRule.toJson(),
      ]);

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
        ],
      );
      addTearDown(container.dispose);

      // Prepare immediate completion for the expected sync job.
      fakeRclone.progressSequences['sync_job_1'] = [
        TransferJob(
          id: 'sync_job_1',
          srcRemote: '',
          srcPath: tempDir.path,
          dstRemote: 'gdrive',
          dstPath: 'Due',
          status: TransferStatus.completed,
        ),
      ];

      final notifier = container.read(syncProvider.notifier);
      await notifier.runDueRulesOnce();

      expect(fakeRclone.startSyncCalls.length, equals(1));
      expect(fakeRclone.startSyncCalls.first['dstPath'], equals('Due'));

      final nextDue = notifier.computeNextDueAt(now);
      expect(nextDue, isNotNull);
      // Earliest next due is notDueRule (~55 min from now)
      expect(nextDue!.isAfter(now), isTrue);
      expect(
        nextDue.difference(now),
        lessThanOrEqualTo(const Duration(minutes: 56)),
      );

      final persisted = jsonDecode(
        storage.store[SyncNotifier.syncRulesStorageKey]!,
      ) as List<dynamic>;
      final persistedDue = persisted
          .cast<Map<String, dynamic>>()
          .firstWhere((e) => e['id'] == 'due_1');
      expect(persistedDue['last_status'], equals('completed'));
    });
  });
}
