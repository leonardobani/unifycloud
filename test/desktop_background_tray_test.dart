// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/background_service.dart';
import 'package:unifycloud/src/services/desktop_autostart_service.dart';
import 'package:unifycloud/src/services/linux_tray_ipc_client.dart';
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

class _FakeTrayBackend implements TrayBackend {
  String? identifier;
  String? iconAssetPath;
  bool? isIconTemplate;
  String? lastTooltip;
  ContextMenuTrigger? menuTrigger;
  List<TrayMenuEntry>? lastMenu;
  int initializeCalls = 0;
  int setTooltipCalls = 0;
  int setMenuCalls = 0;
  int openContextMenuCalls = 0;
  int disposeCalls = 0;
  void Function(TrayEventKind event)? onTrayEvent;
  void Function(String menuItemKey)? onMenuItemClick;

  @override
  Future<void> initialize({
    required String identifier,
    required String iconAssetPath,
    required bool isIconTemplate,
    required String tooltip,
    required ContextMenuTrigger menuTrigger,
    required List<TrayMenuEntry> initialMenu,
    required void Function(TrayEventKind event) onTrayEvent,
    required void Function(String menuItemKey) onMenuItemClick,
  }) async {
    initializeCalls++;
    this.identifier = identifier;
    this.iconAssetPath = iconAssetPath;
    this.isIconTemplate = isIconTemplate;
    lastTooltip = tooltip;
    this.menuTrigger = menuTrigger;
    lastMenu = List<TrayMenuEntry>.unmodifiable(initialMenu);
    this.onTrayEvent = onTrayEvent;
    this.onMenuItemClick = onMenuItemClick;
  }

  @override
  Future<void> setTooltip(String tooltip) async {
    setTooltipCalls++;
    lastTooltip = tooltip;
  }

  @override
  Future<void> setMenu(List<TrayMenuEntry> entries) async {
    setMenuCalls++;
    lastMenu = List<TrayMenuEntry>.unmodifiable(entries);
  }

  @override
  Future<void> openContextMenu() async {
    openContextMenuCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

class _FakeWindowManager extends Fake implements WindowManager {
  final List<WindowListener> _listeners = [];
  bool initialized = false;
  bool preventClose = false;
  bool visible = false;
  bool minimized = false;
  bool focused = false;
  int showCalls = 0;
  int focusCalls = 0;
  int hideCalls = 0;
  int restoreCalls = 0;
  int destroyCalls = 0;
  TitleBarStyle? lastTitleBarStyle;
  bool? lastWindowButtonVisibility;
  int setTitleBarStyleCalls = 0;
  bool? titleBarStyleAppliedBeforeFirstShow;

  @override
  Future<void> setTitleBarStyle(
    TitleBarStyle titleBarStyle, {
    bool windowButtonVisibility = true,
  }) async {
    lastTitleBarStyle = titleBarStyle;
    lastWindowButtonVisibility = windowButtonVisibility;
    setTitleBarStyleCalls++;
    titleBarStyleAppliedBeforeFirstShow ??= showCalls == 0;
  }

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
  Future<bool> isMinimized() async => minimized;

  @override
  Future<bool> isFocused() async => focused;

  @override
  Future<void> restore() async {
    minimized = false;
    restoreCalls++;
  }

  @override
  Future<void> show({bool inactive = false}) async {
    visible = true;
    minimized = false;
    focused = !inactive;
    showCalls++;
  }

  @override
  Future<void> focus() async {
    focused = true;
    focusCalls++;
  }

  @override
  Future<void> hide() async {
    visible = false;
    focused = false;
    hideCalls++;
  }

  @override
  Future<void> destroy() async {
    destroyCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Monochrome Tray Icon Asset Tests', () {
    test('assets/icons/tray_icon.png is 192x192 monochrome white RGBA matching Android notification icon', () async {
      final file = File('assets/icons/tray_icon.png');
      expect(file.existsSync(), isTrue);
      final codec = await instantiateImageCodec(await file.readAsBytes());
      final frame = await codec.getNextFrame();
      final image = frame.image;
      expect(image.width, equals(192));
      expect(image.height, equals(192));

      final byteData = await image.toByteData();
      expect(byteData, isNotNull);
      // Top-left corner (0, 0) is transparent
      expect(byteData!.getUint8(3), equals(0));
      // Folder body pixel (64, 60) is opaque pure white (#FFFFFF)
      const bodyOffset = (60 * 192 + 64) * 4;
      expect(byteData.getUint8(bodyOffset), equals(255));
      expect(byteData.getUint8(bodyOffset + 1), equals(255));
      expect(byteData.getUint8(bodyOffset + 2), equals(255));
      expect(byteData.getUint8(bodyOffset + 3), equals(255));
      // Cloud cutout interior pixel (128, 108) is transparent
      const cloudCutoutOffset = (108 * 192 + 128) * 4;
      expect(byteData.getUint8(cloudCutoutOffset + 3), equals(0));
    });
  });

  group('DesktopAutostartService Tests', () {
    late Directory tempDir;
    late DesktopAutostartService autostartService;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('unifycloud_autostart_test_');
      autostartService = DesktopAutostartService(
        customAutostartDirPath: '${tempDir.path}/nested/autostart',
        customExecutablePath: '/usr/bin/unifycloud',
        platformOverride: DesktopAutostartPlatform.linux,
        flatpakOverride: false,
      );
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('default instance disables itself under FLUTTER_TEST so tests never touch user autostart', () {
      final guarded = DesktopAutostartService(
        environmentOverride: const {'FLUTTER_TEST': 'true', 'HOME': '/tmp'},
      );
      expect(guarded.isSupported, isFalse);
    });

    test('isAutostartEnabled returns false initially when desktop file does not exist', () async {
      expect(await autostartService.isAutostartEnabled(), isFalse);
      expect(await autostartService.setAutostartEnabled(false), isTrue);
    });

    test('setAutostartEnabled(true) creates .desktop file, removes legacy file, and (false) deletes it', () async {
      final legacyFile = File(
        '${tempDir.path}/nested/autostart/${DesktopAutostartService.legacyDesktopFileName}',
      )..createSync(recursive: true)
        ..writeAsStringSync('[Desktop Entry]\nExec=/old/unifycloud\n');

      expect(await autostartService.setAutostartEnabled(true), isTrue);

      final file = autostartService.desktopEntryFile;
      expect(file.existsSync(), isTrue);
      expect(legacyFile.existsSync(), isFalse);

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

    test('AppImage resolves APPIMAGE env path instead of ephemeral mount path', () async {
      final appImageService = DesktopAutostartService(
        customAutostartDirPath: '${tempDir.path}/appimage/autostart',
        platformOverride: DesktopAutostartPlatform.linux,
        flatpakOverride: false,
        environmentOverride: const {
          'APPIMAGE': '/home/user/Applications/UnifyCloud.AppImage',
        },
      );
      expect(
        appImageService.executablePath,
        equals('/home/user/Applications/UnifyCloud.AppImage'),
      );
      expect(await appImageService.setAutostartEnabled(true), isTrue);
      expect(
        appImageService.desktopEntryFile.readAsStringSync(),
        contains('Exec="/home/user/Applications/UnifyCloud.AppImage" --background'),
      );
    });

    test('parseDesktopEntryEnabled rejects Hidden=true, disabled GNOME flag, flutter_tester, and /app paths', () {
      expect(
        DesktopAutostartService.parseDesktopEntryEnabled(
          '[Desktop Entry]\nExec="/usr/bin/unifycloud" --background\nHidden=true\n',
        ),
        isFalse,
      );
      expect(
        DesktopAutostartService.parseDesktopEntryEnabled(
          '[Desktop Entry]\nExec="/usr/bin/unifycloud" --background\nX-GNOME-Autostart-enabled=false\n',
        ),
        isFalse,
      );
      expect(
        DesktopAutostartService.parseDesktopEntryEnabled(
          '[Desktop Entry]\nExec="/home/user/flutter/bin/flutter_tester" --background\n',
        ),
        isFalse,
      );
      expect(
        DesktopAutostartService.parseDesktopEntryEnabled(
          '[Desktop Entry]\nExec="/app/dev.leonardobani.unifycloud/unifycloud" --background\n',
        ),
        isFalse,
      );
      expect(
        DesktopAutostartService.parseDesktopEntryEnabled(
          '[Desktop Entry]\nExec=flatpak run --command=unifycloud dev.leonardobani.unifycloud --background\n',
          isFlatpakEntry: true,
        ),
        isTrue,
      );
    });

    test('Flatpak uses Background Portal, cleans up stale sandbox desktop entry, and checks host HOME', () async {
      final fakeHome = Directory('${tempDir.path}/fake_home')..createSync();
      final hostAutostart = Directory('${fakeHome.path}/.config/autostart')
        ..createSync(recursive: true);
      final sandboxXdg = Directory('${fakeHome.path}/.var/app/dev.leonardobani.unifycloud/config/autostart')
        ..createSync(recursive: true);
      final staleSandboxFile = File('${sandboxXdg.path}/dev.leonardobani.unifycloud.desktop')
        ..writeAsStringSync('[Desktop Entry]\nExec="/app/dev.leonardobani.unifycloud/unifycloud"\n');

      final portalCalls = <({bool autostart, List<String> commandline})>[];
      var portalAllows = true;

      final flatpakService = DesktopAutostartService(
        platformOverride: DesktopAutostartPlatform.linux,
        flatpakOverride: true,
        environmentOverride: {
          'HOME': fakeHome.path,
          'XDG_CONFIG_HOME': '${fakeHome.path}/.var/app/dev.leonardobani.unifycloud/config',
          'FLATPAK_ID': 'dev.leonardobani.unifycloud',
        },
        portalRequestHandler: ({
          required bool autostart,
          required List<String> commandline,
          required String reason,
        }) async {
          portalCalls.add((autostart: autostart, commandline: commandline));
          if (!portalAllows) {
            return const PortalAutostartResult(
              supported: true,
              ok: false,
              autostart: false,
              error: 'denied',
            );
          }
          final hostFile = File('${hostAutostart.path}/dev.leonardobani.unifycloud.desktop');
          if (autostart) {
            hostFile.writeAsStringSync(
              '[Desktop Entry]\nType=Application\nExec=flatpak run --command=unifycloud dev.leonardobani.unifycloud --background\n',
            );
          } else if (hostFile.existsSync()) {
            hostFile.deleteSync();
          }
          return PortalAutostartResult(
            supported: true,
            ok: true,
            autostart: autostart,
            background: autostart,
          );
        },
      );

      expect(flatpakService.isFlatpak, isTrue);
      expect(flatpakService.canVerifyAutostartStatus, isTrue);
      expect(await flatpakService.isAutostartEnabled(), isFalse);

      // Enable via portal -> writes host desktop file & removes stale sandbox file
      expect(await flatpakService.setAutostartEnabled(true), isTrue);
      expect(portalCalls.single.autostart, isTrue);
      expect(portalCalls.single.commandline, equals(['unifycloud', '--background']));
      expect(staleSandboxFile.existsSync(), isFalse);
      expect(await flatpakService.isAutostartEnabled(), isTrue);

      // Portal denial returns false cleanly
      portalAllows = false;
      expect(await flatpakService.setAutostartEnabled(false), isFalse);

      // Portal allow disables cleanly
      portalAllows = true;
      expect(await flatpakService.setAutostartEnabled(false), isTrue);
      expect(await flatpakService.isAutostartEnabled(), isFalse);
    });

    test('Windows autostart queries, adds, and deletes HKCU Run registry entry', () async {
      final commands = <List<String>>[];
      var regPresent = false;

      final winService = DesktopAutostartService(
        platformOverride: DesktopAutostartPlatform.windows,
        customExecutablePath: r'C:\Program Files\UnifyCloud\unifycloud.exe',
        processRunner: (exe, args) async {
          commands.add([exe, ...args]);
          if (args.first == 'query') {
            return ProcessResult(
              0,
              regPresent ? 0 : 1,
              regPresent
                  ? r'    UnifyCloud    REG_SZ    "C:\Program Files\UnifyCloud\unifycloud.exe" --background'
                  : '',
              '',
            );
          }
          if (args.first == 'add') {
            regPresent = true;
            return ProcessResult(0, 0, '', '');
          }
          if (args.first == 'delete') {
            regPresent = false;
            return ProcessResult(0, 0, '', '');
          }
          return ProcessResult(0, 1, '', '');
        },
      );

      expect(winService.isSupported, isTrue);
      expect(await winService.isAutostartEnabled(), isFalse);
      expect(await winService.setAutostartEnabled(true), isTrue);
      expect(await winService.isAutostartEnabled(), isTrue);
      expect(
        commands.any(
          (c) =>
              c.contains('add') &&
              c.contains(DesktopAutostartService.windowsRunRegistryKey) &&
              c.contains(r'"C:\Program Files\UnifyCloud\unifycloud.exe" --background'),
        ),
        isTrue,
      );
      expect(await winService.setAutostartEnabled(false), isTrue);
      expect(await winService.isAutostartEnabled(), isFalse);
    });

    test('macOS autostart creates and removes LaunchAgent plist with XML escaping', () async {
      final macService = DesktopAutostartService(
        platformOverride: DesktopAutostartPlatform.macos,
        customAutostartDirPath: '${tempDir.path}/LaunchAgents',
        customExecutablePath: '/Applications/Unify & Cloud.app/Contents/MacOS/unifycloud',
      );

      expect(macService.isSupported, isTrue);
      expect(await macService.isAutostartEnabled(), isFalse);
      expect(await macService.setAutostartEnabled(true), isTrue);
      expect(await macService.isAutostartEnabled(), isTrue);

      final plist = macService.macOsLaunchAgentFile.readAsStringSync();
      expect(plist, contains('<string>dev.leonardobani.unifycloud</string>'));
      expect(plist, contains('Unify &amp; Cloud.app'));
      expect(plist, contains('<string>--background</string>'));
      expect(plist, contains('<key>RunAtLoad</key>'));

      expect(await macService.setAutostartEnabled(false), isTrue);
      expect(macService.macOsLaunchAgentFile.existsSync(), isFalse);
    });

    test('setAutostartEnabled returns false cleanly if parent path is blocked by a file', () async {
      final blockingFile = File('${tempDir.path}/not_a_dir')..writeAsStringSync('x');
      final badService = DesktopAutostartService(
        customAutostartDirPath: '${blockingFile.path}/autostart',
        customExecutablePath: '/usr/bin/unifycloud',
        platformOverride: DesktopAutostartPlatform.linux,
        flatpakOverride: false,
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

  group('TrayService Lifecycle & Linux Glitch Protection Tests', () {
    test('Linux tray advertises ContextMenuTrigger.clicked, skips openContextMenu/double focus, handles doubleClicked, and defers menu updates while open', () async {
      final fakeBackend = _FakeTrayBackend();
      final fakeWin = _FakeWindowManager();
      final now = DateTime.utc(2026, 12, 4, 14);
      int? exitCode;

      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          trayServiceProvider.overrideWith((ref) {
            return TrayService.forTesting(
              ref,
              trayBackend: fakeBackend,
              windowManager: fakeWin,
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
              desktopEnvironmentOverride: 'ubuntu:GNOME',
              exitHandler: (code) => exitCode = code,
              clock: () => now,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();

      expect(tray.isInitialized, isTrue);
      expect(fakeBackend.identifier, equals(TrayService.trayIdentifier));
      expect(fakeBackend.iconAssetPath, equals('assets/icons/tray_icon.png'));
      // GNOME always-dark top panel keeps white monochrome PNG without dark-tinting
      expect(fakeBackend.isIconTemplate, isFalse);
      // Linux uses ContextMenuTrigger.clicked (ItemIsMenu=true) so L-click opens native menu cleanly
      expect(fakeBackend.menuTrigger, equals(ContextMenuTrigger.clicked));
      // Initial menu is attached synchronously during initialize() (no post-registration D-Bus race)
      expect(fakeBackend.setMenuCalls, equals(0));
      // Linux show() already calls PresentWindow() -> no redundant focus() double-Present
      expect(fakeWin.showCalls, equals(1));
      expect(fakeWin.focusCalls, equals(0));
      expect(
        fakeBackend.lastMenu?.map((e) => e.key),
        containsAll(['show_window', 'hide_window', 'status', 'exit_app']),
      );

      // Left-click on Linux MUST NOT toggle/show/hide window (belongs to panel menu)
      tray.handleTrayEvent(TrayEventKind.clicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.showCalls, equals(1));
      expect(fakeWin.hideCalls, equals(0));

      // Right-click on Linux MUST NOT call openContextMenu() (causes Wayland GTK warning)
      tray.handleTrayEvent(TrayEventKind.rightClicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeBackend.openContextMenuCalls, equals(0));

      // Double-click (GNOME AppIndicator Activate) raises window when hidden & menu closed
      await fakeWin.hide();
      tray.handleTrayEvent(TrayEventKind.clicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isFalse);
      expect(fakeWin.showCalls, equals(1));

      tray.handleTrayEvent(TrayEventKind.doubleClicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isTrue);
      expect(fakeWin.showCalls, equals(2));

      // While menu is open, stray doubleClicked/Activate MUST NOT call show() or focus()
      await fakeWin.hide();
      tray.handleTrayEvent(TrayEventKind.menuOpened);
      tray.handleTrayEvent(TrayEventKind.doubleClicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isFalse);
      expect(fakeWin.showCalls, equals(2));
      expect(fakeWin.focusCalls, equals(0));

      // While menu is open, status updates MUST defer BOTH setTooltip() and setMenu()
      final tooltipCallsBeforeOpen = fakeBackend.setTooltipCalls;
      final menuCallsBeforeOpen = fakeBackend.setMenuCalls;
      await tray.updateTransferStatus(activeTransfers: 2, formattedSpeed: '9.4 MB/s');
      expect(fakeBackend.setTooltipCalls, equals(tooltipCallsBeforeOpen));
      expect(fakeBackend.setMenuCalls, equals(menuCallsBeforeOpen));

      // Closing the menu immediately flushes both pending tooltip and menu updates
      tray.handleTrayEvent(TrayEventKind.menuClosed);
      await Future<void>.delayed(Duration.zero);
      expect(fakeBackend.setTooltipCalls, equals(tooltipCallsBeforeOpen + 1));
      expect(fakeBackend.setMenuCalls, equals(menuCallsBeforeOpen + 1));
      expect(fakeBackend.lastTooltip, contains('9.4 MB/s'));
      expect(
        fakeBackend.lastMenu!.firstWhere((e) => e.key == 'status').label,
        contains('9.4 MB/s'),
      );

      // Once menu is closed, doubleClicked raises the window cleanly again
      tray.handleTrayEvent(TrayEventKind.doubleClicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isTrue);
      expect(fakeWin.showCalls, equals(3));

      // Menu item clicks work cleanly
      await tray.handleMenuItemClick('hide_window');
      expect(fakeWin.visible, isFalse);
      await tray.handleMenuItemClick('show_window');
      expect(fakeWin.visible, isTrue);

      // onWindowClose hides when minimizeToTray == true, quits when false
      tray.onWindowClose();
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isFalse);
      expect(exitCode, isNull);

      await container.read(settingsProvider.notifier).setMinimizeToTray(false);
      tray.onWindowClose();
      await Future<void>.delayed(Duration.zero);
      expect(fakeBackend.disposeCalls, greaterThanOrEqualTo(1));
      expect(fakeWin.destroyCalls, equals(1));
      expect(exitCode, equals(0));
    });

    test('non-Linux tray toggles visibility smartly (restores minimized/unfocused, debounces rapid clicks, opens menu on right click)', () async {
      final fakeBackend = _FakeTrayBackend();
      final fakeWin = _FakeWindowManager();
      var now = DateTime.utc(2026, 12, 4, 15);

      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          trayServiceProvider.overrideWith((ref) {
            return TrayService.forTesting(
              ref,
              trayBackend: fakeBackend,
              windowManager: fakeWin,
              isSupportedOverride: () => true,
              isLinuxOverride: () => false,
              clock: () => now,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();
      expect(fakeBackend.menuTrigger, equals(ContextMenuTrigger.rightClicked));
      // Windows & macOS enable native template tinting for light/dark bars
      expect(fakeBackend.isIconTemplate, isTrue);
      expect(fakeWin.showCalls, equals(1));
      expect(fakeWin.focusCalls, equals(1));

      // Visible + unfocused -> L-click raises & focuses instead of hiding!
      fakeWin.focused = false;
      tray.handleTrayEvent(TrayEventKind.clicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isTrue);
      expect(fakeWin.focused, isTrue);
      expect(fakeWin.hideCalls, equals(0));

      // Rapid click within 250ms debounce is ignored
      now = now.add(const Duration(milliseconds: 100));
      tray.handleTrayEvent(TrayEventKind.clicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.hideCalls, equals(0));

      // Click after debounce when visible & focused -> hides
      now = now.add(const Duration(milliseconds: 300));
      tray.handleTrayEvent(TrayEventKind.clicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.visible, isFalse);
      expect(fakeWin.hideCalls, equals(1));

      // Minimized window -> restores & shows instead of hiding
      fakeWin.visible = true;
      fakeWin.minimized = true;
      fakeWin.focused = false;
      now = now.add(const Duration(milliseconds: 300));
      tray.handleTrayEvent(TrayEventKind.clicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeWin.restoreCalls, equals(1));
      expect(fakeWin.minimized, isFalse);
      expect(fakeWin.visible, isTrue);

      // Right-click opens context menu on non-Linux
      tray.handleTrayEvent(TrayEventKind.rightClicked);
      await Future<void>.delayed(Duration.zero);
      expect(fakeBackend.openContextMenuCalls, equals(1));
    });

    test('initialize(startHidden: true) hides window on startup', () async {
      final fakeBackend = _FakeTrayBackend();
      final fakeWin = _FakeWindowManager()..visible = true;

      final container = ProviderContainer(
        overrides: [
          trayServiceProvider.overrideWith((ref) {
            return TrayService.forTesting(
              ref,
              trayBackend: fakeBackend,
              windowManager: fakeWin,
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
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
      final fakeBackend = _FakeTrayBackend();
      final fakeWin = _FakeWindowManager();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: fakeBackend,
              windowManager: fakeWin,
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();

      await tray.updateSyncStatus(
        activeSyncs: 1,
        ruleName: 'Photos Backup',
        percentage: 42,
        formattedSpeed: '3.5 MB/s',
      );
      expect(tray.activeSyncs, equals(1));
      expect(fakeBackend.lastTooltip, contains('Syncing (Photos Backup • 42% • 3.5 MB/s)'));
      final syncStatusItem = fakeBackend.lastMenu!.firstWhere((i) => i.key == 'status');
      expect(syncStatusItem.label, contains('Photos Backup'));
      expect(syncStatusItem.label, contains('42%'));

      await tray.updateTransferStatus(activeTransfers: 2, formattedSpeed: '1.2 MB/s');
      expect(fakeBackend.lastTooltip, contains('2 active transfers'));
      expect(fakeBackend.lastTooltip, contains('Photos Backup'));

      await tray.updateTransferStatus(activeTransfers: 0);
      expect(fakeBackend.lastTooltip, contains('Photos Backup'));

      await tray.updateSyncStatus(activeSyncs: 0);
      final idleItem = fakeBackend.lastMenu!.firstWhere((i) => i.key == 'status');
      expect(idleItem.label, contains('Idle'));
    });

    test('Linux theme-adaptive panels (KDE/COSMIC) enable template tinting for monochrome tray icon', () async {
      final fakeBackend = _FakeTrayBackend();
      final fakeWin = _FakeWindowManager();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: fakeBackend,
              windowManager: fakeWin,
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
              desktopEnvironmentOverride: 'KDE',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trayServiceProvider).initialize();
      expect(fakeBackend.isIconTemplate, isTrue);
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

    test('macOS autostart check rejects RunAtLoad=false even when KeepAlive=true', () async {
      final tempDir = Directory.systemTemp.createTempSync('uc_macos_plist_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final service = DesktopAutostartService(
        customAutostartDirPath: tempDir.path,
        platformOverride: DesktopAutostartPlatform.macos,
      );
      await service.macOsLaunchAgentFile.writeAsString('''<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>dev.leonardobani.unifycloud</string>
  <key>RunAtLoad</key>
  <false/>
  <key>KeepAlive</key>
  <true/>
</dict>
</plist>
''');
      expect(await service.isAutostartEnabled(), isFalse);
    });

    test('TrayService.initialize is idempotent and does not leak duplicate native tray icons', () async {
      final backend = _FakeTrayBackend();
      final win = _FakeWindowManager();
      final container = ProviderContainer(
        overrides: [
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: backend,
              windowManager: win,
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();
      await tray.initialize();

      expect(backend.initializeCalls, 1);
      expect(win._listeners.length, 1);
    });

    test('TrayService.initialize hides native title bar and OS buttons on Linux before presenting window', () async {
      final backend = _FakeTrayBackend();
      final win = _FakeWindowManager();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: backend,
              windowManager: win,
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
              isMacOSOverride: () => false,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();

      expect(win.lastTitleBarStyle, equals(TitleBarStyle.hidden));
      expect(win.lastWindowButtonVisibility, isFalse);
      expect(win.titleBarStyleAppliedBeforeFirstShow, isTrue);
    });

    test('TrayService.initialize keeps native window buttons visible on macOS with custom title bar', () async {
      final backend = _FakeTrayBackend();
      final win = _FakeWindowManager();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: backend,
              windowManager: win,
              isSupportedOverride: () => true,
              isLinuxOverride: () => false,
              isMacOSOverride: () => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();

      expect(win.lastTitleBarStyle, equals(TitleBarStyle.hidden));
      expect(win.lastWindowButtonVisibility, isTrue);
      expect(win.titleBarStyleAppliedBeforeFirstShow, isTrue);
    });

    test('TrayService.initialize restores native title bar when useCustomTitleBar is false', () async {
      final backend = _FakeTrayBackend();
      final win = _FakeWindowManager();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings(useCustomTitleBar: false)),
          ),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: backend,
              windowManager: win,
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
              isMacOSOverride: () => false,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();

      expect(win.lastTitleBarStyle, equals(TitleBarStyle.normal));
      expect(win.lastWindowButtonVisibility, isTrue);
    });

    test('TrayService.applyTitleBarStyle switches live between custom and native title bar', () async {
      final backend = _FakeTrayBackend();
      final win = _FakeWindowManager();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: backend,
              windowManager: win,
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
              isMacOSOverride: () => false,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();
      expect(win.lastTitleBarStyle, equals(TitleBarStyle.hidden));
      expect(win.lastWindowButtonVisibility, isFalse);

      await tray.applyTitleBarStyle(useCustomTitleBar: false);
      expect(win.lastTitleBarStyle, equals(TitleBarStyle.normal));
      expect(win.lastWindowButtonVisibility, isTrue);

      await tray.applyTitleBarStyle(useCustomTitleBar: true);
      expect(win.lastTitleBarStyle, equals(TitleBarStyle.hidden));
      expect(win.lastWindowButtonVisibility, isFalse);
      expect(win.setTitleBarStyleCalls, equals(3));
    });
  });

  group('Linux Tray Supervisor IPC & Hibernation', () {
    test('parseIpcSocketArg supports both separate and equals forms', () {
      expect(parseIpcSocketArg(['--ipc-socket', '/tmp/a.sock']), '/tmp/a.sock');
      expect(parseIpcSocketArg(['--ipc-socket=/tmp/b.sock']), '/tmp/b.sock');
      expect(parseIpcSocketArg(['--background']), isNull);
    });

    test('UnixSocketTraySupervisorClient round-trips NDJSON over a real Unix socket', () async {
      final tmpDir = Directory.systemTemp.createTempSync('uc_ipc_test_');
      addTearDown(() {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });
      final sockPath = '${tmpDir.path}/tray.sock';
      final server = await ServerSocket.bind(
        InternetAddress(sockPath, type: InternetAddressType.unix),
        0,
      );
      addTearDown(server.close);

      final received = <Map<String, dynamic>>[];
      Socket? serverConn;
      final serverReady = Completer<void>();
      server.listen((conn) {
        serverConn = conn;
        utf8.decoder
            .bind(conn)
            .transform(const LineSplitter())
            .listen((line) {
          received.add(jsonDecode(line) as Map<String, dynamic>);
        });
        serverReady.complete();
      });

      final client = UnixSocketTraySupervisorClient(sockPath);
      var showCount = 0;
      var hideCount = 0;
      String? openedUrl;
      var quitCount = 0;

      await client.connect(
        onShow: () => showCount++,
        onHide: () => hideCount++,
        onOpenUrl: (url) => openedUrl = url,
        onQuit: () => quitCount++,
      );
      await serverReady.future;

      final due = DateTime.utc(2026, 12, 28, 22, 30);
      await client.sendState(
        tooltip: 'UnifyCloud',
        menu: const [
          TrayMenuEntry(key: 'show_window', label: 'Show'),
          TrayMenuEntry.separator(),
        ],
        windowVisible: true,
        minimizeToTray: true,
        idleLabels: const SupervisorIdleLabels(
          tooltip: 'UnifyCloud',
          showLabel: 'Show',
          hideLabel: 'Hide',
          statusIdleLine: 'Status: Idle',
          quitLabel: 'Quit',
        ),
        nextSyncDueAt: due,
      );

      serverConn!.write('{"type":"show"}\n');
      serverConn!.write('{"type":"hide"}\n');
      serverConn!.write('{"type":"open_url","url":"https://example.com/share"}\n');
      serverConn!.write('{"type":"quit"}\n');
      await serverConn!.flush();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(showCount, equals(1));
      expect(hideCount, equals(1));
      expect(openedUrl, equals('https://example.com/share'));
      expect(quitCount, equals(1));
      expect(received, isNotEmpty);
      expect(received.first['type'], equals('state'));
      expect(
        received.first['next_sync_due_ms'],
        equals(due.millisecondsSinceEpoch),
      );

      await client.sendHibernateReady();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(received.last['type'], equals('hibernate_ready'));
      await serverConn!.close();
    });

    test('supervised close hibernates immediately when idle without tray_manager init', () async {
      final nativeBackend = _FakeTrayBackend();
      final sup = _FakeSupervisorClient();
      final win = _FakeWindowManager();
      final exitCodes = <int>[];
      var beforeHibernateCalls = 0;

      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: nativeBackend,
              supervisorClient: sup,
              windowManager: win,
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
              exitHandler: exitCodes.add,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      tray.onBeforeHibernate = () async => beforeHibernateCalls++;
      await tray.initialize();

      expect(sup.connected, isTrue);
      expect(nativeBackend.initializeCalls, equals(0));

      tray.onWindowClose();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(sup.hibernateReadyCalls, equals(1));
      expect(beforeHibernateCalls, equals(1));
      expect(exitCodes, equals([0]));
    });

    test('supervised close defers hibernate while busy and cancels on show', () async {
      final sup = _FakeSupervisorClient();
      final win = _FakeWindowManager();
      final exitCodes = <int>[];
      var showCallbackCalls = 0;

      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: _FakeTrayBackend(),
              supervisorClient: sup,
              windowManager: win,
              hibernateGraceDuration: const Duration(milliseconds: 60),
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
              exitHandler: exitCodes.add,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      tray.onShowWindowRequested = () => showCallbackCalls++;
      await tray.initialize();
      await tray.updateTransferStatus(activeTransfers: 1, formattedSpeed: '5 MB/s');

      tray.onWindowClose();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(win.hideCalls, equals(1));
      expect(tray.isPendingHibernate, isTrue);
      expect(sup.hibernateReadyCalls, equals(0));
      expect(exitCodes, isEmpty);

      // Show cancels deferred hibernate.
      sup.onShow!();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(tray.isPendingHibernate, isFalse);
      expect(showCallbackCalls, equals(1));

      // Closing again while busy and letting transfer finish triggers hibernate after grace.
      tray.onWindowClose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(tray.isPendingHibernate, isTrue);
      await tray.updateTransferStatus(activeTransfers: 0, formattedSpeed: '');
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(sup.hibernateReadyCalls, equals(1));
      expect(exitCodes, equals([0]));
    });

    test('supervised quit_all runs when minimizeToTray is false, and supervisor quit skips redundant quit_all', () async {
      final sup1 = _FakeSupervisorClient();
      final exits1 = <int>[];
      final c1 = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings(minimizeToTray: false)),
          ),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: _FakeTrayBackend(),
              supervisorClient: sup1,
              windowManager: _FakeWindowManager(),
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
              exitHandler: exits1.add,
            ),
          ),
        ],
      );
      addTearDown(c1.dispose);
      final t1 = c1.read(trayServiceProvider);
      await t1.initialize();
      t1.onWindowClose();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(sup1.quitAllCalls, equals(1));
      expect(exits1, equals([0]));

      final sup2 = _FakeSupervisorClient();
      final exits2 = <int>[];
      final c2 = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: _FakeTrayBackend(),
              supervisorClient: sup2,
              windowManager: _FakeWindowManager(),
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
              exitHandler: exits2.add,
            ),
          ),
        ],
      );
      addTearDown(c2.dispose);
      final t2 = c2.read(trayServiceProvider);
      await t2.initialize();
      sup2.onQuit!();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(sup2.quitAllCalls, equals(0));
      expect(exits2, equals([0]));
    });

    test('updateNextSyncDue forwards next scheduled sync timestamp to supervisor', () async {
      final sup = _FakeSupervisorClient();
      final container = ProviderContainer(
        overrides: [
          trayServiceProvider.overrideWith(
            (ref) => TrayService.forTesting(
              ref,
              trayBackend: _FakeTrayBackend(),
              supervisorClient: sup,
              windowManager: _FakeWindowManager(),
              isSupportedOverride: () => true,
              isLinuxOverride: () => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tray = container.read(trayServiceProvider);
      await tray.initialize();
      final due = DateTime.utc(2026, 12, 28, 22);
      await tray.updateNextSyncDue(due);
      expect(sup.lastNextSyncDueAt, equals(due));
    });

    test('DesktopAutostartService prefers UNIFYCLOUD_SUPERVISOR_BIN on native Linux', () {
      final service = DesktopAutostartService(
        platformOverride: DesktopAutostartPlatform.linux,
        flatpakOverride: false,
        environmentOverride: const {
          'UNIFYCLOUD_SUPERVISOR_BIN': '/opt/unifycloud/unifycloud',
        },
      );
      expect(service.executablePath, equals('/opt/unifycloud/unifycloud'));
    });

    test('parseIpcPortArg and createTraySupervisorClient handle Windows/macOS TCP IPC', () {
      expect(parseIpcPortArg(['--ipc-port', '41234']), equals(41234));
      expect(parseIpcPortArg(['--ipc-port=55555']), equals(55555));
      expect(parseIpcPortArg(['--ipc-port', '0']), isNull);
      expect(parseIpcPortArg(['--ipc-port', '70000']), isNull);
      expect(parseIpcPortArg(['--ipc-port', 'abc']), isNull);
      expect(parseIpcPortArg(['--background']), isNull);

      expect(
        createTraySupervisorClient(
          args: ['--ipc-port', '41234'],
          environment: const {},
        ),
        isNull,
      );
      final client = createTraySupervisorClient(
        args: ['--ipc-port=41234'],
        environment: const {kIpcTokenEnvVar: 'secret-token'},
      );
      expect(client, isA<TcpTraySupervisorClient>());
      final tcpClient = client! as TcpTraySupervisorClient;
      expect(tcpClient.port, equals(41234));
      expect(tcpClient.authToken, equals('secret-token'));
    });

    test('TcpTraySupervisorClient authenticates and round-trips NDJSON over loopback TCP', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      final received = <Map<String, dynamic>>[];
      Socket? serverConn;
      final serverReady = Completer<void>();
      server.listen((conn) {
        serverConn = conn;
        utf8.decoder
            .bind(conn)
            .transform(const LineSplitter())
            .listen((line) {
          received.add(jsonDecode(line) as Map<String, dynamic>);
        });
        serverReady.complete();
      });

      final client = TcpTraySupervisorClient(
        port: server.port,
        authToken: 'test-token-123',
      );
      var showCount = 0;
      var hideCount = 0;
      String? openedUrl;
      var quitCount = 0;

      await client.connect(
        onShow: () => showCount++,
        onHide: () => hideCount++,
        onOpenUrl: (url) => openedUrl = url,
        onQuit: () => quitCount++,
      );
      await serverReady.future;

      final due = DateTime.utc(2026, 12, 28, 22, 30);
      await client.sendState(
        tooltip: 'UnifyCloud',
        menu: const [
          TrayMenuEntry(key: 'show_window', label: 'Show'),
        ],
        windowVisible: true,
        minimizeToTray: true,
        idleLabels: const SupervisorIdleLabels(
          tooltip: 'UnifyCloud',
          showLabel: 'Show',
          hideLabel: 'Hide',
          statusIdleLine: 'Status: Idle',
          quitLabel: 'Quit',
        ),
        nextSyncDueAt: due,
      );

      serverConn!.write('{"type":"show"}\n');
      serverConn!.write('{"type":"hide"}\n');
      serverConn!.write('{"type":"open_url","url":"https://example.com/win"}\n');
      serverConn!.write('{"type":"quit"}\n');
      await serverConn!.flush();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(received.length, greaterThanOrEqualTo(2));
      expect(received.first['type'], equals('auth'));
      expect(received.first['token'], equals('test-token-123'));
      expect(received[1]['type'], equals('state'));
      expect(
        received[1]['next_sync_due_ms'],
        equals(due.millisecondsSinceEpoch),
      );
      expect(showCount, equals(1));
      expect(hideCount, equals(1));
      expect(openedUrl, equals('https://example.com/win'));
      expect(quitCount, equals(1));

      await client.sendQuitAll();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(received.last['type'], equals('quit_all'));
      await serverConn!.close();
    });

    test('DesktopAutostartService prefers UNIFYCLOUD_SUPERVISOR_BIN on Windows and macOS', () {
      final win = DesktopAutostartService(
        platformOverride: DesktopAutostartPlatform.windows,
        environmentOverride: const {
          'UNIFYCLOUD_SUPERVISOR_BIN': r'C:\Program Files\UnifyCloud\unifycloud.exe',
        },
      );
      expect(
        win.executablePath,
        equals(r'C:\Program Files\UnifyCloud\unifycloud.exe'),
      );

      final mac = DesktopAutostartService(
        platformOverride: DesktopAutostartPlatform.macos,
        environmentOverride: const {
          'UNIFYCLOUD_SUPERVISOR_BIN':
              '/Applications/unifycloud.app/Contents/MacOS/unifycloud',
        },
      );
      expect(
        mac.executablePath,
        equals('/Applications/unifycloud.app/Contents/MacOS/unifycloud'),
      );
    });
  });
}

class _FakeSupervisorClient implements LinuxTraySupervisorClient {
  bool connected = false;
  int hibernateReadyCalls = 0;
  int quitAllCalls = 0;
  DateTime? lastNextSyncDueAt;
  VoidCallback? onShow;
  VoidCallback? onHide;
  void Function(String url)? onOpenUrl;
  VoidCallback? onQuit;

  @override
  Future<void> connect({
    required VoidCallback onShow,
    required VoidCallback onHide,
    required void Function(String url) onOpenUrl,
    required VoidCallback onQuit,
  }) async {
    connected = true;
    this.onShow = onShow;
    this.onHide = onHide;
    this.onOpenUrl = onOpenUrl;
    this.onQuit = onQuit;
  }

  @override
  Future<void> sendState({
    required String tooltip,
    required List<TrayMenuEntry> menu,
    required bool windowVisible,
    required bool minimizeToTray,
    required SupervisorIdleLabels idleLabels,
    DateTime? nextSyncDueAt,
  }) async {
    lastNextSyncDueAt = nextSyncDueAt;
  }

  @override
  Future<void> sendHibernateReady() async {
    hibernateReadyCalls++;
  }

  @override
  Future<void> sendQuitAll() async {
    quitAllCalls++;
  }

  @override
  Future<void> dispose() async {}
}
