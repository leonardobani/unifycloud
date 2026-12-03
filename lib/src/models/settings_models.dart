import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Color preset / visual theme style for UnifyCloud.
enum AppThemePreset {
  /// Default theme derived from the UnifyCloud logo palette.
  logo,

  /// High-contrast orange and obsidian-black theme inspired by COSMIC DE.
  cosmic,

  /// Follows the device/OS wallpaper or system accent color when available.
  dynamic,

  /// Classic Modern Cloud Blue & Teal theme.
  classic,
}

/// Action performed when long-pressing an item in the File Explorer.
enum LongPressAction {
  select,
  move,
  contextMenu,
  cut,
}

/// Quick-action shortcuts available in the wide-screen navigation sidebar.
enum SidebarShortcut {
  globalSearch,
  addCloud,
  dualPaneMode,
  settings,
}

/// Controls speculative background subfolder preloading in File Explorer.
enum NavigationPrefetchMode {
  /// Disables speculative background prefetching (visited-folder LRU cache still applies).
  off,

  /// Pre-warms remote roots, preloads top 12 subfolders (+ Depth 2 on lean folders), and desktop hover prefetch.
  balanced,

  /// Pre-warms remote roots and aggressively preloads Depth 1 & Depth 2 subtrees.
  aggressive,
}

/// Representation of user-configurable application preferences.
class AppSettings {
  static const Set<SidebarShortcut> defaultSidebarShortcuts = {
    SidebarShortcut.globalSearch,
    SidebarShortcut.addCloud,
    SidebarShortcut.dualPaneMode,
    SidebarShortcut.settings,
  };

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.themePreset = AppThemePreset.logo,
    this.showHiddenFiles = false,
    this.showAllDeviceMounts = false,
    this.confirmDelete = true,
    this.customDownloadPath,
    this.maxConcurrentTransfers = 4,
    this.dualPaneEnabled = true,
    this.sidebarShortcuts = defaultSidebarShortcuts,
    this.appLockEnabled = false,
    this.useBiometrics = true,
    this.autoLockTimeoutMinutes = 0,
    this.autostartOnBoot = false,
    this.minimizeToTray = true,
    this.transferNotificationsEnabled = true,
    this.syncNotificationsEnabled = true,
    this.errorNotificationsEnabled = true,
    this.language = 'en',
    this.longPressAction = LongPressAction.select,
    this.navigationPrefetchMode = NavigationPrefetchMode.balanced,
  });

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    ThemeMode mode = ThemeMode.system;
    final themeStr = json['theme_mode'] as String?;
    if (themeStr == 'dark') {
      mode = ThemeMode.dark;
    } else if (themeStr == 'light') {
      mode = ThemeMode.light;
    }

    AppThemePreset preset = AppThemePreset.logo;
    final presetStr = json['theme_style'] as String?;
    for (final candidate in AppThemePreset.values) {
      if (candidate.name == presetStr) {
        preset = candidate;
        break;
      }
    }

    LongPressAction longPressAction = LongPressAction.select;
    final longPressStr = json['long_press_action'] as String?;
    for (final action in LongPressAction.values) {
      if (action.name == longPressStr) {
        longPressAction = action;
        break;
      }
    }

    NavigationPrefetchMode prefetchMode = NavigationPrefetchMode.balanced;
    final prefetchStr = json['navigation_prefetch_mode'] as String?;
    for (final candidate in NavigationPrefetchMode.values) {
      if (candidate.name == prefetchStr) {
        prefetchMode = candidate;
        break;
      }
    }

    Set<SidebarShortcut> sidebarShortcuts = defaultSidebarShortcuts;
    final rawShortcuts = json['sidebar_shortcuts'];
    if (rawShortcuts is List) {
      final parsed = <SidebarShortcut>{};
      for (final item in rawShortcuts) {
        if (item is String) {
          for (final candidate in SidebarShortcut.values) {
            if (candidate.name == item) {
              parsed.add(candidate);
              break;
            }
          }
        }
      }
      sidebarShortcuts = Set<SidebarShortcut>.unmodifiable(parsed);
    } else if (json['show_sidebar_shortcuts'] == false) {
      sidebarShortcuts = const <SidebarShortcut>{};
    }

    return AppSettings(
      themeMode: mode,
      themePreset: preset,
      showHiddenFiles: json['show_hidden_files'] as bool? ?? false,
      showAllDeviceMounts: json['show_all_device_mounts'] as bool? ?? false,
      confirmDelete: json['confirm_delete'] as bool? ?? true,
      customDownloadPath: json['custom_download_path'] as String?,
      maxConcurrentTransfers:
          json['max_concurrent_transfers'] as int? ?? 4,
      dualPaneEnabled: json['dual_pane_enabled'] as bool? ?? true,
      sidebarShortcuts: sidebarShortcuts,
      appLockEnabled: json['app_lock_enabled'] as bool? ?? false,
      useBiometrics: json['use_biometrics'] as bool? ?? true,
      autoLockTimeoutMinutes:
          json['auto_lock_timeout_minutes'] as int? ?? 0,
      autostartOnBoot: json['autostart_on_boot'] as bool? ?? false,
      minimizeToTray: json['minimize_to_tray'] as bool? ?? true,
      transferNotificationsEnabled:
          json['transfer_notifications_enabled'] as bool? ?? true,
      syncNotificationsEnabled:
          json['sync_notifications_enabled'] as bool? ?? true,
      errorNotificationsEnabled:
          json['error_notifications_enabled'] as bool? ?? true,
      language: json['language'] as String? ?? 'en',
      longPressAction: longPressAction,
      navigationPrefetchMode: prefetchMode,
    );
  }
  final ThemeMode themeMode;
  final AppThemePreset themePreset;
  final bool showHiddenFiles;
  final bool showAllDeviceMounts;
  final bool confirmDelete;
  final String? customDownloadPath;
  final int maxConcurrentTransfers;
  final bool dualPaneEnabled;
  final Set<SidebarShortcut> sidebarShortcuts;
  final bool appLockEnabled;
  final bool useBiometrics;
  final int autoLockTimeoutMinutes;
  final bool autostartOnBoot;
  final bool minimizeToTray;
  final bool transferNotificationsEnabled;
  final bool syncNotificationsEnabled;
  final bool errorNotificationsEnabled;
  final String language; // 'en', 'it', 'fr', 'pl', 'es', 'ar', or 'system'
  final LongPressAction longPressAction;
  final NavigationPrefetchMode navigationPrefetchMode;

  static const Set<String> supportedLanguageCodes = {
    'en',
    'it',
    'fr',
    'pl',
    'es',
    'ar',
  };

  /// Resolves the configured language to a [Locale], or `null` for system default.
  /// Scalable to any standard language or region tag (e.g. 'en', 'it', 'es', 'zh_CN').
  Locale? get locale {
    if (language == 'system' || language.trim().isEmpty) {
      return null; // Follows system locale
    }
    if (language.contains('_')) {
      final parts = language.split('_');
      return Locale(parts[0], parts[1]);
    }
    if (language.contains('-')) {
      final parts = language.split('-');
      return Locale(parts[0], parts[1]);
    }
    return Locale(language);
  }

  AppSettings copyWith({
    ThemeMode? themeMode,
    AppThemePreset? themePreset,
    bool? showHiddenFiles,
    bool? showAllDeviceMounts,
    bool? confirmDelete,
    String? Function()? customDownloadPath,
    int? maxConcurrentTransfers,
    bool? dualPaneEnabled,
    Set<SidebarShortcut>? sidebarShortcuts,
    bool? appLockEnabled,
    bool? useBiometrics,
    int? autoLockTimeoutMinutes,
    bool? autostartOnBoot,
    bool? minimizeToTray,
    bool? transferNotificationsEnabled,
    bool? syncNotificationsEnabled,
    bool? errorNotificationsEnabled,
    String? language,
    LongPressAction? longPressAction,
    NavigationPrefetchMode? navigationPrefetchMode,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      themePreset: themePreset ?? this.themePreset,
      showHiddenFiles: showHiddenFiles ?? this.showHiddenFiles,
      showAllDeviceMounts: showAllDeviceMounts ?? this.showAllDeviceMounts,
      confirmDelete: confirmDelete ?? this.confirmDelete,
      customDownloadPath: customDownloadPath != null
          ? customDownloadPath()
          : this.customDownloadPath,
      maxConcurrentTransfers:
          maxConcurrentTransfers ?? this.maxConcurrentTransfers,
      dualPaneEnabled: dualPaneEnabled ?? this.dualPaneEnabled,
      sidebarShortcuts: sidebarShortcuts != null
          ? Set<SidebarShortcut>.unmodifiable(sidebarShortcuts)
          : this.sidebarShortcuts,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      useBiometrics: useBiometrics ?? this.useBiometrics,
      autoLockTimeoutMinutes:
          autoLockTimeoutMinutes ?? this.autoLockTimeoutMinutes,
      autostartOnBoot: autostartOnBoot ?? this.autostartOnBoot,
      minimizeToTray: minimizeToTray ?? this.minimizeToTray,
      transferNotificationsEnabled:
          transferNotificationsEnabled ?? this.transferNotificationsEnabled,
      syncNotificationsEnabled:
          syncNotificationsEnabled ?? this.syncNotificationsEnabled,
      errorNotificationsEnabled:
          errorNotificationsEnabled ?? this.errorNotificationsEnabled,
      language: language ?? this.language,
      longPressAction: longPressAction ?? this.longPressAction,
      navigationPrefetchMode:
          navigationPrefetchMode ?? this.navigationPrefetchMode,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'theme_mode': themeMode.name,
      'theme_style': themePreset.name,
      'show_hidden_files': showHiddenFiles,
      'show_all_device_mounts': showAllDeviceMounts,
      'confirm_delete': confirmDelete,
      'custom_download_path': customDownloadPath,
      'max_concurrent_transfers': maxConcurrentTransfers,
      'dual_pane_enabled': dualPaneEnabled,
      'sidebar_shortcuts': sidebarShortcuts.map((s) => s.name).toList(),
      'app_lock_enabled': appLockEnabled,
      'use_biometrics': useBiometrics,
      'auto_lock_timeout_minutes': autoLockTimeoutMinutes,
      'autostart_on_boot': autostartOnBoot,
      'minimize_to_tray': minimizeToTray,
      'transfer_notifications_enabled': transferNotificationsEnabled,
      'sync_notifications_enabled': syncNotificationsEnabled,
      'error_notifications_enabled': errorNotificationsEnabled,
      'language': language,
      'long_press_action': longPressAction.name,
      'navigation_prefetch_mode': navigationPrefetchMode.name,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppSettings &&
        other.themeMode == themeMode &&
        other.themePreset == themePreset &&
        other.showHiddenFiles == showHiddenFiles &&
        other.showAllDeviceMounts == showAllDeviceMounts &&
        other.confirmDelete == confirmDelete &&
        other.customDownloadPath == customDownloadPath &&
        other.maxConcurrentTransfers == maxConcurrentTransfers &&
        other.dualPaneEnabled == dualPaneEnabled &&
        setEquals(other.sidebarShortcuts, sidebarShortcuts) &&
        other.appLockEnabled == appLockEnabled &&
        other.useBiometrics == useBiometrics &&
        other.autoLockTimeoutMinutes == autoLockTimeoutMinutes &&
        other.autostartOnBoot == autostartOnBoot &&
        other.minimizeToTray == minimizeToTray &&
        other.transferNotificationsEnabled == transferNotificationsEnabled &&
        other.syncNotificationsEnabled == syncNotificationsEnabled &&
        other.errorNotificationsEnabled == errorNotificationsEnabled &&
        other.language == language &&
        other.longPressAction == longPressAction &&
        other.navigationPrefetchMode == navigationPrefetchMode;
  }

  @override
  int get hashCode => Object.hash(
        themeMode,
        themePreset,
        showHiddenFiles,
        showAllDeviceMounts,
        confirmDelete,
        customDownloadPath,
        maxConcurrentTransfers,
        dualPaneEnabled,
        Object.hashAllUnordered(sidebarShortcuts),
        appLockEnabled,
        useBiometrics,
        autoLockTimeoutMinutes,
        autostartOnBoot,
        minimizeToTray,
        transferNotificationsEnabled,
        syncNotificationsEnabled,
        errorNotificationsEnabled,
        language,
        longPressAction,
        navigationPrefetchMode,
      );
}
