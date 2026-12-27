import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../models/settings_models.dart';
import '../models/shared_models.dart';
import '../services/desktop_autostart_service.dart';
import '../services/file_opener_service.dart';
import '../services/rclone_service.dart';
import '../services/secure_config_service.dart';
import '../services/thumbnail_service.dart';

/// Provider exposing the persistent [AppSettings] state.
final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// Provider exposing [FlutterSecureStorage] for settings persistence.
final settingsStorageProvider = Provider<FlutterSecureStorage>((ref) {
  return SecureConfigService.defaultStorage;
});

/// Riverpod 3 Notifier managing application settings and persistence.
class SettingsNotifier extends Notifier<AppSettings> {

  SettingsNotifier([this._initialSettings]);
  static const String settingsStorageKey = 'unifycloud_settings_v1';
  final AppSettings? _initialSettings;
  bool _hasLocalChanges = false;
  Future<void> _persistQueue = Future<void>.value();

  FlutterSecureStorage get _storage => ref.read(settingsStorageProvider);

  /// Loads persisted [AppSettings] from [storage] prior to app startup.
  static Future<AppSettings> loadPersistedSettings(
    FlutterSecureStorage storage, {
    DesktopAutostartService? autostartService,
  }) async {
    var loaded = const AppSettings();
    try {
      final rawJson = await storage.read(key: settingsStorageKey);
      if (rawJson != null && rawJson.trim().isNotEmpty) {
        final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
        loaded = AppSettings.fromJson(decoded);
        if (loaded.language != 'system' &&
            !AppSettings.supportedLanguageCodes.contains(loaded.language)) {
          loaded = loaded.copyWith(language: 'system');
        }
      }
    } catch (_) {
      // Fallback to default state on parse error
    }

    if (autostartService != null &&
        autostartService.isSupported &&
        autostartService.canVerifyAutostartStatus) {
      try {
        final isActuallyEnabled = await autostartService.isAutostartEnabled();
        if (loaded.autostartOnBoot != isActuallyEnabled) {
          loaded = loaded.copyWith(autostartOnBoot: isActuallyEnabled);
        }
      } catch (_) {}
    }

    return loaded;
  }

  @override
  AppSettings build() {
    _hasLocalChanges = false;
    if (_initialSettings != null) {
      return _initialSettings;
    }
    scheduleMicrotask(_loadFromStorage);
    return const AppSettings();
  }

  /// Loads saved settings from persistent storage without clobbering newer updates.
  Future<void> _loadFromStorage() async {
    try {
      final rawJson = await _storage.read(key: settingsStorageKey);
      if (!ref.mounted) return;
      if (!_hasLocalChanges && rawJson != null && rawJson.trim().isNotEmpty) {
        final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
        var loaded = AppSettings.fromJson(decoded);
        if (loaded.language != 'system' &&
            !AppSettings.supportedLanguageCodes.contains(loaded.language)) {
          loaded = loaded.copyWith(language: 'system');
        }
        state = loaded;
        _syncManagedTrashBestEffort(loaded.managedTrashEnabled);
      }
    } catch (_) {
      // Fallback to current state on parse error
    }

    try {
      if (!ref.mounted) return;
      final autostartService = ref.read(desktopAutostartServiceProvider);
      if (!_hasLocalChanges &&
          autostartService.isSupported &&
          autostartService.canVerifyAutostartStatus) {
        final isActuallyEnabled = await autostartService.isAutostartEnabled();
        if (!ref.mounted) return;
        if (!_hasLocalChanges && state.autostartOnBoot != isActuallyEnabled) {
          state = state.copyWith(autostartOnBoot: isActuallyEnabled);
        }
      }
    } catch (_) {}
  }

  /// Persists current settings to secure storage sequentially so rapid toggles
  /// never race or overwrite newer values out of order.
  Future<void> _persist(AppSettings newSettings) {
    _hasLocalChanges = true;
    state = newSettings;
    final completer = Completer<void>();
    _persistQueue = _persistQueue.then((_) async {
      try {
        final jsonString = jsonEncode(newSettings.toJson());
        await _storage.write(key: settingsStorageKey, value: jsonString);
      } catch (_) {
      } finally {
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });
    return completer.future;
  }

  /// Changes the application theme mode (system, light, dark).
  Future<void> setThemeMode(ThemeMode mode) async {
    await _persist(state.copyWith(themeMode: mode));
  }

  /// Changes the active theme preset (logo, cosmic, dynamic, classic).
  Future<void> setThemePreset(AppThemePreset preset) async {
    await _persist(state.copyWith(themePreset: preset));
  }

  /// Toggles visibility of hidden files and directories.
  Future<void> setShowHiddenFiles(bool show) async {
    await _persist(state.copyWith(showHiddenFiles: show));
  }

  /// Toggles showing read-only, non-editable, and system device partitions.
  Future<void> setShowAllDeviceMounts(bool showAll) async {
    await _persist(state.copyWith(showAllDeviceMounts: showAll));
  }

  /// Toggles confirmation prompt before deleting files.
  Future<void> setConfirmDelete(bool confirm) async {
    await _persist(state.copyWith(confirmDelete: confirm));
  }

  void _syncManagedTrashBestEffort(bool enabled) {
    if (!ref.mounted) return;
    try {
      unawaited(
        ref.read(rcloneServiceProvider).setManagedTrashEnabled(enabled),
      );
    } catch (_) {}
  }

  /// Toggles opt-in `.unifycloud_trash/` managed Trash on remotes without native Trash.
  Future<void> setManagedTrashEnabled(bool enabled) async {
    await _persist(state.copyWith(managedTrashEnabled: enabled));
    if (!ref.mounted) return;
    try {
      await ref.read(rcloneServiceProvider).setManagedTrashEnabled(enabled);
    } catch (_) {}
  }

  /// Updates or clears the custom download path.
  Future<void> setCustomDownloadPath(String? path) async {
    await _persist(
      state.copyWith(
        customDownloadPath: () => (path != null && path.trim().isNotEmpty)
            ? path.trim()
            : null,
      ),
    );
  }

  /// Updates maximum concurrent background transfers.
  Future<void> setMaxConcurrentTransfers(int max) async {
    await _persist(state.copyWith(maxConcurrentTransfers: max));
  }

  /// Updates Dual-Pane Commander mode (`always`, `landscapeOnly`, or `off`).
  Future<void> setDualPaneMode(DualPaneMode mode) async {
    await _persist(state.copyWith(dualPaneMode: mode));
  }

  /// Legacy convenience toggle mapping `true -> always` and `false -> off`.
  Future<void> setDualPaneEnabled(bool enabled) async {
    await setDualPaneMode(enabled ? DualPaneMode.always : DualPaneMode.off);
  }

  /// Updates speculative subfolder preloading preference for File Explorer.
  Future<void> setNavigationPrefetchMode(NavigationPrefetchMode mode) async {
    await _persist(state.copyWith(navigationPrefetchMode: mode));
  }

  /// Updates visual file thumbnail ("miniature") loading mode.
  Future<void> setThumbnailMode(ThumbnailMode mode) async {
    await _persist(state.copyWith(thumbnailMode: mode));
    if (mode == ThumbnailMode.off && ref.mounted) {
      try {
        ref.read(thumbnailServiceProvider).clearMemoryCache();
      } catch (_) {}
    }
  }

  /// Updates which quick shortcuts are displayed in the wide-screen sidebar.
  Future<void> setSidebarShortcuts(Set<SidebarShortcut> shortcuts) async {
    await _persist(state.copyWith(sidebarShortcuts: shortcuts));
  }

  /// Enables or disables App Lock (Biometrics/PIN).
  Future<void> setAppLockEnabled(bool enabled) async {
    await _persist(state.copyWith(appLockEnabled: enabled));
  }

  /// Enables or disables Biometric authentication fallback for App Lock.
  Future<void> setUseBiometrics(bool use) async {
    await _persist(state.copyWith(useBiometrics: use));
  }

  /// Updates inactivity auto-lock timeout in minutes (0 = immediately).
  Future<void> setAutoLockTimeoutMinutes(int minutes) async {
    await _persist(state.copyWith(autoLockTimeoutMinutes: minutes));
  }

  /// Enables or disables automatic startup on system login (Linux XDG/Flatpak
  /// Background Portal, Windows Registry, macOS LaunchAgents).
  ///
  /// Returns `true` only when the OS/portal confirmed the change succeeded.
  Future<bool> setAutostartOnBoot(bool enabled) async {
    final autostartService = ref.read(desktopAutostartServiceProvider);
    if (!autostartService.isSupported) return false;
    var ok = false;
    try {
      ok = await autostartService.setAutostartEnabled(enabled);
    } catch (_) {
      ok = false;
    }
    if (!ok) {
      return false;
    }
    await _persist(state.copyWith(autostartOnBoot: enabled));
    return true;
  }

  /// Enables or disables running in the background / minimizing to tray.
  Future<void> setMinimizeToTray(bool enabled) async {
    await _persist(state.copyWith(minimizeToTray: enabled));
  }

  /// Enables or disables the custom integrated desktop window title bar.
  Future<void> setUseCustomTitleBar(bool enabled) async {
    await _persist(state.copyWith(useCustomTitleBar: enabled));
  }

  /// Enables or disables upload/download completion notifications.
  Future<void> setTransferNotificationsEnabled(bool enabled) async {
    await _persist(state.copyWith(transferNotificationsEnabled: enabled));
  }

  /// Enables or disables folder sync progress and completion notifications.
  Future<void> setSyncNotificationsEnabled(bool enabled) async {
    await _persist(state.copyWith(syncNotificationsEnabled: enabled));
  }

  /// Enables or disables critical error & GitLab bug-report notifications.
  Future<void> setErrorNotificationsEnabled(bool enabled) async {
    await _persist(state.copyWith(errorNotificationsEnabled: enabled));
  }

  /// Changes the application language ('en', 'it', 'fr', 'pl', 'es', 'ar', 'system').
  Future<void> setLanguage(String lang) async {
    await _persist(state.copyWith(language: lang));
  }

  /// Updates where supported Google Workspace & Microsoft Office documents (and
  /// local/downloaded cloud doc shortcuts) open in native web apps by default.
  Future<void> setNativeWebAppMode(NativeWebAppMode mode) async {
    await _persist(state.copyWith(nativeWebAppMode: mode));
  }

  /// Legacy convenience toggle mapping `true -> cloudAndLocal` and `false -> off`.
  Future<void> setOpenInNativeWebApps(bool enabled) async {
    await setNativeWebAppMode(
      enabled ? NativeWebAppMode.cloudAndLocal : NativeWebAppMode.off,
    );
  }

  /// Updates which media types open in the built-in QuickPeek viewer on tap.
  Future<void> setQuickPeekEnabledTypes(Set<QuickPeekMediaType> types) async {
    await _persist(state.copyWith(quickPeekEnabledTypes: types));
  }

  /// Toggles a single [QuickPeekMediaType] (photos, videos, or pdfs) on or off.
  Future<void> toggleQuickPeekMediaType(
    QuickPeekMediaType type,
    bool enabled,
  ) async {
    final updated = Set<QuickPeekMediaType>.from(state.quickPeekEnabledTypes);
    if (enabled) {
      updated.add(type);
    } else {
      updated.remove(type);
    }
    await setQuickPeekEnabledTypes(updated);
  }

  /// Updates the default image loading quality mode inside Photo QuickPeek.
  Future<void> setQuickPeekQualityMode(QuickPeekQualityMode mode) async {
    await _persist(state.copyWith(quickPeekQualityMode: mode));
  }

  /// Updates the default Global Search scope (per-category defaults and per-drive overrides).
  Future<void> setDefaultSearchScope({
    bool? includeClouds,
    bool? includeShared,
    bool? includeLocal,
    Map<String, bool>? driveOverrides,
  }) async {
    await _persist(
      state.copyWith(
        searchIncludeCloudsByDefault: includeClouds,
        searchIncludeSharedByDefault: includeShared,
        searchIncludeLocalByDefault: includeLocal,
        searchDefaultDriveOverrides: driveOverrides,
      ),
    );
  }

  /// Removes any saved per-drive search overrides associated with a disconnected [remoteName].
  Future<void> pruneSearchDriveOverridesForRemote(String remoteName) async {
    final sharedKey = SharedRemoteKey.forRemote(remoteName);
    if (!state.searchDefaultDriveOverrides.containsKey(remoteName) &&
        !state.searchDefaultDriveOverrides.containsKey(sharedKey)) {
      return;
    }
    final updated = Map<String, bool>.from(state.searchDefaultDriveOverrides)
      ..remove(remoteName)
      ..remove(sharedKey);
    await _persist(state.copyWith(searchDefaultDriveOverrides: updated));
  }

  /// Clears all saved per-drive search overrides (e.g. during Clear All Credentials).
  Future<void> clearSearchDriveOverrides() async {
    if (state.searchDefaultDriveOverrides.isEmpty) return;
    await _persist(
      state.copyWith(searchDefaultDriveOverrides: const {}),
    );
  }

  /// Updates the action performed when long-pressing an item in Explorer.
  Future<void> setLongPressAction(LongPressAction action) async {
    await _persist(state.copyWith(longPressAction: action));
  }

  void _enforcePreviewCacheBestEffort(AppSettings updated) {
    if (!ref.mounted) return;
    try {
      unawaited(
        ref.read(fileOpenerServiceProvider).enforcePreviewCachePolicy(
              mode: updated.previewCacheEvictionMode,
              maxAgeHours: updated.previewCacheMaxAgeHours,
              maxSizeMb: updated.previewCacheMaxSizeMb,
            ),
      );
    } catch (_) {}
  }

  /// Updates the regular preview cache eviction trigger (time period vs cache size).
  Future<void> setPreviewCacheEvictionMode(
    PreviewCacheEvictionMode mode,
  ) async {
    final updated = state.copyWith(previewCacheEvictionMode: mode);
    await _persist(updated);
    _enforcePreviewCacheBestEffort(updated);
  }

  /// Updates the regular preview cache maximum retention period in hours.
  Future<void> setPreviewCacheMaxAgeHours(int hours) async {
    final updated = state.copyWith(
      previewCacheMaxAgeHours: hours.clamp(
        AppSettings.minPreviewCacheAgeHours,
        AppSettings.maxPreviewCacheAgeHours,
      ),
    );
    await _persist(updated);
    _enforcePreviewCacheBestEffort(updated);
  }

  /// Updates the regular preview cache maximum disk size in megabytes.
  Future<void> setPreviewCacheMaxSizeMb(int mb) async {
    final updated = state.copyWith(
      previewCacheMaxSizeMb: mb.clamp(
        AppSettings.minPreviewCacheSizeMb,
        AppSettings.maxPreviewCacheSizeMb,
      ),
    );
    await _persist(updated);
    _enforcePreviewCacheBestEffort(updated);
  }

  /// Resets all settings to their default values.
  Future<void> resetToDefaults() async {
    final wasAutostart = state.autostartOnBoot;
    await _persist(const AppSettings());
    if (wasAutostart) {
      try {
        final autostartService = ref.read(desktopAutostartServiceProvider);
        if (autostartService.isSupported) {
          await autostartService.setAutostartEnabled(false);
        }
      } catch (_) {}
    }
  }
}
