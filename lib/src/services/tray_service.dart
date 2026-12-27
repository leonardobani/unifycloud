// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/legacy.dart';

import '../../l10n/l10n_extension.dart';
import '../providers/settings_provider.dart';
import 'linux_tray_ipc_client.dart';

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
    required List<TrayMenuEntry> initialMenu,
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
    required List<TrayMenuEntry> initialMenu,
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
    // Attach the initial menu synchronously before yielding to the GLib event
    // loop so StatusNotifierWatcher / GNOME AppIndicator always sees the real
    // menu object path and ItemIsMenu=true on initial D-Bus registration.
    _applyMenuSync(trayIcon, initialMenu);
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
    _applyMenuSync(trayIcon, entries);
  }

  void _applyMenuSync(TrayIcon trayIcon, List<TrayMenuEntry> entries) {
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
  ref.listen<bool>(
    settingsProvider.select((s) => s.useCustomTitleBar),
    (previous, next) {
      if (previous != next && service.isInitialized) {
        unawaited(service.applyTitleBarStyle(useCustomTitleBar: next));
      }
    },
  );
  ref.listen<bool>(
    settingsProvider.select((s) => s.minimizeToTray),
    (previous, next) {
      if (previous != next && service.isInitialized && service.isSupervised) {
        unawaited(service.refreshStatus(forcePush: true));
      }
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
    this.supervisorClient,
    this.hibernateGraceDuration = const Duration(seconds: 3),
  })  : trayBackend = trayBackend ??
            (supervisorClient != null
                ? SupervisorTrayBackend()
                : _NativeTrayBackend()),
        _customWindowManager = windowManager,
        isSupportedOverride = null,
        isLinuxOverride = null,
        isMacOSOverride = null,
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
    this.supervisorClient,
    this.hibernateGraceDuration = const Duration(seconds: 3),
    this.isSupportedOverride,
    this.isLinuxOverride,
    this.isMacOSOverride,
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
  final LinuxTraySupervisorClient? supervisorClient;
  final Duration hibernateGraceDuration;
  @visibleForTesting
  final bool Function()? isSupportedOverride;
  @visibleForTesting
  final bool Function()? isLinuxOverride;
  @visibleForTesting
  final bool Function()? isMacOSOverride;
  @visibleForTesting
  final String? desktopEnvironmentOverride;
  @visibleForTesting
  final void Function(int code)? exitHandler;
  final DateTime Function() clock;
  final Duration throttleInterval;
  final Duration clickDebounceInterval;

  /// Optional cleanup hook invoked before `exit(0)` (e.g. wipe vault previews & dispose container).
  Future<void> Function()? onBeforeQuit;

  /// Optional cleanup hook invoked before exiting to hibernate in the tray supervisor.
  Future<void> Function()? onBeforeHibernate;

  /// Optional callback invoked when the tray supervisor asks to show/open the window
  /// (used by `--sync-once` mode to mount the UI lazily).
  VoidCallback? onShowWindowRequested;

  /// Optional callback invoked when the tray supervisor forwards a deep-link URL.
  void Function(String url)? onOpenUrlRequested;

  bool _isInitialized = false;
  bool _isTogglingWindow = false;
  bool _isMenuOpen = false;
  bool _pendingStatusRefresh = false;
  bool _windowVisible = false;
  bool _pendingHibernate = false;
  bool _isHibernating = false;
  bool _isQuitting = false;
  DateTime? _nextSyncDueAt;
  Timer? _hibernateGraceTimer;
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

  bool get _isMacOS {
    if (isMacOSOverride != null) return isMacOSOverride!();
    return !kIsWeb && Platform.isMacOS;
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

  /// Whether a lightweight native Linux tray supervisor owns the SNI icon via IPC.
  bool get isSupervised => supervisorClient != null;

  /// Whether the window is hidden and waiting for active transfers/syncs to finish
  /// before exiting back to the supervisor.
  bool get isPendingHibernate => _pendingHibernate;

  /// Next scheduled sync wall-clock time synced with the Linux tray supervisor.
  DateTime? get nextSyncDueAt => _nextSyncDueAt;

  int get activeTransfers => _activeTransfers;
  String get formattedSpeed => _formattedSpeed;
  int get activeSyncs => _activeSyncs;
  String get syncFormattedSpeed => _syncFormattedSpeed;

  AppLocalizations get _l10n =>
      resolveAppLocalizations(_ref.read(settingsProvider).locale);

  /// Applies the native vs. custom integrated desktop window title bar style.
  Future<void> applyTitleBarStyle({required bool useCustomTitleBar}) async {
    if (!isSupported) return;
    try {
      await _windowManager.setTitleBarStyle(
        useCustomTitleBar ? TitleBarStyle.hidden : TitleBarStyle.normal,
        windowButtonVisibility: !useCustomTitleBar || _isMacOS,
      );
    } catch (e) {
      debugPrint('[TrayService] Title bar style update error: $e');
    }
  }

  /// Initializes the system tray icon, window listeners, and context menu.
  Future<void> initialize({bool startHidden = false}) async {
    if (!isSupported || _isInitialized) return;

    try {
      await _windowManager.ensureInitialized();
      _windowManager.addListener(this);

      // Prevent default closing when minimize-to-tray is preferred.
      await _windowManager.setPreventClose(true);

      // Hide or show the native OS title bar before first presentation to avoid startup flash.
      await applyTitleBarStyle(
        useCustomTitleBar: _ref.read(settingsProvider).useCustomTitleBar,
      );

      // On Linux (GNOME, KDE, COSMIC, Waybar), advertise ItemIsMenu=true via
      // ContextMenuTrigger.clicked so both L-click and R-click cleanly open
      // the native panel menu without Wayland focus/activation glitches.
      // Windows & macOS keep right-click menu + left-click window toggle.
      final trigger = _isLinux
          ? ContextMenuTrigger.clicked
          : ContextMenuTrigger.rightClicked;

      final l10n = _l10n;
      final initialTooltip = l10n.trayTooltip;
      final initialStatusLabel = _buildCombinedStatusLabel(l10n);
      final initialMenuSignature = _buildMenuSignature(l10n, initialStatusLabel);
      final initialMenuEntries = _buildMenuEntries(l10n, initialStatusLabel);
      _lastSentTooltip = initialTooltip;
      _lastSentMenuSignature = initialMenuSignature;
      _windowVisible = !startHidden;

      if (isSupervised) {
        await supervisorClient!.connect(
          onShow: () => unawaited(_handleSupervisorShow()),
          onHide: () => unawaited(requestHideOrHibernate()),
          onOpenUrl: (url) => unawaited(_handleSupervisorOpenUrl(url)),
          onQuit: () => unawaited(quitApp(notifySupervisor: false)),
        );
        _isInitialized = true;
        await _pushSupervisorState(
          tooltip: initialTooltip,
          menu: initialMenuEntries,
          l10n: l10n,
        );
      } else {
        await trayBackend.initialize(
          identifier: trayIdentifier,
          iconAssetPath: trayIconAssetPath,
          isIconTemplate: _useTemplateIcon,
          tooltip: initialTooltip,
          menuTrigger: trigger,
          initialMenu: initialMenuEntries,
          onTrayEvent: handleTrayEvent,
          onMenuItemClick: handleMenuItemClick,
        );
        _isInitialized = true;
      }

      if (startHidden) {
        await _windowManager.hide();
      } else {
        await _showAndPresentWindow();
      }
    } catch (e) {
      debugPrint('[TrayService] Initialization error: $e');
    }
  }

  /// Updates the earliest next scheduled sync timestamp sent to the Linux supervisor.
  Future<void> updateNextSyncDue(DateTime? nextDueAt) async {
    _nextSyncDueAt = nextDueAt;
    if (!isSupervised || !_isInitialized || !isSupported || _isHibernating || _isQuitting) {
      return;
    }
    try {
      final l10n = _l10n;
      final isBusy = _activeTransfers > 0 || _activeSyncs > 0;
      final statusLabel = _buildCombinedStatusLabel(l10n);
      final tooltip = isBusy
          ? '${l10n.appTitle}: $statusLabel'
          : l10n.trayTooltip;
      await _pushSupervisorState(
        tooltip: tooltip,
        menu: _buildMenuEntries(l10n, statusLabel),
        l10n: l10n,
      );
    } catch (e) {
      debugPrint('[TrayService] Error pushing nextSyncDueAt: $e');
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
    _evaluatePendingHibernate();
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
    _evaluatePendingHibernate();
    await refreshStatus(forceImmediate: countChanged);
  }

  void _evaluatePendingHibernate() {
    if (!isSupervised || !_pendingHibernate || _isHibernating || _isQuitting) {
      return;
    }
    if (_activeTransfers == 0 && _activeSyncs == 0) {
      _hibernateGraceTimer ??= Timer(hibernateGraceDuration, () {
        _hibernateGraceTimer = null;
        if (_pendingHibernate &&
            _activeTransfers == 0 &&
            _activeSyncs == 0 &&
            !_isHibernating &&
            !_isQuitting) {
          unawaited(hibernateToTray());
        }
      });
    } else {
      _hibernateGraceTimer?.cancel();
      _hibernateGraceTimer = null;
    }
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

  String _buildMenuSignature(AppLocalizations l10n, String statusLabel) {
    final hideDisabled = isSupervised && !_windowVisible;
    return '${l10n.trayShowWindow}|${l10n.trayHideWindow}:$hideDisabled|${l10n.trayStatusLine(statusLabel)}|${l10n.trayQuit}';
  }

  List<TrayMenuEntry> _buildMenuEntries(
    AppLocalizations l10n,
    String statusLabel,
  ) {
    return <TrayMenuEntry>[
      TrayMenuEntry(
        key: 'show_window',
        label: l10n.trayShowWindow,
      ),
      TrayMenuEntry(
        key: 'hide_window',
        label: l10n.trayHideWindow,
        disabled: isSupervised && !_windowVisible,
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
  }

  Future<void> _pushSupervisorState({
    required String tooltip,
    required List<TrayMenuEntry> menu,
    required AppLocalizations l10n,
  }) async {
    final client = supervisorClient;
    if (client == null) return;
    final minimizeToTray = _ref.read(settingsProvider).minimizeToTray;
    await client.sendState(
      tooltip: tooltip,
      menu: menu,
      windowVisible: _windowVisible,
      minimizeToTray: minimizeToTray,
      idleLabels: SupervisorIdleLabels(
        tooltip: l10n.trayTooltip,
        showLabel: l10n.trayShowWindow,
        hideLabel: l10n.trayHideWindow,
        statusIdleLine: l10n.trayStatusLine(l10n.trayStatusIdle),
        quitLabel: l10n.trayQuit,
      ),
      nextSyncDueAt: _nextSyncDueAt,
    );
  }

  /// Refreshes both tooltip and context menu to reflect current transfer & sync state.
  ///
  /// Deduplicates identical payloads and throttles high-frequency progress ticks
  /// to avoid rebuilding native OS tray menus twice per second. Defers both
  /// tooltip and menu D-Bus signals while the native menu is open so GNOME /
  /// SNI panels never redraw or dismiss an actively open menu.
  Future<void> refreshStatus({
    bool forceImmediate = true,
    bool forcePush = false,
  }) async {
    if (!_isInitialized || !isSupported || _isHibernating || _isQuitting) return;

    if (!isSupervised && _isMenuOpen) {
      _throttleTimer?.cancel();
      _throttleTimer = null;
      _pendingStatusRefresh = true;
      return;
    }

    final now = clock();
    final isBusy = _activeTransfers > 0 || _activeSyncs > 0;
    if (!forceImmediate &&
        !forcePush &&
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
    _pendingStatusRefresh = false;

    try {
      final l10n = _l10n;
      final statusLabel = _buildCombinedStatusLabel(l10n);
      final tooltip = isBusy
          ? '${l10n.appTitle}: $statusLabel'
          : l10n.trayTooltip;
      final menuSignature = _buildMenuSignature(l10n, statusLabel);
      if (isSupervised) {
        if (forcePush ||
            tooltip != _lastSentTooltip ||
            menuSignature != _lastSentMenuSignature) {
          _lastSentTooltip = tooltip;
          _lastSentMenuSignature = menuSignature;
          await _pushSupervisorState(
            tooltip: tooltip,
            menu: _buildMenuEntries(l10n, statusLabel),
            l10n: l10n,
          );
        }
        return;
      }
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
      _pendingStatusRefresh = true;
      return;
    }

    try {
      final l10n = _l10n;
      final statusLabel = _buildCombinedStatusLabel(l10n);
      final menuSignature = _buildMenuSignature(l10n, statusLabel);
      if (menuSignature == _lastSentMenuSignature) {
        return;
      }
      _lastSentMenuSignature = menuSignature;
      _pendingStatusRefresh = false;

      await trayBackend.setMenu(_buildMenuEntries(l10n, statusLabel));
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
          if (_pendingStatusRefresh) {
            _pendingStatusRefresh = false;
            unawaited(refreshStatus());
          }
        });
      case TrayEventKind.menuClosed:
        _menuOpenResetTimer?.cancel();
        _menuOpenResetTimer = null;
        _isMenuOpen = false;
        if (_pendingStatusRefresh) {
          _pendingStatusRefresh = false;
          unawaited(refreshStatus());
        }
      case TrayEventKind.clicked:
        // On Linux we advertise ItemIsMenu=true (ContextMenuTrigger.clicked), so
        // left-click belongs strictly to the panel's menu. Ignoring Activate here
        // avoids focus-stealing show()/hide() calls that immediately dismiss the
        // newly opened GNOME/Wayland tray menu.
        if (!_isLinux && !_isMenuOpen) {
          unawaited(_toggleWindowVisibility());
        }
      case TrayEventKind.doubleClicked:
        // GNOME AppIndicator sends Activate on double-click (mapped here by
        // cnativeapi). Skip raising if a menu is currently open so a stray
        // Activate never steals focus and dismisses the menu.
        if (!_isMenuOpen) {
          unawaited(_showAndPresentWindow());
        }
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
        await _handleSupervisorShow();
      case 'hide_window':
        await requestHideOrHibernate();
      case 'exit_app':
        await quitApp();
    }
  }

  Future<void> _handleSupervisorShow() async {
    _pendingHibernate = false;
    _hibernateGraceTimer?.cancel();
    _hibernateGraceTimer = null;
    onShowWindowRequested?.call();
    _windowVisible = true;
    if (_isMacOS && isSupervised) {
      try {
        await const MethodChannel('dev.leonardobani.unifycloud/macos_window')
            .invokeMethod<void>('showAndActivate');
      } catch (_) {}
    }
    await _showAndPresentWindow();
    if (isSupervised) {
      await refreshStatus(forcePush: true);
    }
  }

  Future<void> _handleSupervisorOpenUrl(String url) async {
    await _handleSupervisorShow();
    onOpenUrlRequested?.call(url);
  }

  /// Hides the window to tray; when supervised on Linux, exits the UI process
  /// immediately if idle, or defers exit until active transfers/syncs finish.
  Future<void> requestHideOrHibernate() async {
    if (!isSupervised) {
      _windowVisible = false;
      await _windowManager.hide();
      return;
    }
    if (_activeTransfers == 0 && _activeSyncs == 0) {
      await hibernateToTray();
      return;
    }
    _pendingHibernate = true;
    _windowVisible = false;
    try {
      await _windowManager.hide();
    } catch (_) {}
    await refreshStatus(forcePush: true);
  }

  /// Exits the Flutter UI child cleanly while leaving the lightweight Linux
  /// tray supervisor resident (~6-10 MB RSS).
  Future<void> hibernateToTray() async {
    if (_isHibernating || _isQuitting) return;
    _isHibernating = true;
    _pendingHibernate = false;
    _windowVisible = false;
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _menuOpenResetTimer?.cancel();
    _menuOpenResetTimer = null;
    _hibernateGraceTimer?.cancel();
    _hibernateGraceTimer = null;

    if (isSupervised) {
      try {
        final l10n = _l10n;
        final statusLabel = l10n.trayStatusIdle;
        await _pushSupervisorState(
          tooltip: l10n.trayTooltip,
          menu: _buildMenuEntries(l10n, statusLabel),
          l10n: l10n,
        );
      } catch (_) {}
      try {
        await supervisorClient!.sendHibernateReady();
      } catch (_) {}
    }

    final cleanup = onBeforeHibernate ?? onBeforeQuit;
    if (cleanup != null) {
      try {
        await cleanup();
      } catch (_) {}
    }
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

  Future<void> _showAndPresentWindow() async {
    try {
      if (await _windowManager.isMinimized()) {
        await _windowManager.restore();
      }
      await _windowManager.show();
      if (_isLinux) {
        // Request a fresh Flutter frame after re-mapping the Wayland subsurface
        // so an idle widget tree repaints immediately once size_allocate fires.
        try {
          SchedulerBinding.instance.scheduleForcedFrame();
        } catch (_) {}
      } else {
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
        await requestHideOrHibernate();
      } else {
        await quitApp();
      }
    } catch (e) {
      debugPrint('[TrayService] Error handling window close: $e');
    }
  }

  /// Closes the application completely and cleans up native resources.
  Future<void> quitApp({bool notifySupervisor = true}) async {
    if (_isQuitting || _isHibernating) return;
    _isQuitting = true;
    _pendingHibernate = false;
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _menuOpenResetTimer?.cancel();
    _menuOpenResetTimer = null;
    _hibernateGraceTimer?.cancel();
    _hibernateGraceTimer = null;
    if (isSupervised && notifySupervisor) {
      try {
        await supervisorClient!.sendQuitAll();
      } catch (_) {}
    }
    if (onBeforeQuit != null) {
      try {
        await onBeforeQuit!();
      } catch (_) {}
    }
    try {
      if (isSupported && !isSupervised) {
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
    _hibernateGraceTimer?.cancel();
    _hibernateGraceTimer = null;
    if (!isSupported) return;
    _windowManager.removeListener(this);
    if (isSupervised) {
      if (!_isHibernating && !_isQuitting) {
        unawaited(supervisorClient!.dispose());
      }
      return;
    }
    unawaited(trayBackend.dispose());
  }
}
