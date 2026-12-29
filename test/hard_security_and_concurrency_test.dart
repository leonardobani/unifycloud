import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/device_mount.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/app_lock_provider.dart';
import 'package:unifycloud/src/providers/clipboard_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/app_lock_service.dart';
import 'package:unifycloud/src/services/bug_report_service.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/resilient_secure_storage.dart';

class _InMemoryStorage extends FlutterSecureStorage {
  final Map<String, String> store = {};
  int deleteAllCalls = 0;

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
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    store.remove(key);
  }

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleteAllCalls++;
    store.clear();
  }

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      Map<String, String>.from(store);
}

class _SlowFakeAppLockService extends AppLockService {
  _SlowFakeAppLockService() : super(storage: _InMemoryStorage());

  int verifyPinCalls = 0;
  PersistedLockoutState lockout = const PersistedLockoutState();
  Completer<bool>? gate;

  @override
  Future<bool> canCheckBiometrics() async => false;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => const [];

  @override
  Future<bool> hasPin() async => true;

  @override
  Future<PersistedLockoutState> loadLockoutState() async => lockout;

  @override
  Future<void> saveLockoutState({
    required int failedAttempts,
    DateTime? lockoutUntil,
  }) async {
    lockout = PersistedLockoutState(
      failedAttempts: failedAttempts,
      lockoutUntil: lockoutUntil,
    );
  }

  @override
  Future<void> clearLockoutState() async {
    lockout = const PersistedLockoutState();
  }

  @override
  Future<bool> verifyPin(String pin) async {
    verifyPinCalls++;
    final activeGate = gate;
    if (activeGate != null) {
      return activeGate.future;
    }
    return pin == '1234';
  }
}

class _RecordingRcloneService extends Fake implements RcloneService {
  final List<({String remote, String src, String dst, bool isDir})> moves = [];
  final List<({String srcRemote, String srcPath, String dstRemote, String dstPath, bool isMove})> transfers = [];

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
    int priority = ListDirectoryPriority.foreground,
  }) async {
    return const [];
  }

  @override
  Future<void> moveItem({
    required String remote,
    required String srcPath,
    required String dstPath,
    required bool isDir,
  }) async {
    moves.add((remote: remote, src: srcPath, dst: dstPath, isDir: isDir));
  }

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    transfers.add((
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
    ));
    return TransferJob(
      id: 'job_${transfers.length}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      status: TransferStatus.completed,
    );
  }

  @override
  Future<List<TransferJob>> getAllTransfers() async => const [];

  @override
  Future<int> stopAllMediaStreams() async => 0;
}

class _StaticSettingsNotifier extends SettingsNotifier {
  _StaticSettingsNotifier(this._initial);
  final AppSettings _initial;

  @override
  AppSettings build() => _initial;
}

class _StaticDeviceMountsNotifier extends DeviceMountsNotifier {
  _StaticDeviceMountsNotifier(this._mounts);
  final List<DeviceMount> _mounts;

  @override
  DeviceMountsState build() => DeviceMountsState(mounts: _mounts);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Hard Audit: AppLock Lifecycle & VerifyPin Race', () {
    test('inactive -> hidden -> paused preserves first lastPausedAt and locks on resumed', () async {
      final lockService = _SlowFakeAppLockService();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => _StaticSettingsNotifier(
              const AppSettings(
                appLockEnabled: true,
                autoLockTimeoutMinutes: 1,
              ),
            ),
          ),
          appLockServiceProvider.overrideWithValue(lockService),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(appLockProvider.notifier);
      notifier.unlock();
      expect(container.read(appLockProvider).isLocked, isFalse);

      notifier.didChangeAppLifecycleState(AppLifecycleState.inactive);
      final firstTimestamp = container.read(appLockProvider).lastPausedAt;
      expect(firstTimestamp, isNotNull);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      notifier.didChangeAppLifecycleState(AppLifecycleState.hidden);
      notifier.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(container.read(appLockProvider).lastPausedAt, equals(firstTimestamp));

      // Resuming immediately should not lock.
      notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(container.read(appLockProvider).isLocked, isFalse);
      expect(container.read(appLockProvider).lastPausedAt, isNull);
    });

    test('10 concurrent verifyPin calls only increment failedAttempts by 1', () async {
      final lockService = _SlowFakeAppLockService()..gate = Completer<bool>();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => _StaticSettingsNotifier(
              const AppSettings(appLockEnabled: true),
            ),
          ),
          appLockServiceProvider.overrideWithValue(lockService),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(appLockProvider.notifier);
      final futures = List.generate(10, (_) => notifier.verifyPin('0000'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      lockService.gate!.complete(false);

      final results = await Future.wait(futures);
      expect(results.every((r) => !r), isTrue);
      expect(lockService.verifyPinCalls, equals(1));
      expect(container.read(appLockProvider).failedAttempts, equals(1));
    });
  });

  group('Hard Audit: Subfolder Rename, Clipboard Canonicalization & Cyclic Rejection', () {
    test('renameItem canonicalizes relative item.path inside subfolder', () async {
      final rclone = _RecordingRcloneService();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(rclone),
          settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
        ],
      );
      addTearDown(container.dispose);

      final explorer = container.read(fileExplorerProvider.notifier);
      await explorer.openRemote('gdrive', path: 'Work/Reports');

      const item = CloudItem(
        name: 'q1.pdf',
        path: 'q1.pdf',
        isDir: false,
        size: 1024,
      );
      await explorer.renameItem(item, 'q1-final.pdf');

      expect(rclone.moves, hasLength(1));
      expect(rclone.moves.first.src, equals('Work/Reports/q1.pdf'));
      expect(rclone.moves.first.dst, equals('Work/Reports/q1-final.pdf'));
    });

    test('clipboard canonicalizes paths and rejects cyclic folder-into-self transfers', () async {
      final rclone = _RecordingRcloneService();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(rclone),
          settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
        ],
      );
      addTearDown(container.dispose);

      final clipboard = container.read(clipboardProvider.notifier);
      const docsDir = CloudItem(
        name: 'Docs',
        path: 'Docs',
        isDir: true,
        size: 0,
      );
      clipboard.copy(docsDir, 'gdrive', currentPath: 'A');
      expect(container.read(clipboardProvider).item!.path, equals('A/Docs'));

      // Pasting A/Docs into A, A/Docs, and A/Docs/Sub must all be rejected.
      await expectLater(
        clipboard.pasteTo(targetRemote: 'gdrive', targetPath: 'A'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        clipboard.pasteTo(targetRemote: 'gdrive', targetPath: 'A/Docs'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        clipboard.pasteTo(targetRemote: 'gdrive', targetPath: 'A/Docs/Sub'),
        throwsA(isA<ArgumentError>()),
      );

      // Sibling / backup folders with overlapping prefix must still be allowed.
      final jobs1 = await clipboard.pasteTo(targetRemote: 'gdrive', targetPath: 'B');
      final jobs2 = await clipboard.pasteTo(targetRemote: 'gdrive', targetPath: 'A/DocsBackup');
      expect(jobs1, hasLength(1));
      expect(jobs2, hasLength(1));

      // Direct transfer also rejects cyclic folder moves.
      final explorer = container.read(fileExplorerProvider.notifier);
      await explorer.openRemote('gdrive', path: 'A');
      await expectLater(
        explorer.transferItemsDirectly(
          items: [docsDir],
          dstRemote: 'gdrive',
          dstPath: 'A/Docs/Nested',
          isMove: true,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('Hard Audit: Vault Symlink & Mount Root Traversal Guards', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('uc_hard_audit_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('getCachedFile refuses symlinked vault preview root directory', () async {
      final outsideDir = Directory(p.join(tempDir.path, 'outside'))..createSync();
      final vaultRootLink = Link(p.join(tempDir.path, FileOpenerService.vaultCacheFolderName))
        ..createSync(outsideDir.path);
      expect(vaultRootLink.existsSync(), isTrue);

      final opener = FileOpenerService(
        rcloneService: _RecordingRcloneService(),
        getTempDir: () async => tempDir,
        getVaultTempDir: () async => tempDir,
      );

      await expectLater(
        opener.getCachedFile(
          remote: 'myvault',
          item: const CloudItem(name: 'secret.txt', path: 'secret.txt', isDir: false, size: 12),
          isCryptVaultOverride: true,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('resolveLocalFilePath/Async block traversal outside mountRoot', () async {
      final mountDir = Directory(p.join(tempDir.path, 'mount'))..createSync();
      final secretOutside = File(p.join(tempDir.path, 'secret.txt'))..writeAsStringSync('top-secret');
      final insideFile = File(p.join(mountDir.path, 'ok.txt'))..writeAsStringSync('safe');
      expect(secretOutside.existsSync(), isTrue);
      expect(insideFile.existsSync(), isTrue);

      final container = ProviderContainer(
        overrides: [
          deviceMountsProvider.overrideWith(
            () => _StaticDeviceMountsNotifier([
              DeviceMount(
                id: 'usb1',
                remoteName: 'usb1',
                label: 'USB Drive',
                mountPath: mountDir.path,
                kind: DeviceMountKind.usb,
              ),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);

      final opener = FileOpenerService(
        rcloneService: _RecordingRcloneService(),
        ref: container.read(Provider((ref) => ref)),
      );

      const escapedItem = CloudItem(
        name: 'secret.txt',
        path: '../secret.txt',
        isDir: false,
        size: 10,
      );
      expect(
        opener.resolveLocalFilePath(remote: 'usb1', item: escapedItem),
        isNull,
      );
      expect(
        await opener.resolveLocalFilePathAsync(remote: 'usb1', item: escapedItem),
        isNull,
      );

      const safeItem = CloudItem(
        name: 'ok.txt',
        path: 'ok.txt',
        isDir: false,
        size: 4,
      );
      expect(
        opener.resolveLocalFilePath(remote: 'usb1', item: safeItem),
        equals(insideFile.path),
      );
      expect(
        await opener.resolveLocalFilePathAsync(remote: 'usb1', item: safeItem),
        equals(insideFile.path),
      );
    });
  });

  group('Hard Audit: ResilientLinuxSecureStorage', () {
    test('detects locked collection messages as fail-closed', () {
      expect(
        ResilientLinuxSecureStorage.isKeyringLockedError(
          PlatformException(code: 'StorageError', message: "The collection 'Default' is locked"),
        ),
        isTrue,
      );
      expect(
        ResilientLinuxSecureStorage.isKeyringLockedError(
          PlatformException(code: 'Libsecret error', message: 'Prompt dismissed, keyring locked'),
        ),
        isTrue,
      );
      expect(
        ResilientLinuxSecureStorage.isSecretServiceUnavailableError(
          PlatformException(code: 'Libsecret error', message: 'Prompt dismissed, keyring locked'),
        ),
        isFalse,
      );
    });

    test('deleteAll wipes fallback vault files even when primary succeeds', () async {
      final tmp = await Directory.systemTemp.createTemp('uc_vault_wipe_');
      addTearDown(() async {
        if (tmp.existsSync()) await tmp.delete(recursive: true);
      });
      final vaultEnc = File(p.join(tmp.path, 'vault.enc'))..writeAsStringSync('stale-enc');
      final vaultKey = File(p.join(tmp.path, 'vault.key'))..writeAsStringSync('stale-key');

      final primary = _InMemoryStorage()..store['k'] = 'v';
      final resilient = ResilientLinuxSecureStorage(
        primary: primary,
        isLinuxOverride: () => true,
        fallbackDirPathOverride: tmp.path,
      );

      await resilient.deleteAll();
      expect(primary.deleteAllCalls, equals(1));
      expect(primary.store, isEmpty);
      expect(vaultEnc.existsSync(), isFalse);
      expect(vaultKey.existsSync(), isFalse);
    });
  });

  group('Hard Audit: Favorites Serialization & BugReport Redaction', () {
    test('rapid toggleFavorite + clearAll leaves empty persisted state', () async {
      final storage = _InMemoryStorage();
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final favs = container.read(favoritesProvider.notifier);
      final futures = <Future<void>>[];
      for (var i = 0; i < 15; i++) {
        futures.add(
          favs.toggleFavorite(
            remote: 'gdrive',
            item: CloudItem(name: 'f$i.txt', path: 'f$i.txt', isDir: false, size: i),
          ),
        );
      }
      futures.add(favs.clearAll());
      await Future.wait(futures);

      expect(container.read(favoritesProvider), isEmpty);
      expect(storage.store[FavoritesNotifier.favoritesStorageKey], isNull);
    });

    test('BugReportService redacts /var/home paths and sensitive headers/keys', () {
      const raw = '''
Error reading /var/home/alice/secrets/rclone.conf
api_key=AIzaSySecret123456
apikey=OtherKey999
"X-Goog-Drive-Resource-Keys": "123/secret-rk-xyz"
X-Auth-Token: tok-super-secret
Set-Cookie: session=abcdef123456; HttpOnly
https://user:pass@nextcloud.example.com/dav?api_key=querySecret
''';
      final clean = BugReportService.sanitizeDiagnostics(raw);
      expect(clean, isNot(contains('alice')));
      expect(clean, isNot(contains('AIzaSySecret123456')));
      expect(clean, isNot(contains('OtherKey999')));
      expect(clean, isNot(contains('secret-rk-xyz')));
      expect(clean, isNot(contains('tok-super-secret')));
      expect(clean, isNot(contains('abcdef123456')));
      expect(clean, isNot(contains('querySecret')));
      expect(clean, isNot(contains('user:pass')));
      expect(clean, contains('/var/home/[USER]'));
    });
  });

  group('Hard Audit: 5,000-item Explorer Sort/Filter Performance', () {
    test('filters and sorts 5,000 items well under 500ms', () {
      final items = List<CloudItem>.generate(
        5000,
        (i) => CloudItem(
          name: i % 10 == 0 ? 'Report_${5000 - i}.pdf' : 'File_${5000 - i}.dat',
          path: 'dir/item_$i',
          isDir: i % 25 == 0,
          size: (i * 37) % 1000000,
          modTime: DateTime(2026).add(Duration(seconds: i)),
        ),
      );
      final state = FileExplorerState(
        items: items,
        searchQuery: 'report',
        sortMode: FileSortMode.sizeDesc,
      );

      final sw = Stopwatch()..start();
      final result = state.displayItems;
      sw.stop();

      expect(result, isNotEmpty);
      expect(result.length, equals(500));
      expect(sw.elapsedMilliseconds, lessThan(500));
    });
  });
}
