// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/legacy.dart';
import 'package:window_manager/legacy.dart';

import '../../l10n/l10n_extension.dart';
import '../providers/settings_provider.dart';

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
class TrayService with TrayListener, WindowListener {

  TrayService(
    this._ref, [
    TrayManager? trayManager,
    WindowManager? windowManager,
  ])  : _customTrayManager = trayManager,
        _customWindowManager = windowManager,
        isSupportedOverride = null,
        exitHandler = null;

  @visibleForTesting
  TrayService.forTesting(
    this._ref, {
    TrayManager? trayManager,
    WindowManager? windowManager,
    this.isSupportedOverride,
    this.exitHandler,
  })  : _customTrayManager = trayManager,
        _customWindowManager = windowManager;

  final Ref _ref;
  final TrayManager? _customTrayManager;
  final WindowManager? _customWindowManager;
  @visibleForTesting
  final bool Function()? isSupportedOverride;
  @visibleForTesting
  final void Function(int code)? exitHandler;
  bool _isInitialized = false;
  int _activeTransfers = 0;
  String _formattedSpeed = '';
  int _activeSyncs = 0;
  String _syncRuleName = '';
  String _syncFormattedSpeed = '';
  int _syncPercentage = 0;

  TrayManager get _trayManager => _customTrayManager ?? trayManager;
  WindowManager get _windowManager =>
      _customWindowManager ?? WindowManager.instance;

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
    if (!isSupported) return;

    try {
      await _windowManager.ensureInitialized();
      _windowManager.addListener(this);
      _trayManager.addListener(this);

      // Prevent default closing when minimize-to-tray is preferred
      await _windowManager.setPreventClose(true);

      // Setup Tray Icon & Tooltip
      const iconPath = 'assets/icons/tray_icon.png';
      await _trayManager.setIcon(iconPath);
      await _trayManager.setToolTip(_l10n.trayTooltip);

      _isInitialized = true;
      await updateTrayMenu();

      if (startHidden) {
        await _windowManager.hide();
      } else {
        await _windowManager.show();
        await _windowManager.focus();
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
    _activeTransfers = activeTransfers;
    _formattedSpeed = formattedSpeed ?? '';
    await refreshStatus();
  }

  /// Updates active sync metrics in the system tray menu and tooltip.
  Future<void> updateSyncStatus({
    required int activeSyncs,
    String? ruleName,
    String? formattedSpeed,
    int? percentage,
  }) async {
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
    await refreshStatus();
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
  Future<void> refreshStatus() async {
    if (!_isInitialized || !isSupported) return;

    try {
      final l10n = _l10n;
      final isBusy = _activeTransfers > 0 || _activeSyncs > 0;
      final tooltip = isBusy
          ? '${l10n.appTitle}: ${_buildCombinedStatusLabel(l10n)}'
          : l10n.trayTooltip;
      await _trayManager.setToolTip(tooltip);
      await updateTrayMenu();
    } catch (e) {
      debugPrint('[TrayService] Error updating tray status: $e');
    }
  }

  /// Refreshes the tray context menu actions.
  Future<void> updateTrayMenu() async {
    if (!_isInitialized || !isSupported) return;

    try {
      final l10n = _l10n;
      final statusLabel = _buildCombinedStatusLabel(l10n);

      final menu = Menu(
        items: [
          MenuItem(
            key: 'show_window',
            label: l10n.trayShowWindow,
          ),
          MenuItem(
            key: 'hide_window',
            label: l10n.trayHideWindow,
          ),
          MenuItem.separator(),
          MenuItem(
            key: 'status',
            label: l10n.trayStatusLine(statusLabel),
            disabled: true,
          ),
          MenuItem.separator(),
          MenuItem(
            key: 'exit_app',
            label: l10n.trayQuit,
          ),
        ],
      );

      await _trayManager.setContextMenu(menu);
    } catch (e) {
      debugPrint('[TrayService] Error updating context menu: $e');
    }
  }

  @override
  void onTrayIconMouseDown() async {
    if (!isSupported) return;
    try {
      final isVisible = await _windowManager.isVisible();
      if (isVisible) {
        await _windowManager.hide();
      } else {
        await _windowManager.show();
        await _windowManager.focus();
      }
    } catch (_) {}
  }

  @override
  void onTrayIconRightMouseDown() {
    if (!isSupported) return;
    _trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    switch (menuItem.key) {
      case 'show_window':
        await _windowManager.show();
        await _windowManager.focus();
      case 'hide_window':
        await _windowManager.hide();
      case 'exit_app':
        await quitApp();
    }
  }

  @override
  void onWindowClose() async {
    final settings = _ref.read(settingsProvider);
    if (settings.minimizeToTray) {
      await _windowManager.hide();
    } else {
      await quitApp();
    }
  }

  /// Closes the application completely and cleans up native resources.
  Future<void> quitApp() async {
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

  /// Cleans up listeners when service is disposed.
  void dispose() {
    if (!isSupported) return;
    _trayManager.removeListener(this);
    _windowManager.removeListener(this);
  }
}
