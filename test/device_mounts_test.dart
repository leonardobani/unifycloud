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

  @override
  Future<List<DeviceMount>> discoverMounts() async => nextMounts;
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
        readLinuxMounts: () async => procMounts,
        readSysfsFile: (path) async => sysfs[path],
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
  });
}
