import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/device_mount.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/device_mounts_service.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/widgets/file_explorer_pane_view.dart';

class _FakeRcloneMountService extends Fake implements RcloneService {
  final Map<String, Map<String, String>> configuredRemotes = {};
  final List<String> deletedRemotes = [];
  bool startTransferCalled = false;

  @override
  Future<void> setRemoteConfig({
    required String remoteName,
    required String remoteType,
    Map<String, String> options = const {},
  }) async {
    configuredRemotes[remoteName] = {'type': remoteType, ...options};
  }

  @override
  Future<void> deleteRemote(String remoteName) async {
    deletedRemotes.add(remoteName);
    configuredRemotes.remove(remoteName);
  }

  @override
  Future<StorageQuota> getRemoteAbout(String remote) async {
    return const StorageQuota(
      total: 100 * 1024 * 1024 * 1024,
      used: 40 * 1024 * 1024 * 1024,
      free: 60 * 1024 * 1024 * 1024,
    );
  }

  @override
  Future<List<CloudRemote>> listRemotes() async {
    return configuredRemotes.entries
        .map(
          (e) => CloudRemote(
            name: e.key,
            type: e.value['type'] ?? 'local',
            remote: e.value['root'],
          ),
        )
        .toList();
  }

  @override
  Future<String> exportConfigInMemory() async => '';

  @override
  Future<List<String>> loadConfigInMemory(String configContent) async => const [];
}

class _FakeSecureConfig extends Fake implements SecureConfigService {
  @override
  Future<void> saveEncryptedConfig(String config) async {}
}

class _MemoryStorage extends Fake implements FlutterSecureStorage {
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
      null;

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
  }) async {}
}

class _StubMountsService extends DeviceMountsService {
  _StubMountsService(this.nextMounts);
  List<DeviceMount> nextMounts;
  bool? lastIncludeReadOnlyAndSystem;

  @override
  Future<List<DeviceMount>> discoverMounts({
    bool includeReadOnlyAndSystem = false,
  }) async {
    lastIncludeReadOnlyAndSystem = includeReadOnlyAndSystem;
    return nextMounts;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceMountsService Platform Parsers', () {
    test('parses Linux /proc/mounts, filters virtual FS, unescapes spaces, and classifies USB/SD/SSD/HDD',
        () async {
      const procMounts = '''
/dev/nvme0n1p2 / ext4 rw,relatime 0 0
tmpfs /run tmpfs rw,nosuid 0 0
overlay /var/lib/docker/overlay2 overlay rw 0 0
/dev/nvme0n1p1 /boot/efi vfat rw 0 0
/dev/loop0 /snap/core22/100 squashfs ro 0 0
/dev/sda1 /run/media/user/Kingston\\040USB exfat rw,nosuid 0 0
/dev/mmcblk0p1 /run/media/user/CameraSD vfat rw 0 0
/dev/sdb1 /mnt/DataSSD ext4 rw 0 0
/dev/sdc1 /mnt/ArchiveHDD fuseblk rw 0 0
''';

      final sysfs = <String, String>{
        '/sys/block/nvme0n1/removable': '0',
        '/sys/block/nvme0n1/queue/rotational': '0',
        '/sys/block/sda/removable': '1',
        '/sys/block/sda/queue/rotational': '1',
        '/sys/block/sdb/removable': '0',
        '/sys/block/sdb/queue/rotational': '0',
        '/sys/block/sdc/removable': '0',
        '/sys/block/sdc/queue/rotational': '1',
      };

      final service = DeviceMountsService(
        platformOverride: 'linux',
        readLinuxMountInfo: () async => '',
        readLinuxMounts: () async => procMounts,
        readSysfsFile: (path) async => sysfs[path],
        isDirectory: (_) => true,
        isWritable: (_) async => true,
      );

      final mounts = await service.discoverMounts();
      expect(mounts.map((m) => m.mountPath).toList(), [
        '/',
        '/run/media/user/Kingston USB',
        '/run/media/user/CameraSD',
        '/mnt/DataSSD',
        '/mnt/ArchiveHDD',
      ]);

      expect(mounts[0].kind, DeviceMountKind.internal);
      expect(mounts[1].kind, DeviceMountKind.usb);
      expect(mounts[1].label, 'Kingston USB');
      expect(mounts[2].kind, DeviceMountKind.sdCard);
      expect(mounts[3].kind, DeviceMountKind.ssd);
      expect(mounts[4].kind, DeviceMountKind.hdd);
    });

    test(
        'deduplicates Bazzite/Distrobox mountinfo to Home + SSD500 by default and reveals read-only when enabled',
        () async {
      const mountInfo = '''
101 1 0:30 /root / ro,relatime shared:1 - btrfs /dev/nvme0n1p3 rw,compress=zstd:1
102 101 0:30 /home/chronus /var/home/chronus rw,relatime shared:2 - btrfs /dev/nvme0n1p3 rw
103 101 0:30 /home/chronus /home/chronus rw,relatime shared:3 - btrfs /dev/nvme0n1p3 rw
104 101 0:30 /var/mnt /var/mnt rw,relatime shared:4 - btrfs /dev/nvme0n1p3 rw
105 101 0:30 /etc/host.conf /etc/host.conf rw,relatime shared:5 - btrfs /dev/nvme0n1p3 rw
106 101 0:30 /etc/machine-id /etc/machine-id ro,relatime shared:6 - btrfs /dev/nvme0n1p3 rw
107 101 0:30 /var/log/journal /var/log/journal rw,relatime shared:7 - btrfs /dev/nvme0n1p3 rw
108 101 0:30 /var/lib/systemd/coredump /var/lib/systemd/coredump rw,relatime shared:8 - btrfs /dev/nvme0n1p3 rw
109 101 0:30 /overlay /var/home/chronus/.local/share/containers/storage/overlay rw,relatime - btrfs /dev/nvme0n1p3 rw
110 101 8:1 / /run/media/system/SSD500 rw,nosuid,nodev - ext4 /dev/sda1 rw
111 101 8:1 / /run/host/run/media/system/SSD500 rw,nosuid,nodev - ext4 /dev/sda1 rw
112 101 8:17 / /mnt/ReadOnlyBackup ro,nosuid,nodev - ext4 /dev/sdd1 ro
''';

      const nonDirs = {'/etc/host.conf', '/etc/machine-id'};
      const writablePaths = {'/home/chronus', '/var/home/chronus', '/run/media/system/SSD500'};
      final sysfs = <String, String>{
        '/sys/block/sda/removable': '0',
        '/sys/block/sda/queue/rotational': '0',
        '/sys/block/sdd/removable': '0',
        '/sys/block/sdd/queue/rotational': '1',
      };

      final service = DeviceMountsService(
        platformOverride: 'linux',
        homeDirOverride: '/home/chronus',
        readLinuxMountInfo: () async => mountInfo,
        readSysfsFile: (path) async => sysfs[path],
        isDirectory: (path) => !nonDirs.contains(path),
        isWritable: (path) async => writablePaths.contains(path),
      );

      // Default: only deduplicated actual editable disks (Home + SSD500)
      final editableMounts = await service.discoverMounts();
      expect(editableMounts.map((m) => m.mountPath).toList(), [
        '/home/chronus',
        '/run/media/system/SSD500',
      ]);
      expect(editableMounts[0].label, 'Home');
      expect(editableMounts[0].kind, DeviceMountKind.internal);
      expect(editableMounts[1].label, 'SSD500');
      expect(editableMounts[1].kind, DeviceMountKind.ssd);

      // Opt-in: includes read-only partitions, still dropping file binds and /run/host mirrors
      final allMounts = await service.discoverMounts(includeReadOnlyAndSystem: true);
      expect(allMounts.map((m) => m.mountPath).toList(), [
        '/home/chronus',
        '/run/media/system/SSD500',
        '/mnt/ReadOnlyBackup',
      ]);
      expect(allMounts[2].isReadOnly, isTrue);
      expect(allMounts[2].isEditable, isFalse);
    });

    test('parses Android listStorageVolumes MethodChannel results', () async {
      const channel = MethodChannel('test/storage_mounts');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'listStorageVolumes') {
          return [
            {
              'label': 'Internal shared storage',
              'mountPath': '/storage/emulated/0',
              'isPrimary': true,
              'isRemovable': false,
              'totalBytes': 128000000000,
              'freeBytes': 32000000000,
            },
            {
              'label': 'USB Drive',
              'mountPath': '/storage/1A2B-3C4D',
              'isPrimary': false,
              'isRemovable': true,
              'totalBytes': 64000000000,
              'freeBytes': 48000000000,
            },
          ];
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = DeviceMountsService(
        platformOverride: 'android',
        androidChannel: channel,
      );
      final mounts = await service.discoverMounts();

      expect(mounts, hasLength(2));
      expect(mounts[0].kind, DeviceMountKind.internal);
      expect(mounts[0].quota?.total, 128000000000);
      expect(mounts[1].kind, DeviceMountKind.usb);
      expect(mounts[1].mountPath, '/storage/1A2B-3C4D');
    });
  });

  group('DeviceMountsNotifier, CloudAccountsNotifier & FileOpenerService', () {
    test('registers mounts in RAM, cleans unplugged mounts, and keeps CloudAccounts clean',
        () async {
      final rclone = _FakeRcloneMountService();
      await rclone.setRemoteConfig(
        remoteName: 'MyDrive',
        remoteType: 'drive',
      );

      final stubMounts = _StubMountsService([
        const DeviceMount(
          id: '/mnt/usb',
          remoteName: '${kDeviceMountRemotePrefix}usb',
          label: 'USB',
          mountPath: '/mnt/usb',
          kind: DeviceMountKind.usb,
          isRemovable: true,
        ),
      ]);

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(rclone),
          secureConfigServiceProvider.overrideWithValue(_FakeSecureConfig()),
          settingsStorageProvider.overrideWithValue(_MemoryStorage()),
          deviceMountsServiceProvider.overrideWithValue(stubMounts),
        ],
      );
      addTearDown(container.dispose);

      await container.read(deviceMountsProvider.notifier).refresh();
      await container.read(cloudAccountsProvider.notifier).loadRemotes();

      expect(
        rclone.configuredRemotes['${kDeviceMountRemotePrefix}usb']?['root'],
        '/mnt/usb',
      );
      expect(
        container.read(cloudAccountsProvider).remotes.map((r) => r.name).toList(),
        ['MyDrive'],
      );

      // Unplug USB and refresh -> stale ephemeral remote removed
      stubMounts.nextMounts = const [];
      await container.read(deviceMountsProvider.notifier).refresh();
      expect(
        rclone.deletedRemotes,
        contains('${kDeviceMountRemotePrefix}usb'),
      );

      // Toggling showAllDeviceMounts in Settings propagates to discoverMounts
      await container.read(settingsProvider.notifier).setShowAllDeviceMounts(true);
      await Future<void>.delayed(Duration.zero);
      expect(stubMounts.lastIncludeReadOnlyAndSystem, isTrue);
    });

    test('FileOpenerService opens files on mounted disks directly in-place', () async {
      final tempDir = Directory.systemTemp.createTempSync('unifycloud_mount_open_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final usbFile = File(p.join(tempDir.path, 'video.mp4'))..writeAsBytesSync([1, 2, 3]);

      final openedPaths = <String>[];
      final rclone = _FakeRcloneMountService();
      final stubMounts = _StubMountsService([
        DeviceMount(
          id: tempDir.path,
          remoteName: '${kDeviceMountRemotePrefix}usb',
          label: 'USB',
          mountPath: tempDir.path,
          kind: DeviceMountKind.usb,
          isRemovable: true,
        ),
      ]);

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(rclone),
          deviceMountsServiceProvider.overrideWithValue(stubMounts),
        ],
      );
      addTearDown(container.dispose);

      await container.read(deviceMountsProvider.notifier).refresh();

      late FileOpenerService opener;
      final testContainer = ProviderContainer(
        parent: container,
        overrides: [
          fileOpenerServiceProvider.overrideWith(
            (ref) => opener = FileOpenerService(
              rcloneService: rclone,
              ref: ref,
              openFile: (path) async {
                openedPaths.add(path);
                return OpenResult();
              },
            ),
          ),
        ],
      );
      addTearDown(testContainer.dispose);
      testContainer.read(fileOpenerServiceProvider);

      await opener.openCloudItem(
        item: const CloudItem(
          name: 'video.mp4',
          path: 'video.mp4',
          isDir: false,
          size: 3,
        ),
        remote: '${kDeviceMountRemotePrefix}usb',
        currentPath: '',
      );

      expect(openedPaths, [usbFile.path]);
      expect(rclone.startTransferCalled, isFalse);
    });
  });

  group('HomeScreen & FileExplorerPaneView Device Disks UI', () {
    testWidgets('HomeScreen displays Device Disks and Explorer chooser lists them',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final rclone = _FakeRcloneMountService();
      final stubMounts = _StubMountsService([
        const DeviceMount(
          id: '/run/media/user/USBDrive',
          remoteName: '${kDeviceMountRemotePrefix}usbdrive',
          label: 'USBDrive',
          mountPath: '/run/media/user/USBDrive',
          kind: DeviceMountKind.usb,
          isRemovable: true,
          quota: StorageQuota(total: 1000, used: 250, free: 750),
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(rclone),
            secureConfigServiceProvider.overrideWithValue(_FakeSecureConfig()),
            settingsStorageProvider.overrideWithValue(_MemoryStorage()),
            deviceMountsServiceProvider.overrideWithValue(stubMounts),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Device Disks (1)'), findsOneWidget);
      expect(find.text('USBDrive'), findsOneWidget);
      expect(find.text('/run/media/user/USBDrive'), findsOneWidget);
      expect(find.text('USB'), findsOneWidget);

      // Prominent Refresh device disks button is visible and triggers refresh
      final refreshDisksBtn =
          find.byKey(const ValueKey('home_refresh_device_disks_button'));
      expect(refreshDisksBtn, findsOneWidget);
      expect(find.text('Refresh device disks'), findsOneWidget);
      await tester.ensureVisible(refreshDisksBtn);
      await tester.pumpAndSettle();
      await tester.tap(refreshDisksBtn);
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(rclone),
            secureConfigServiceProvider.overrideWithValue(_FakeSecureConfig()),
            settingsStorageProvider.overrideWithValue(_MemoryStorage()),
            deviceMountsServiceProvider.overrideWithValue(stubMounts),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              body: FileExplorerPaneView(provider: fileExplorerProvider),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('disk_chooser_button')));
      await tester.pumpAndSettle();
      expect(find.text('Device Disks'), findsOneWidget);
      expect(find.text('USBDrive'), findsWidgets);
    });

    testWidgets(
        'Default unmocked DeviceMountsService stays hermetic under FLUTTER_TEST and allows HomeScreen pumpAndSettle to finish cleanly',
        (tester) async {
      final defaultService = DeviceMountsService();
      final discovered = await defaultService.discoverMounts(
        includeReadOnlyAndSystem: true,
      );
      expect(discovered, isEmpty);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudAccountsProvider.overrideWith(
              _EmptyAccountsNotifier.new,
            ),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: HomeScreen(),
          ),
        ),
      );
      // Must settle without timing out on Isolate.run(/proc/mounts)
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(find.text('Device Disks (0)'), findsOneWidget);
    });
  });
}

class _EmptyAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  @override
  CloudAccountsState build() => const CloudAccountsState();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
