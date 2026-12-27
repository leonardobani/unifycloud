import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'cloud_models.dart';
import 'device_mount.dart';
import 'shared_models.dart';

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

/// Controls how regular (non-vault) cloud preview files on disk are automatically pruned.
enum PreviewCacheEvictionMode {
  /// Deletes cached preview files older than [AppSettings.previewCacheMaxAgeHours].
  time,

  /// Evicts oldest cached preview files (LRU) when total cache exceeds [AppSettings.previewCacheMaxSizeMb].
  size,
}

/// Controls visual file thumbnails ("miniatures") and mobile-data usage behavior.
enum ThumbnailMode {
  /// Disables all file thumbnails (always shows lightweight file type icons).
  off,

  /// Loads thumbnails on unmetered Wi-Fi/Ethernet connections and for local/cached files;
  /// pauses remote cloud thumbnail fetches on metered/cellular connections.
  wifiAndLocal,

  /// Always loads lightweight thumbnails (~15–30 KB), including on mobile/metered data.
  always,
}

/// Controls image resolution loading strategy inside the built-in Photo QuickPeek viewer.
enum QuickPeekQualityMode {
  /// Always loads full-resolution original image files immediately (default).
  original,

  /// Loads fast ~1600 px server-side HD previews on supported clouds (Data Saver),
  /// upgrading to the full original on zoom (> 1.8x) or on demand.
  hdPreview,
}

/// Media types that can open inside UnifyCloud's built-in QuickPeek viewer on tap.
enum QuickPeekMediaType {
  photos,
  videos,
}

/// Controls where eligible Google Workspace & Microsoft Office documents (and
/// downloaded/synced local cloud shortcuts) open in native web apps by default.
enum NativeWebAppMode {
  /// Open eligible documents in native web apps only on connected clouds and Shared with me;
  /// local files always open in local system apps.
  cloudOnly,

  /// Open eligible documents in native web apps on connected clouds, Shared with me,
  /// AND local/downloaded cloud shortcuts (.gdoc, .gsheet, .gslides, etc.), synced docs,
  /// and UnifyCloud-downloaded cloud docs (default).
  cloudAndLocal,

  /// Never open documents in native web apps automatically; always use local system apps.
  off,
}

/// Controls when Dual-Pane Commander Mode is active in File Explorer.
///
/// Whenever the available explorer width is narrower than `600px`
/// (`kMinDualPaneWidth`), Dual-Pane safely falls back to single-pane so the UI
/// never becomes cramped on narrow portrait phones.
enum DualPaneMode {
  /// Show two side-by-side panes whenever screen width is at least `600px`
  /// (portrait or landscape).
  always,

  /// Automatically activate two side-by-side panes only in landscape orientation
  /// (`width > height` and `width >= 600px`); use single pane in portrait.
  landscapeOnly,

  /// Always stay in single-pane explorer mode.
  off,
}

/// Representation of user-configurable application preferences.
class AppSettings {
  static const Set<SidebarShortcut> defaultSidebarShortcuts = {
    SidebarShortcut.globalSearch,
    SidebarShortcut.addCloud,
    SidebarShortcut.dualPaneMode,
    SidebarShortcut.settings,
  };

  static const Set<QuickPeekMediaType> defaultQuickPeekEnabledTypes = {
    QuickPeekMediaType.photos,
    QuickPeekMediaType.videos,
  };

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.themePreset = AppThemePreset.logo,
    this.showHiddenFiles = false,
    this.showAllDeviceMounts = false,
    this.confirmDelete = true,
    this.managedTrashEnabled = false,
    this.customDownloadPath,
    this.maxConcurrentTransfers = 4,
    DualPaneMode? dualPaneMode,
    bool? dualPaneEnabled,
    this.sidebarShortcuts = defaultSidebarShortcuts,
    this.appLockEnabled = false,
    this.useBiometrics = true,
    this.autoLockTimeoutMinutes = 0,
    this.autostartOnBoot = false,
    this.minimizeToTray = true,
    this.useCustomTitleBar = true,
    this.transferNotificationsEnabled = true,
    this.syncNotificationsEnabled = true,
    this.errorNotificationsEnabled = true,
    this.language = 'en',
    this.longPressAction = LongPressAction.select,
    this.navigationPrefetchMode = NavigationPrefetchMode.balanced,
    this.thumbnailMode = ThumbnailMode.wifiAndLocal,
    this.previewCacheEvictionMode = PreviewCacheEvictionMode.size,
    this.previewCacheMaxAgeHours = 24,
    this.previewCacheMaxSizeMb = 250,
    NativeWebAppMode? nativeWebAppMode,
    bool? openInNativeWebApps,
    Set<QuickPeekMediaType>? quickPeekEnabledTypes,
    bool? photoQuickPeekEnabled,
    this.quickPeekQualityMode = QuickPeekQualityMode.original,
    this.searchIncludeCloudsByDefault = true,
    this.searchIncludeSharedByDefault = true,
    this.searchIncludeLocalByDefault = false,
    this.searchDefaultDriveOverrides = const {},
  })  : dualPaneMode = dualPaneMode ??
            (dualPaneEnabled == false
                ? DualPaneMode.off
                : DualPaneMode.landscapeOnly),
        nativeWebAppMode = nativeWebAppMode ??
            (openInNativeWebApps == false
                ? NativeWebAppMode.off
                : NativeWebAppMode.cloudAndLocal),
        quickPeekEnabledTypes = quickPeekEnabledTypes ??
            (photoQuickPeekEnabled == false
                ? const <QuickPeekMediaType>{
                    QuickPeekMediaType.videos,
                  }
                : defaultQuickPeekEnabledTypes);

  static const int minPreviewCacheAgeHours = 1;
  static const int maxPreviewCacheAgeHours = 720;
  static const int minPreviewCacheSizeMb = 25;
  static const int maxPreviewCacheSizeMb = 10240;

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

    ThumbnailMode thumbnailMode = ThumbnailMode.wifiAndLocal;
    final thumbStr = json['thumbnail_mode'] as String?;
    for (final candidate in ThumbnailMode.values) {
      if (candidate.name == thumbStr) {
        thumbnailMode = candidate;
        break;
      }
    }

    Set<QuickPeekMediaType> quickPeekEnabledTypes =
        defaultQuickPeekEnabledTypes;
    final rawQuickPeekTypes = json['quick_peek_enabled_types'];
    if (rawQuickPeekTypes is List) {
      final parsed = <QuickPeekMediaType>{};
      for (final item in rawQuickPeekTypes) {
        if (item is String) {
          for (final candidate in QuickPeekMediaType.values) {
            if (candidate.name == item) {
              parsed.add(candidate);
              break;
            }
          }
        }
      }
      quickPeekEnabledTypes = Set<QuickPeekMediaType>.unmodifiable(parsed);
    } else if (json['photo_quick_peek_enabled'] == false) {
      // Legacy migration: users who previously turned off Photo QuickPeek keep photos off.
      quickPeekEnabledTypes = const <QuickPeekMediaType>{
        QuickPeekMediaType.videos,
      };
    }

    QuickPeekQualityMode quickPeekQualityMode = QuickPeekQualityMode.original;
    final quickPeekQualityStr = json['quick_peek_quality_mode'] as String?;
    for (final candidate in QuickPeekQualityMode.values) {
      if (candidate.name == quickPeekQualityStr) {
        quickPeekQualityMode = candidate;
        break;
      }
    }

    NativeWebAppMode? nativeWebAppMode;
    final webAppModeStr = json['native_web_app_mode'] as String?;
    for (final candidate in NativeWebAppMode.values) {
      if (candidate.name == webAppModeStr) {
        nativeWebAppMode = candidate;
        break;
      }
    }
    nativeWebAppMode ??= (json['open_in_native_web_apps'] == false)
        ? NativeWebAppMode.off
        : NativeWebAppMode.cloudAndLocal;

    DualPaneMode? dualPaneMode;
    final dualPaneModeStr = json['dual_pane_mode'] as String?;
    for (final candidate in DualPaneMode.values) {
      if (candidate.name == dualPaneModeStr) {
        dualPaneMode = candidate;
        break;
      }
    }
    dualPaneMode ??= (json['dual_pane_enabled'] == false)
        ? DualPaneMode.off
        : DualPaneMode.landscapeOnly;

    PreviewCacheEvictionMode previewCacheMode = PreviewCacheEvictionMode.size;
    final previewCacheModeStr = json['preview_cache_eviction_mode'] as String?;
    for (final candidate in PreviewCacheEvictionMode.values) {
      if (candidate.name == previewCacheModeStr) {
        previewCacheMode = candidate;
        break;
      }
    }

    final rawAgeHours = json['preview_cache_max_age_hours'] as int? ?? 24;
    final clampedAgeHours =
        rawAgeHours.clamp(minPreviewCacheAgeHours, maxPreviewCacheAgeHours);

    final rawSizeMb = json['preview_cache_max_size_mb'] as int? ?? 250;
    final clampedSizeMb =
        rawSizeMb.clamp(minPreviewCacheSizeMb, maxPreviewCacheSizeMb);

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

    final Map<String, bool> searchOverrides = {};
    final rawSearchOverrides = json['search_default_drive_overrides'];
    if (rawSearchOverrides is Map) {
      for (final entry in rawSearchOverrides.entries) {
        final key = entry.key?.toString().trim() ?? '';
        final val = entry.value;
        if (key.isNotEmpty && val is bool) {
          searchOverrides[key] = val;
        }
      }
    }

    return AppSettings(
      themeMode: mode,
      themePreset: preset,
      showHiddenFiles: json['show_hidden_files'] as bool? ?? false,
      showAllDeviceMounts: json['show_all_device_mounts'] as bool? ?? false,
      confirmDelete: json['confirm_delete'] as bool? ?? true,
      managedTrashEnabled: json['managed_trash_enabled'] as bool? ?? false,
      customDownloadPath: json['custom_download_path'] as String?,
      maxConcurrentTransfers:
          json['max_concurrent_transfers'] as int? ?? 4,
      dualPaneMode: dualPaneMode,
      sidebarShortcuts: sidebarShortcuts,
      appLockEnabled: json['app_lock_enabled'] as bool? ?? false,
      useBiometrics: json['use_biometrics'] as bool? ?? true,
      autoLockTimeoutMinutes:
          json['auto_lock_timeout_minutes'] as int? ?? 0,
      autostartOnBoot: json['autostart_on_boot'] as bool? ?? false,
      minimizeToTray: json['minimize_to_tray'] as bool? ?? true,
      useCustomTitleBar: json['use_custom_title_bar'] as bool? ?? true,
      transferNotificationsEnabled:
          json['transfer_notifications_enabled'] as bool? ?? true,
      syncNotificationsEnabled:
          json['sync_notifications_enabled'] as bool? ?? true,
      errorNotificationsEnabled:
          json['error_notifications_enabled'] as bool? ?? true,
      language: json['language'] as String? ?? 'en',
      longPressAction: longPressAction,
      navigationPrefetchMode: prefetchMode,
      thumbnailMode: thumbnailMode,
      previewCacheEvictionMode: previewCacheMode,
      previewCacheMaxAgeHours: clampedAgeHours,
      previewCacheMaxSizeMb: clampedSizeMb,
      nativeWebAppMode: nativeWebAppMode,
      quickPeekEnabledTypes: quickPeekEnabledTypes,
      quickPeekQualityMode: quickPeekQualityMode,
      searchIncludeCloudsByDefault:
          json['search_include_clouds_by_default'] as bool? ?? true,
      searchIncludeSharedByDefault:
          json['search_include_shared_by_default'] as bool? ?? true,
      searchIncludeLocalByDefault:
          json['search_include_local_by_default'] as bool? ?? false,
      searchDefaultDriveOverrides: Map<String, bool>.unmodifiable(searchOverrides),
    );
  }
  final ThemeMode themeMode;
  final AppThemePreset themePreset;
  final bool showHiddenFiles;
  final bool showAllDeviceMounts;
  final bool confirmDelete;
  final bool managedTrashEnabled;
  final String? customDownloadPath;
  final int maxConcurrentTransfers;
  final DualPaneMode dualPaneMode;

  /// Legacy compatibility getter: `true` whenever Dual-Pane is not explicitly [DualPaneMode.off].
  bool get dualPaneEnabled => dualPaneMode != DualPaneMode.off;

  final Set<SidebarShortcut> sidebarShortcuts;
  final bool appLockEnabled;
  final bool useBiometrics;
  final int autoLockTimeoutMinutes;
  final bool autostartOnBoot;
  final bool minimizeToTray;
  final bool useCustomTitleBar;
  final bool transferNotificationsEnabled;
  final bool syncNotificationsEnabled;
  final bool errorNotificationsEnabled;
  final String language; // 'en', 'it', 'fr', 'pl', 'es', 'ar', or 'system'
  final LongPressAction longPressAction;
  final NavigationPrefetchMode navigationPrefetchMode;
  final ThumbnailMode thumbnailMode;
  final PreviewCacheEvictionMode previewCacheEvictionMode;
  final int previewCacheMaxAgeHours;
  final int previewCacheMaxSizeMb;
  final NativeWebAppMode nativeWebAppMode;
  final Set<QuickPeekMediaType> quickPeekEnabledTypes;
  final QuickPeekQualityMode quickPeekQualityMode;

  /// Whether at least one media type is configured to open in QuickPeek on tap.
  bool get isQuickPeekEnabled => quickPeekEnabledTypes.isNotEmpty;

  /// Whether tapping supported photos opens them in QuickPeek.
  bool get photoQuickPeekEnabled =>
      quickPeekEnabledTypes.contains(QuickPeekMediaType.photos);

  /// Whether tapping supported videos opens them in QuickPeek.
  bool get videoQuickPeekEnabled =>
      quickPeekEnabledTypes.contains(QuickPeekMediaType.videos);

  /// Whether native web apps are enabled for cloud accounts and Shared with me.
  bool get openInNativeWebApps => nativeWebAppMode != NativeWebAppMode.off;

  /// Whether local/downloaded cloud doc shortcuts, synced docs, and UnifyCloud downloads
  /// also open in native web apps / browser by default.
  bool get openLocalInNativeWebApps =>
      nativeWebAppMode == NativeWebAppMode.cloudAndLocal;
  final bool searchIncludeCloudsByDefault;
  final bool searchIncludeSharedByDefault;
  final bool searchIncludeLocalByDefault;
  final Map<String, bool> searchDefaultDriveOverrides;

  /// Whether connected cloud remote [remoteName] is included in the default global search scope.
  bool isCloudIncludedInDefaultSearch(String remoteName) {
    return searchDefaultDriveOverrides[remoteName] ??
        searchIncludeCloudsByDefault;
  }

  /// Whether [remoteName]'s "Shared with me" source is included in the default global search scope.
  bool isSharedIncludedInDefaultSearch(String remoteName) {
    return searchDefaultDriveOverrides[SharedRemoteKey.forRemote(remoteName)] ??
        searchIncludeSharedByDefault;
  }

  /// Whether local device disk [mountRemoteName] is included in the default global search scope.
  bool isLocalIncludedInDefaultSearch(String mountRemoteName) {
    return searchDefaultDriveOverrides[mountRemoteName] ??
        searchIncludeLocalByDefault;
  }

  /// Resolves the ordered list of target remote keys searched when no per-search
  /// drive override is active in Global Search.
  List<String> resolveDefaultSearchTargets({
    required List<CloudRemote> remotes,
    required List<DeviceMount> mounts,
  }) {
    final targets = <String>{};
    for (final r in remotes) {
      if (isCloudIncludedInDefaultSearch(r.name)) {
        targets.add(r.name);
      }
      if (r.supportsShared && isSharedIncludedInDefaultSearch(r.name)) {
        targets.add(SharedRemoteKey.forRemote(r.name));
      }
    }
    for (final m in mounts) {
      if (isLocalIncludedInDefaultSearch(m.remoteName)) {
        targets.add(m.remoteName);
      }
    }
    return targets.toList();
  }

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
    bool? managedTrashEnabled,
    String? Function()? customDownloadPath,
    int? maxConcurrentTransfers,
    DualPaneMode? dualPaneMode,
    bool? dualPaneEnabled,
    Set<SidebarShortcut>? sidebarShortcuts,
    bool? appLockEnabled,
    bool? useBiometrics,
    int? autoLockTimeoutMinutes,
    bool? autostartOnBoot,
    bool? minimizeToTray,
    bool? useCustomTitleBar,
    bool? transferNotificationsEnabled,
    bool? syncNotificationsEnabled,
    bool? errorNotificationsEnabled,
    String? language,
    LongPressAction? longPressAction,
    NavigationPrefetchMode? navigationPrefetchMode,
    ThumbnailMode? thumbnailMode,
    PreviewCacheEvictionMode? previewCacheEvictionMode,
    int? previewCacheMaxAgeHours,
    int? previewCacheMaxSizeMb,
    NativeWebAppMode? nativeWebAppMode,
    bool? openInNativeWebApps,
    Set<QuickPeekMediaType>? quickPeekEnabledTypes,
    bool? photoQuickPeekEnabled,
    QuickPeekQualityMode? quickPeekQualityMode,
    bool? searchIncludeCloudsByDefault,
    bool? searchIncludeSharedByDefault,
    bool? searchIncludeLocalByDefault,
    Map<String, bool>? searchDefaultDriveOverrides,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      themePreset: themePreset ?? this.themePreset,
      showHiddenFiles: showHiddenFiles ?? this.showHiddenFiles,
      showAllDeviceMounts: showAllDeviceMounts ?? this.showAllDeviceMounts,
      confirmDelete: confirmDelete ?? this.confirmDelete,
      managedTrashEnabled: managedTrashEnabled ?? this.managedTrashEnabled,
      customDownloadPath: customDownloadPath != null
          ? customDownloadPath()
          : this.customDownloadPath,
      maxConcurrentTransfers:
          maxConcurrentTransfers ?? this.maxConcurrentTransfers,
      dualPaneMode: dualPaneMode ??
          (dualPaneEnabled != null
              ? (dualPaneEnabled ? DualPaneMode.always : DualPaneMode.off)
              : this.dualPaneMode),
      sidebarShortcuts: sidebarShortcuts != null
          ? Set<SidebarShortcut>.unmodifiable(sidebarShortcuts)
          : this.sidebarShortcuts,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      useBiometrics: useBiometrics ?? this.useBiometrics,
      autoLockTimeoutMinutes:
          autoLockTimeoutMinutes ?? this.autoLockTimeoutMinutes,
      autostartOnBoot: autostartOnBoot ?? this.autostartOnBoot,
      minimizeToTray: minimizeToTray ?? this.minimizeToTray,
      useCustomTitleBar: useCustomTitleBar ?? this.useCustomTitleBar,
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
      thumbnailMode: thumbnailMode ?? this.thumbnailMode,
      previewCacheEvictionMode:
          previewCacheEvictionMode ?? this.previewCacheEvictionMode,
      previewCacheMaxAgeHours: previewCacheMaxAgeHours != null
          ? previewCacheMaxAgeHours.clamp(
              minPreviewCacheAgeHours,
              maxPreviewCacheAgeHours,
            )
          : this.previewCacheMaxAgeHours,
      previewCacheMaxSizeMb: previewCacheMaxSizeMb != null
          ? previewCacheMaxSizeMb.clamp(
              minPreviewCacheSizeMb,
              maxPreviewCacheSizeMb,
            )
          : this.previewCacheMaxSizeMb,
      nativeWebAppMode: nativeWebAppMode ??
          (openInNativeWebApps != null
              ? (openInNativeWebApps
                  ? NativeWebAppMode.cloudAndLocal
                  : NativeWebAppMode.off)
              : this.nativeWebAppMode),
      quickPeekEnabledTypes: quickPeekEnabledTypes != null
          ? Set<QuickPeekMediaType>.unmodifiable(quickPeekEnabledTypes)
          : (photoQuickPeekEnabled != null
              ? Set<QuickPeekMediaType>.unmodifiable(
                  photoQuickPeekEnabled
                      ? {...this.quickPeekEnabledTypes, QuickPeekMediaType.photos}
                      : this.quickPeekEnabledTypes.where(
                            (t) => t != QuickPeekMediaType.photos,
                          ),
                )
              : this.quickPeekEnabledTypes),
      quickPeekQualityMode: quickPeekQualityMode ?? this.quickPeekQualityMode,
      searchIncludeCloudsByDefault:
          searchIncludeCloudsByDefault ?? this.searchIncludeCloudsByDefault,
      searchIncludeSharedByDefault:
          searchIncludeSharedByDefault ?? this.searchIncludeSharedByDefault,
      searchIncludeLocalByDefault:
          searchIncludeLocalByDefault ?? this.searchIncludeLocalByDefault,
      searchDefaultDriveOverrides: searchDefaultDriveOverrides != null
          ? Map<String, bool>.unmodifiable(searchDefaultDriveOverrides)
          : this.searchDefaultDriveOverrides,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'theme_mode': themeMode.name,
      'theme_style': themePreset.name,
      'show_hidden_files': showHiddenFiles,
      'show_all_device_mounts': showAllDeviceMounts,
      'confirm_delete': confirmDelete,
      'managed_trash_enabled': managedTrashEnabled,
      'custom_download_path': customDownloadPath,
      'max_concurrent_transfers': maxConcurrentTransfers,
      'dual_pane_mode': dualPaneMode.name,
      'dual_pane_enabled': dualPaneEnabled,
      'sidebar_shortcuts': sidebarShortcuts.map((s) => s.name).toList(),
      'app_lock_enabled': appLockEnabled,
      'use_biometrics': useBiometrics,
      'auto_lock_timeout_minutes': autoLockTimeoutMinutes,
      'autostart_on_boot': autostartOnBoot,
      'minimize_to_tray': minimizeToTray,
      'use_custom_title_bar': useCustomTitleBar,
      'transfer_notifications_enabled': transferNotificationsEnabled,
      'sync_notifications_enabled': syncNotificationsEnabled,
      'error_notifications_enabled': errorNotificationsEnabled,
      'language': language,
      'long_press_action': longPressAction.name,
      'navigation_prefetch_mode': navigationPrefetchMode.name,
      'thumbnail_mode': thumbnailMode.name,
      'preview_cache_eviction_mode': previewCacheEvictionMode.name,
      'preview_cache_max_age_hours': previewCacheMaxAgeHours,
      'preview_cache_max_size_mb': previewCacheMaxSizeMb,
      'native_web_app_mode': nativeWebAppMode.name,
      'open_in_native_web_apps': openInNativeWebApps,
      'quick_peek_enabled_types':
          quickPeekEnabledTypes.map((t) => t.name).toList(),
      'photo_quick_peek_enabled': photoQuickPeekEnabled,
      'quick_peek_quality_mode': quickPeekQualityMode.name,
      'search_include_clouds_by_default': searchIncludeCloudsByDefault,
      'search_include_shared_by_default': searchIncludeSharedByDefault,
      'search_include_local_by_default': searchIncludeLocalByDefault,
      'search_default_drive_overrides': searchDefaultDriveOverrides,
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
        other.managedTrashEnabled == managedTrashEnabled &&
        other.customDownloadPath == customDownloadPath &&
        other.maxConcurrentTransfers == maxConcurrentTransfers &&
        other.dualPaneMode == dualPaneMode &&
        setEquals(other.sidebarShortcuts, sidebarShortcuts) &&
        other.appLockEnabled == appLockEnabled &&
        other.useBiometrics == useBiometrics &&
        other.autoLockTimeoutMinutes == autoLockTimeoutMinutes &&
        other.autostartOnBoot == autostartOnBoot &&
        other.minimizeToTray == minimizeToTray &&
        other.useCustomTitleBar == useCustomTitleBar &&
        other.transferNotificationsEnabled == transferNotificationsEnabled &&
        other.syncNotificationsEnabled == syncNotificationsEnabled &&
        other.errorNotificationsEnabled == errorNotificationsEnabled &&
        other.language == language &&
        other.longPressAction == longPressAction &&
        other.navigationPrefetchMode == navigationPrefetchMode &&
        other.thumbnailMode == thumbnailMode &&
        other.previewCacheEvictionMode == previewCacheEvictionMode &&
        other.previewCacheMaxAgeHours == previewCacheMaxAgeHours &&
        other.previewCacheMaxSizeMb == previewCacheMaxSizeMb &&
        other.nativeWebAppMode == nativeWebAppMode &&
        setEquals(other.quickPeekEnabledTypes, quickPeekEnabledTypes) &&
        other.quickPeekQualityMode == quickPeekQualityMode &&
        other.searchIncludeCloudsByDefault == searchIncludeCloudsByDefault &&
        other.searchIncludeSharedByDefault == searchIncludeSharedByDefault &&
        other.searchIncludeLocalByDefault == searchIncludeLocalByDefault &&
        mapEquals(
          other.searchDefaultDriveOverrides,
          searchDefaultDriveOverrides,
        );
  }

  @override
  int get hashCode => Object.hashAll([
        themeMode,
        themePreset,
        showHiddenFiles,
        showAllDeviceMounts,
        confirmDelete,
        managedTrashEnabled,
        customDownloadPath,
        maxConcurrentTransfers,
        dualPaneMode,
        Object.hashAllUnordered(sidebarShortcuts),
        appLockEnabled,
        useBiometrics,
        autoLockTimeoutMinutes,
        autostartOnBoot,
        minimizeToTray,
        useCustomTitleBar,
        transferNotificationsEnabled,
        syncNotificationsEnabled,
        errorNotificationsEnabled,
        language,
        longPressAction,
        navigationPrefetchMode,
        thumbnailMode,
        previewCacheEvictionMode,
        previewCacheMaxAgeHours,
        previewCacheMaxSizeMb,
        nativeWebAppMode,
        Object.hashAllUnordered(quickPeekEnabledTypes),
        quickPeekQualityMode,
        searchIncludeCloudsByDefault,
        searchIncludeSharedByDefault,
        searchIncludeLocalByDefault,
        Object.hashAllUnordered(
          searchDefaultDriveOverrides.entries
              .map((e) => Object.hash(e.key, e.value)),
        ),
      ]);
}
