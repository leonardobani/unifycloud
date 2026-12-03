// ignore_for_file: deprecated_member_use

import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/legacy.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/background_service.dart';
import 'package:unifycloud/src/services/desktop_autostart_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/tray_service.dart';
import 'package:window_manager/legacy.dart';

class FakeBackgroundService extends AppBackgroundService {
  int progressNotificationCount = 0;
  int idleNotificationCount = 0;
  int lastActiveCount = 0;
  double lastSpeed = 0.0;
  int lastPercentage = 0;
  String lastFormattedSpeed = '';

  @override
  bool get isSupported => true;

  @override
  Future<void> notifyTransferProgress({
    required int activeCount,
    required double totalSpeed,
    required int averagePercentage,
    required String formattedSpeed,
    String? customTitle,
    Locale? locale,
  }) async {
    progressNotificationCount++;
    lastActiveCount = activeCount;
    lastSpeed = totalSpeed;
    lastPercentage = averagePercentage;
    lastFormattedSpeed = formattedSpeed;
  }

  @override
  Future<void> notifyTransfersIdle({Locale? locale}) async {
    idleNotificationCount++;
  }
}

class FakeRcloneService extends RcloneService {
  FakeRcloneService() : super();
  List<TransferJob> mockTransfers = [];

  @override
  Future<List<TransferJob>> getAllTransfers() async => mockTransfers;
}

class _FakeTrayManager extends Fake implements TrayManager {
  final List<TrayListener> listeners = [];
  String? lastIcon;
  String? lastToolTip;
  Menu? lastMenu;
  int popUpCalls = 0;

  @override
  void addListener(TrayListener listener) => listeners.add(listener);

  @override
  void removeListener(TrayListener listener) => listeners.remove(listener);

  @override
  Future<void> setIcon(
    String iconPath, {
    bool isTemplate = false,
    TrayIconPosition iconPosition = TrayIconPosition.left,
    int iconSize = 18,
  }) async {
    lastIcon = iconPath;
  }

  @override
  Future<void> setToolTip(String toolTip) async {
    lastToolTip = toolTip;
  }

  @override
  Future<void> setContextMenu(Menu menu) async {
    lastMenu = menu;
  }

  @override
  Future<void> popUpContextMenu({bool bringAppToFront = false}) async {
    popUpCalls++;
  }
}

class _FakeWindowManager extends Fake implements WindowManager {
  final List<WindowListener> _listeners = [];
  bool initialized = false;
  bool preventClose = false;
  bool visible = false;
  int showCalls = 0;
  int focusCalls = 0;
  int hideCalls = 0;
  int destroyCalls = 0;

  @override
  Future<void> ensureInitialized() async {
    initialized = true;
  }

  @override
  void addListener(WindowListener listener) => _listeners.add(listener);

  @override
  void removeListener(WindowListener listener) => _listeners.remove(listener);

  @override
  Future<void> setPreventClose(bool isPreventClose) async {
    preventClose = isPreventClose;
  }

  @override
  Future<bool> isVisible() async => visible;

  @override
  Future<void> show({bool inactive = false}) async {
    visible = true;
    showCalls++;
  }

  @override
  Future<void> focus() async {
    focusCalls++;
  }

  @override
  Future<void> hide() async {
    visible = false;
    hideCalls++;
  }

  @override
  Future<void> destroy() async {
    destroyCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopAutostartService Tests', () {
    late Directory tempDir;
    late DesktopAutostartService autostartService;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('unifycloud_autostart_test_');
      autostartService = DesktopAutostartService(
        customAutostartDirPath: '${tempDir.path}/nested/autostart',
        customExecutablePath: '/usr/bin/unifycloud',
      );
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('isAutostartEnabled returns false initially when desktop file does not exist', () async {
      expect(await autostartService.isAutostartEnabled(), isFalse);
      // Disabling when absent still succeeds cleanly
      expect(await autostartService.setAutostartEnabled(false), isTrue);
    });

    test('setAutostartEnabled(true) creates parent dirs and .desktop file, then (false) deletes it', () async {
      expect(await autostartService.setAutostartEnabled(true), isTrue);

      final file = autostartService.desktopEntryFile;
      expect(file.existsSync(), isTrue);

      final content = file.readAsStringSync();
      expect(content, contains('[Desktop Entry]'));
      expect(content, contains('Name=UnifyCloud'));
      expect(content, contains('Exec="/usr/bin/unifycloud" --background'));
      expect(content, contains('Icon=dev.leonardobani.unifycloud'));
      expect(content, contains('X-GNOME-Autostart-enabled=true'));
      expect(await autostartService.isAutostartEnabled(), isTrue);

      expect(await autostartService.setAutostartEnabled(false), isTrue);
      expect(file.existsSync(), isFalse);
      expect(await autostartService.isAutostartEnabled(), isFalse);
    });

    test('setAutostartEnabled returns false cleanly if parent path is blocked by a file', () async {
      final blockingFile = File('${tempDir.path}/not_a_dir')..writeAsStringSync('x');
      final badService = DesktopAutostartService(
        customAutostartDirPath: '${blockingFile.path}/autostart',
        customExecutablePath: '/usr/bin/unifycloud',
      );
      expect(await badService.setAutostartEnabled(true), isFalse);
    });

    test('escapeDesktopExecArg escapes quotes, backslashes, dollar signs, and percent signs', () {
      final escaped = DesktopAutostartService.escapeDesktopExecArg(
        r'/opt/My "App" $HOME/100%\unifycloud',
      );
      expect(escaped, contains(r'\"App\"'));
      expect(escaped, contains(r'\$HOME'));
      expect(escaped, contains('100%%'));
      expect(escaped, contains(r'\\unifycloud'));
    });
  });

  group('TrayService Lifecycle & Interaction Tests', () {
    test('initializes tray, updates tooltip/menu, toggles visibility, handles close/quit, and disposes', () async {
      final fakeTray = _FakeTrayManager();
      final fakeWin = _FakeWindowManager();
      int? exitCode;

      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(),
            ),
          ),
          trayServiceProvider.overrideWith((ref) {
            return TrayService.forTesting(
              ref,
              trayManager: fakeTray,
              windowManager: fakeWin,
              isSupportedOverride: () => true,
              exitHandler: (code) => exitCode = code,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      expect(tray.isInitialized, isFalse);

      await tray.initialize();
      expect(tray.isInitialized, isTrue);
      expect(fakeWin.initialized, isTrue);
      expect(fakeWin.preventClose, isTrue);
      expect(fakeWin.showCalls, equals(1));
      expect(fakeWin.focusCalls, equals(1));
      expect(fakeTray.lastIcon, equals('assets/icons/tray_icon.png'));
      expect(fakeTray.lastMenu?.items?.map((i) => i.key), containsAll(['show_window', 'hide_window', 'status', 'exit_app']));

      // Active transfer updates tooltip and status menu item
      await tray.updateTransferStatus(
        activeTransfers: 2,
        formattedSpeed: '12.5 MB/s',
      );
      expect(tray.activeTransfers, equals(2));
      expect(tray.formattedSpeed, equals('12.5 MB/s'));
      expect(fakeTray.lastToolTip, contains('2'));
      expect(fakeTray.lastToolTip, contains('12.5 MB/s'));

      // Mouse down toggles visible -> hide, then hidden -> show+focus
      expect(fakeWin.visible, isTrue);
      tray.onTrayIconMouseDown();
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isFalse);
      expect(fakeWin.hideCalls, equals(1));

      tray.onTrayIconMouseDown();
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isTrue);
      expect(fakeWin.showCalls, equals(2));
      expect(fakeWin.focusCalls, equals(2));

      // Right mouse down opens context menu
      tray.onTrayIconRightMouseDown();
      expect(fakeTray.popUpCalls, equals(1));

      // Menu item clicks
      tray.onTrayMenuItemClick(MenuItem(key: 'hide_window'));
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isFalse);

      tray.onTrayMenuItemClick(MenuItem(key: 'show_window'));
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isTrue);

      // onWindowClose hides when minimizeToTray == true
      tray.onWindowClose();
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isFalse);
      expect(exitCode, isNull);

      // onWindowClose destroys & exits when minimizeToTray == false
      await container.read(settingsProvider.notifier).setMinimizeToTray(false);
      tray.onWindowClose();
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.destroyCalls, equals(1));
      expect(exitCode, equals(0));

      // exit_app menu item also quits
      tray.onTrayMenuItemClick(MenuItem(key: 'exit_app'));
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.destroyCalls, equals(2));

      tray.dispose();
      expect(fakeTray.listeners, isEmpty);
      expect(fakeWin._listeners, isEmpty);
    });

    test('initialize(startHidden: true) hides window on startup', () async {
      final fakeTray = _FakeTrayManager();
      final fakeWin = _FakeWindowManager()..visible = true;

      final container = ProviderContainer(
        overrides: [
          trayServiceProvider.overrideWith((ref) {
            return TrayService.forTesting(
              ref,
              trayManager: fakeTray,
              windowManager: fakeWin,
              isSupportedOverride: () => true,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trayServiceProvider).initialize(startHidden: true);
      expect(fakeWin.hideCalls, equals(1));
      expect(fakeWin.showCalls, equals(0));
    });

    test('TrayService shows active sync status in tooltip and menu and coordinates with transfers', () async {
      final fakeTray = _FakeTrayManager();
      final fakeWin = _FakeWindowManager();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayManager: fakeTray,
              windowManager: fakeWin,
              isSupportedOverride: () => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();

      // Active sync shows rule name, percentage, and speed in tooltip and menu
      await tray.updateSyncStatus(
        activeSyncs: 1,
        ruleName: 'Photos Backup',
        percentage: 42,
        formattedSpeed: '3.5 MB/s',
      );
      expect(tray.activeSyncs, equals(1));
      expect(fakeTray.lastToolTip, contains('Syncing (Photos Backup • 42% • 3.5 MB/s)'));
      final syncStatusItem = fakeTray.lastMenu!.items!.firstWhere((i) => i.key == 'status');
      expect(syncStatusItem.label, contains('Photos Backup'));
      expect(syncStatusItem.label, contains('42%'));

      // Active transfer + active sync shows both; clearing transfers keeps sync visible
      await tray.updateTransferStatus(activeTransfers: 2, formattedSpeed: '1.2 MB/s');
      expect(fakeTray.lastToolTip, contains('2 active transfers'));
      expect(fakeTray.lastToolTip, contains('Photos Backup'));

      await tray.updateTransferStatus(activeTransfers: 0);
      expect(fakeTray.lastToolTip, contains('Photos Backup'));

      // Clearing sync returns tray to Idle
      await tray.updateSyncStatus(activeSyncs: 0);
      final idleItem = fakeTray.lastMenu!.items!.firstWhere((i) => i.key == 'status');
      expect(idleItem.label, contains('Idle'));
    });
  });

  group('Background Transfer & Tray Coordination Tests', () {
    test('TransferNotifier notifies AppBackgroundService and TrayService on active transfers and idle', () async {
      final fakeBg = FakeBackgroundService();
      final fakeRclone = FakeRcloneService();

      fakeRclone.mockTransfers = [
        const TransferJob(
          id: 'job-1',
          srcRemote: 'gdrive',
          srcPath: 'file1.mp4',
          dstRemote: '',
          dstPath: '/local/file1.mp4',
          status: TransferStatus.running,
          bytes: 5000000,
          totalBytes: 10000000,
          percentage: 50,
          speed: 1048576, // 1 MB/s
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          appBackgroundServiceProvider.overrideWithValue(fakeBg),
          rcloneServiceProvider.overrideWithValue(fakeRclone),
        ],
      );
      addTearDown(container.dispose);

      final transferNotifier = container.read(transferProvider.notifier);
      await transferNotifier.loadTransfers();

      expect(fakeBg.progressNotificationCount, greaterThanOrEqualTo(1));
      expect(fakeBg.lastActiveCount, equals(1));
      expect(fakeBg.lastPercentage, equals(50));
      expect(fakeBg.lastSpeed, equals(1048576.0));
      expect(fakeBg.lastFormattedSpeed, equals('1.0 MB/s'));

      final tray = container.read(trayServiceProvider);
      expect(tray.activeTransfers, equals(1));
      expect(tray.formattedSpeed, equals('1.0 MB/s'));

      fakeRclone.mockTransfers = [
        const TransferJob(
          id: 'job-1',
          srcRemote: 'gdrive',
          srcPath: 'file1.mp4',
          dstRemote: '',
          dstPath: '/local/file1.mp4',
          status: TransferStatus.completed,
          bytes: 10000000,
          totalBytes: 10000000,
          percentage: 100,
        ),
      ];

      await transferNotifier.loadTransfers();
      expect(fakeBg.idleNotificationCount, greaterThanOrEqualTo(1));
      expect(tray.activeTransfers, equals(0));
      expect(tray.formattedSpeed, isEmpty);
    });
  });
}
