// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/legacy.dart';

import '../../l10n/l10n_extension.dart';
import '../providers/settings_provider.dart';

/// Descriptor for a single entry in the desktop system tray menu.
class TrayMenuEntry {
  const TrayMenuEntry({
    required this.key,
    required this.label,
    this.disabled = false,
  }) : isSeparator = false;

  const TrayMenuEntry.separator()
      : key = '',
        label = '',
        disabled = true,
        isSeparator = true;

  final String key;
  final String label;
  final bool disabled;
  final bool isSeparator;
}

/// High-level tray interaction events emitted by [TrayBackend].
enum TrayEventKind {
  clicked,
  rightClicked,
  doubleClicked,
  menuOpened,
  menuClosed,
}

/// Thin abstraction over `tray_manager`'s native API so [TrayService] can be
/// unit-tested cleanly without an active desktop session or D-Bus watcher.
abstract class TrayBackend {
  Future<void> initialize({
    required String identifier,
    required String iconAssetPath,
    required bool isIconTemplate,
    required String tooltip,
    required ContextMenuTrigger menuTrigger,
    required void Function(TrayEventKind event) onTrayEvent,
    required void Function(String menuItemKey) onMenuItemClick,
  });

  Future<void> setTooltip(String tooltip);
  Future<void> setMenu(List<TrayMenuEntry> entries);
  Future<void> openContextMenu();
  Future<void> dispose();
}

class _MenuResources {
  _MenuResources({
    required this.menu,
    required this.menuListenerId,
    required this.items,
  });

  final Menu menu;
  final ListenerId menuListenerId;
  final List<({MenuItem item, ListenerId? listenerId})> items;

  void dispose() {
    try {
      menu.removeListener(menuListenerId);
    } catch (_) {}
    for (final entry in items) {
      if (entry.listenerId != null) {
        try {
          entry.item.removeListener(entry.listenerId!);
        } catch (_) {}
      }
      try {
        entry.item.dispose();
      } catch (_) {}
    }
    try {
      menu.dispose();
    } catch (_) {}
  }
}

class _NativeTrayBackend implements TrayBackend {
  TrayIcon? _trayIcon;
  Image? _iconImage;
  ListenerId? _trayListenerId;
  _MenuResources? _menuResources;
  void Function(TrayEventKind event)? _onTrayEvent;
  void Function(String menuItemKey)? _onMenuItemClick;

  @override
  Future<void> initialize({
    required String identifier,
    required String iconAssetPath,
    required bool isIconTemplate,
    required String tooltip,
    required ContextMenuTrigger menuTrigger,
    required void Function(TrayEventKind event) onTrayEvent,
    required void Function(String menuItemKey) onMenuItemClick,
  }) async {
    if (_trayIcon != null || _menuResources != null || _iconImage != null) {
      await dispose();
    }
    _onTrayEvent = onTrayEvent;
    _onMenuItemClick = onMenuItemClick;

    final trayIcon =
        TrayIcon.createWithIdentifier(identifier) ?? TrayIcon.create();
    if (trayIcon == null) {
      throw StateError('Unable to create native TrayIcon');
    }
    _trayIcon = trayIcon;

    final icon =
        ImageAsset.fromAsset(iconAssetPath) ?? Image.fromFile(iconAssetPath);
    if (icon != null) {
      trayIcon.isIconTemplate = isIconTemplate;
      trayIcon.icon = icon;
      _iconImage?.dispose();
      _iconImage = icon;
    } else {
      debugPrint('[TrayService] Unable to load tray icon asset: $iconAssetPath');
    }

    trayIcon.setTooltip(tooltip);
    trayIcon.setContextMenuTrigger(menuTrigger);
    trayIcon.setVisible(true);

    _trayListenerId = trayIcon.addListener((event) {
      switch (event) {
        case TrayIconClickedEvent():
          _onTrayEvent?.call(TrayEventKind.clicked);
        case TrayIconRightClickedEvent():
          _onTrayEvent?.call(TrayEventKind.rightClicked);
        case TrayIconDoubleClickedEvent():
          _onTrayEvent?.call(TrayEventKind.doubleClicked);
      }
    });
  }

  @override
  Future<void> setTooltip(String tooltip) async {
    _trayIcon?.setTooltip(tooltip);
  }

  @override
  Future<void> setMenu(List<TrayMenuEntry> entries) async {
    final trayIcon = _trayIcon;
    if (trayIcon == null) return;

    final menu = Menu.create();
    if (menu == null) return;

    final createdItems = <({MenuItem item, ListenerId? listenerId})>[];
    for (final entry in entries) {
      if (entry.isSeparator) {
        menu.addSeparator();
        continue;
      }
      final nativeItem =
          MenuItem.createWithLabelAndType(entry.label, MenuItemType.normal);
      if (nativeItem == null) continue;
      nativeItem.isEnabled = !entry.disabled;
      ListenerId? itemListenerId;
      if (!entry.disabled && entry.key.isNotEmpty) {
        final key = entry.key;
        itemListenerId = nativeItem.addListener((event) {
          if (event is MenuItemClickedEvent) {
            _onMenuItemClick?.call(key);
          }
        });
      }
      menu.addItem(nativeItem);
      createdItems.add((item: nativeItem, listenerId: itemListenerId));
    }

    final menuListenerId = menu.addListener((event) {
      switch (event) {
        case MenuOpenedEvent():
          _onTrayEvent?.call(TrayEventKind.menuOpened);
        case MenuClosedEvent():
          _onTrayEvent?.call(TrayEventKind.menuClosed);
        case MenuItemClickedEvent():
        case MenuItemSubmenuOpenedEvent():
        case MenuItemSubmenuClosedEvent():
          break;
      }
    });

    trayIcon.setContextMenu(menu);

    // Defer disposal of the previous menu until after the current event turn
    // so replacing the menu from inside a click callback never frees an active item.
    final previous = _menuResources;
    _menuResources = _MenuResources(
      menu: menu,
      menuListenerId: menuListenerId,
      items: createdItems,
    );
    if (previous != null) {
      Timer.run(previous.dispose);
    }
  }

  @override
  Future<void> openContextMenu() async {
    _trayIcon?.openContextMenu();
  }

  @override
  Future<void> dispose() async {
    final trayIcon = _trayIcon;
    final listenerId = _trayListenerId;
    _trayListenerId = null;
    if (trayIcon != null && listenerId != null) {
      try {
        trayIcon.removeListener(listenerId);
      } catch (_) {}
    }

    final previousMenu = _menuResources;
    _menuResources = null;
    if (trayIcon != null) {
      try {
        trayIcon.setContextMenu(null);
      } catch (_) {}
      try {
        trayIcon.setVisible(false);
      } catch (_) {}
      try {
        trayIcon.dispose();
      } catch (_) {}
    }
    _trayIcon = null;

    if (previousMenu != null) {
      previousMenu.dispose();
    }
    try {
      _iconImage?.dispose();
    } catch (_) {}
    _iconImage = null;
    _onTrayEvent = null;
    _onMenuItemClick = null;
  }
}

/// Riverpod provider for [TrayService].
final trayServiceProvider = Provider<TrayService>((ref) {
  final service = TrayService(ref);
  ref.listen<String>(
    settingsProvider.select((s) => s.language),
    (previous, next) {
      service.refreshStatus();
    },
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Service managing system tray panel indicator and window behavior on desktop platforms.
class TrayService with WindowListener {
  TrayService(
    this._ref, {
    TrayBackend? trayBackend,
    WindowManager? windowManager,
  })  : trayBackend = trayBackend ?? _NativeTrayBackend(),
        _customWindowManager = windowManager,
        isSupportedOverride = null,
        isLinuxOverride = null,
        desktopEnvironmentOverride = null,
        exitHandler = null,
        clock = DateTime.now,
        throttleInterval = const Duration(milliseconds: 1500),
        clickDebounceInterval = const Duration(milliseconds: 250);

  @visibleForTesting
  TrayService.forTesting(
    this._ref, {
    required this.trayBackend,
    WindowManager? windowManager,
    this.isSupportedOverride,
    this.isLinuxOverride,
    this.desktopEnvironmentOverride,
    this.exitHandler,
    DateTime Function()? clock,
    this.throttleInterval = const Duration(milliseconds: 1500),
    this.clickDebounceInterval = const Duration(milliseconds: 250),
  })  : _customWindowManager = windowManager,
        clock = clock ?? DateTime.now;

  static const String trayIdentifier = 'dev.leonardobani.unifycloud';
  static const String trayIconAssetPath = 'assets/icons/tray_icon.png';

  final Ref _ref;
  final TrayBackend trayBackend;
  final WindowManager? _customWindowManager;
  @visibleForTesting
  final bool Function()? isSupportedOverride;
  @visibleForTesting
  final bool Function()? isLinuxOverride;
  @visibleForTesting
  final String? desktopEnvironmentOverride;
  @visibleForTesting
  final void Function(int code)? exitHandler;
  final DateTime Function() clock;
  final Duration throttleInterval;
  final Duration clickDebounceInterval;

  /// Optional cleanup hook invoked before `exit(0)` (e.g. wipe vault previews & dispose container).
  Future<void> Function()? onBeforeQuit;

  bool _isInitialized = false;
  bool _isTogglingWindow = false;
  bool _isMenuOpen = false;
  bool _pendingMenuRefresh = false;
  DateTime? _lastToggleAt;
  Timer? _menuOpenResetTimer;
  int _activeTransfers = 0;
  String _formattedSpeed = '';
  int _activeSyncs = 0;
  String _syncRuleName = '';
  String _syncFormattedSpeed = '';
  int _syncPercentage = 0;
  String? _lastSentTooltip;
  String? _lastSentMenuSignature;
  DateTime? _lastStatusFlushAt;
  Timer? _throttleTimer;

  WindowManager get _windowManager =>
      _customWindowManager ?? WindowManager.instance;

  bool get _isLinux {
    if (isLinuxOverride != null) return isLinuxOverride!();
    return !kIsWeb && Platform.isLinux;
  }

  /// Whether the monochrome tray icon should use native template tinting.
  ///
  /// - **macOS & Windows**: always `true` (native menu bar / `SystemUsesLightTheme`
  ///   tints the monochrome alpha mask white on dark bars and black on light bars).
  /// - **Linux**: `false` on always-dark top panels (GNOME, Unity, Cinnamon,
  ///   Pantheon) so Light Mode never tints the icon black on a black top bar;
  ///   `true` on theme-adaptive panels (KDE Plasma, COSMIC, XFCE, Waybar, etc.).
  bool get _useTemplateIcon {
    if (!_isLinux) return true;
    final desktop = (desktopEnvironmentOverride ??
            Platform.environment['XDG_CURRENT_DESKTOP'] ??
            Platform.environment['DESKTOP_SESSION'] ??
            '')
        .toLowerCase();
    const alwaysDarkTopPanelDes = [
      'gnome',
      'unity',
      'cinnamon',
      'pantheon',
    ];
    return !alwaysDarkTopPanelDes.any(desktop.contains);
  }

  /// Whether desktop tray management is supported in the current runtime environment.
  bool get isSupported {
    if (isSupportedOverride != null) return isSupportedOverride!();
    if (kIsWeb) return false;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
    return Platform.isLinux || Platform.isWindows || Platform.isMacOS;
  }

  /// Whether the tray service has completed initialization.
  bool get isInitialized => _isInitialized;

  int get activeTransfers => _activeTransfers;
  String get formattedSpeed => _formattedSpeed;
  int get activeSyncs => _activeSyncs;
  String get syncFormattedSpeed => _syncFormattedSpeed;

  AppLocalizations get _l10n =>
      resolveAppLocalizations(_ref.read(settingsProvider).locale);

  /// Initializes the system tray icon, window listeners, and context menu.
  Future<void> initialize({bool startHidden = false}) async {
    if (!isSupported || _isInitialized) return;

    try {
      await _windowManager.ensureInitialized();
      _windowManager.addListener(this);

      // Prevent default closing when minimize-to-tray is preferred.
      await _windowManager.setPreventClose(true);

      // On Linux (GNOME, KDE, COSMIC, Waybar), advertise ItemIsMenu=true via
      // ContextMenuTrigger.clicked so both L-click and R-click cleanly open
      // the native panel menu without Wayland focus/activation glitches.
      // Windows & macOS keep right-click menu + left-click window toggle.
      final trigger = _isLinux
          ? ContextMenuTrigger.clicked
          : ContextMenuTrigger.rightClicked;

      final initialTooltip = _l10n.trayTooltip;
      _lastSentTooltip = initialTooltip;
      await trayBackend.initialize(
        identifier: trayIdentifier,
        iconAssetPath: trayIconAssetPath,
        isIconTemplate: _useTemplateIcon,
        tooltip: initialTooltip,
        menuTrigger: trigger,
        onTrayEvent: handleTrayEvent,
        onMenuItemClick: handleMenuItemClick,
      );

      _isInitialized = true;
      await updateTrayMenu();

      if (startHidden) {
        await _windowManager.hide();
      } else {
        await _showAndPresentWindow();
      }
    } catch (e) {
      debugPrint('[TrayService] Initialization error: $e');
    }
  }

  /// Updates transfer metrics in the system tray menu and tooltip.
  Future<void> updateTransferStatus({
    required int activeTransfers,
    String? formattedSpeed,
  }) async {
    final countChanged = _activeTransfers != activeTransfers;
    _activeTransfers = activeTransfers;
    _formattedSpeed = formattedSpeed ?? '';
    await refreshStatus(forceImmediate: countChanged);
  }

  /// Updates active sync metrics in the system tray menu and tooltip.
  Future<void> updateSyncStatus({
    required int activeSyncs,
    String? ruleName,
    String? formattedSpeed,
    int? percentage,
  }) async {
    final countChanged = _activeSyncs != activeSyncs;
    _activeSyncs = activeSyncs;
    if (activeSyncs > 0) {
      _syncRuleName = ruleName ?? '';
      _syncFormattedSpeed = formattedSpeed ?? '';
      _syncPercentage = (percentage ?? 0).clamp(0, 100);
    } else {
      _syncRuleName = '';
      _syncFormattedSpeed = '';
      _syncPercentage = 0;
    }
    await refreshStatus(forceImmediate: countChanged);
  }

  String _buildSyncStatusLabel(AppLocalizations l10n) {
    final parts = <String>[
      if (_activeSyncs == 1 && _syncRuleName.isNotEmpty) _syncRuleName,
      if (_syncPercentage > 0) '$_syncPercentage%',
      if (_syncFormattedSpeed.isNotEmpty && _syncFormattedSpeed != '0 B/s')
        _syncFormattedSpeed,
    ];
    if (parts.isEmpty) {
      return l10n.trayStatusSyncingSimple(_activeSyncs);
    }
    return l10n.trayStatusSyncing(_activeSyncs, parts.join(' • '));
  }

  String _buildCombinedStatusLabel(AppLocalizations l10n) {
    if (_activeTransfers > 0 && _activeSyncs > 0) {
      return '${l10n.trayStatusActive(_activeTransfers, _formattedSpeed)} • ${_buildSyncStatusLabel(l10n)}';
    }
    if (_activeSyncs > 0) {
      return _buildSyncStatusLabel(l10n);
    }
    if (_activeTransfers > 0) {
      return l10n.trayStatusActive(_activeTransfers, _formattedSpeed);
    }
    return l10n.trayStatusIdle;
  }

  /// Refreshes both tooltip and context menu to reflect current transfer & sync state.
  ///
  /// Deduplicates identical payloads and throttles high-frequency progress ticks
  /// to avoid rebuilding native OS tray menus twice per second.
  Future<void> refreshStatus({bool forceImmediate = true}) async {
    if (!_isInitialized || !isSupported) return;

    final now = clock();
    final isBusy = _activeTransfers > 0 || _activeSyncs > 0;
    if (!forceImmediate &&
        isBusy &&
        _lastStatusFlushAt != null &&
        now.difference(_lastStatusFlushAt!) < throttleInterval) {
      final remaining = throttleInterval - now.difference(_lastStatusFlushAt!);
      _throttleTimer ??= Timer(remaining, () {
        _throttleTimer = null;
        unawaited(refreshStatus());
      });
      return;
    }

    _throttleTimer?.cancel();
    _throttleTimer = null;
    _lastStatusFlushAt = now;

    try {
      final l10n = _l10n;
      final tooltip = isBusy
          ? '${l10n.appTitle}: ${_buildCombinedStatusLabel(l10n)}'
          : l10n.trayTooltip;
      if (tooltip != _lastSentTooltip) {
        _lastSentTooltip = tooltip;
        await trayBackend.setTooltip(tooltip);
      }
      await updateTrayMenu();
    } catch (e) {
      debugPrint('[TrayService] Error updating tray status: $e');
    }
  }

  /// Refreshes the tray context menu actions.
  ///
  /// Defers menu replacement while the native menu is open so live sync/transfer
  /// progress ticks never close or glitch an actively hovered tray menu.
  Future<void> updateTrayMenu() async {
    if (!_isInitialized || !isSupported) return;

    if (_isMenuOpen) {
      _pendingMenuRefresh = true;
      return;
    }

    try {
      final l10n = _l10n;
      final statusLabel = _buildCombinedStatusLabel(l10n);
      final menuSignature =
          '${l10n.trayShowWindow}|${l10n.trayHideWindow}|${l10n.trayStatusLine(statusLabel)}|${l10n.trayQuit}';
      if (menuSignature == _lastSentMenuSignature) {
        return;
      }
      _lastSentMenuSignature = menuSignature;
      _pendingMenuRefresh = false;

      final entries = <TrayMenuEntry>[
        TrayMenuEntry(
          key: 'show_window',
          label: l10n.trayShowWindow,
        ),
        TrayMenuEntry(
          key: 'hide_window',
          label: l10n.trayHideWindow,
        ),
        const TrayMenuEntry.separator(),
        TrayMenuEntry(
          key: 'status',
          label: l10n.trayStatusLine(statusLabel),
          disabled: true,
        ),
        const TrayMenuEntry.separator(),
        TrayMenuEntry(
          key: 'exit_app',
          label: l10n.trayQuit,
        ),
      ];

      await trayBackend.setMenu(entries);
    } catch (e) {
      debugPrint('[TrayService] Error updating context menu: $e');
    }
  }

  /// Dispatches native tray icon and menu lifecycle events.
  @visibleForTesting
  void handleTrayEvent(TrayEventKind event) {
    if (!isSupported) return;

    switch (event) {
      case TrayEventKind.menuOpened:
        _isMenuOpen = true;
        _menuOpenResetTimer?.cancel();
        // Safety fallback in case a Linux SNI panel emits opened without closed.
        _menuOpenResetTimer = Timer(const Duration(seconds: 15), () {
          _isMenuOpen = false;
          if (_pendingMenuRefresh) {
            unawaited(updateTrayMenu());
          }
        });
      case TrayEventKind.menuClosed:
        _menuOpenResetTimer?.cancel();
        _menuOpenResetTimer = null;
        _isMenuOpen = false;
        if (_pendingMenuRefresh) {
          unawaited(updateTrayMenu());
        }
      case TrayEventKind.clicked:
        // On Linux with ItemIsMenu=true, panels open the exported menu directly
        // on L-click. If a panel ignores ItemIsMenu and sends Activate instead,
        // or on Windows/macOS, toggle/raise the window cleanly.
        unawaited(_toggleWindowVisibility());
      case TrayEventKind.doubleClicked:
        // GNOME AppIndicator sends Activate on double-click -> always raise window.
        unawaited(_showAndPresentWindow());
      case TrayEventKind.rightClicked:
        // On Linux, the SNI panel host displays the exported dbusmenu itself;
        // calling openContextMenu() fails with a GTK warning on Wayland.
        if (!_isLinux) {
          unawaited(trayBackend.openContextMenu());
        }
    }
  }

  /// Handles activation of an item in the tray context menu.
  @visibleForTesting
  Future<void> handleMenuItemClick(String key) async {
    switch (key) {
      case 'show_window':
        await _showAndPresentWindow();
      case 'hide_window':
        await _windowManager.hide();
      case 'exit_app':
        await quitApp();
    }
  }

  Future<void> _showAndPresentWindow() async {
    try {
      if (await _windowManager.isMinimized()) {
        await _windowManager.restore();
      }
      await _windowManager.show();
      if (!_isLinux) {
        // On Linux GTK3/cnativeapi, Window::Show() already calls PresentWindow().
        // Calling focus() immediately afterwards triggers a second PresentWindow().
        await _windowManager.focus();
      }
    } catch (_) {}
  }

  Future<void> _toggleWindowVisibility() async {
    if (_isTogglingWindow) return;
    final now = clock();
    if (_lastToggleAt != null &&
        now.difference(_lastToggleAt!) < clickDebounceInterval) {
      return;
    }

    _isTogglingWindow = true;
    _lastToggleAt = now;
    try {
      final isVisible = await _windowManager.isVisible();
      final isMinimized = await _windowManager.isMinimized();
      final isFocused = await _windowManager.isFocused();
      if (isVisible && !isMinimized && isFocused) {
        await _windowManager.hide();
      } else {
        await _showAndPresentWindow();
      }
    } catch (_) {
    } finally {
      _isTogglingWindow = false;
    }
  }

  @override
  void onWindowClose() async {
    try {
      final settings = _ref.read(settingsProvider);
      if (settings.minimizeToTray) {
        await _windowManager.hide();
      } else {
        await quitApp();
      }
    } catch (e) {
      debugPrint('[TrayService] Error handling window close: $e');
    }
  }

  /// Closes the application completely and cleans up native resources.
  Future<void> quitApp() async {
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _menuOpenResetTimer?.cancel();
    _menuOpenResetTimer = null;
    if (onBeforeQuit != null) {
      try {
        await onBeforeQuit!();
      } catch (_) {}
    }
    try {
      if (isSupported) {
        await trayBackend.dispose();
      }
    } catch (_) {}
    try {
      if (isSupported) {
        await _windowManager.destroy();
      }
    } catch (_) {}
    if (exitHandler != null) {
      exitHandler!(0);
      return;
    }
    exit(0);
  }

  /// Cleans up listeners and native tray icon when service is disposed.
  void dispose() {
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _menuOpenResetTimer?.cancel();
    _menuOpenResetTimer = null;
    if (!isSupported) return;
    _windowManager.removeListener(this);
    unawaited(trayBackend.dispose());
  }
}
