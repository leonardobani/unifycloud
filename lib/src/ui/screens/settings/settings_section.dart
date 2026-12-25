import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../models/settings_models.dart';
import 'settings_shared_widgets.dart';

/// Top-level categories displayed in the Settings hub / master-detail sidebar.
enum SettingsSection {
  appearance,
  files,
  storage,
  notifications,
  desktop,
  security,
  about,
}

/// Returns whether desktop-only system integration settings apply on this platform.
bool isDesktopSettingsPlatform() =>
    !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

/// Returns the ordered list of settings sections available on the current platform.
List<SettingsSection> availableSettingsSections({bool? isDesktopOverride}) {
  final isDesktop = isDesktopOverride ?? isDesktopSettingsPlatform();
  return [
    SettingsSection.appearance,
    SettingsSection.files,
    SettingsSection.storage,
    SettingsSection.notifications,
    if (isDesktop) SettingsSection.desktop,
    SettingsSection.security,
    SettingsSection.about,
  ];
}

/// Display metadata for a [SettingsSection] tile in the category hub or sidebar.
class SettingsCategoryMeta {
  const SettingsCategoryMeta({
    required this.section,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.useLogo = false,
    this.iconColor,
  });

  final SettingsSection section;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool useLogo;
  final Color? iconColor;
}

/// Resolves localized title, live summary subtitle, and icon metadata for [section].
SettingsCategoryMeta settingsCategoryMeta(
  SettingsSection section,
  AppSettings settings,
  AppLocalizations l10n,
  ColorScheme colorScheme,
) {
  switch (section) {
    case SettingsSection.appearance:
      final modeLabel = switch (settings.themeMode) {
        ThemeMode.system => l10n.themeSystem,
        ThemeMode.light => l10n.themeLight,
        ThemeMode.dark => l10n.themeDark,
      };
      final presetLabel = themePresetTitle(settings.themePreset, l10n);
      final langLabel = getLanguageDisplayName(settings.language, l10n);
      return SettingsCategoryMeta(
        section: section,
        title: l10n.appearanceAndTheme,
        subtitle: '$modeLabel • $presetLabel • $langLabel',
        icon: Icons.palette_outlined,
        iconColor: colorScheme.primary,
      );
    case SettingsSection.files:
      return SettingsCategoryMeta(
        section: section,
        title: l10n.filesAndExploration,
        subtitle: l10n.settingsFilesCategorySubtitle,
        icon: Icons.folder_outlined,
        iconColor: colorScheme.primary,
      );
    case SettingsSection.storage:
      return SettingsCategoryMeta(
        section: section,
        title: l10n.settingsStorageAndCache,
        subtitle: l10n.settingsStorageAndCacheSubtitle,
        icon: Icons.sd_storage_outlined,
        iconColor: colorScheme.primary,
      );
    case SettingsSection.notifications:
      return SettingsCategoryMeta(
        section: section,
        title: l10n.notificationsTitle,
        subtitle: l10n.settingsNotificationsCategorySubtitle,
        icon: Icons.notifications_outlined,
        iconColor: colorScheme.primary,
      );
    case SettingsSection.desktop:
      return SettingsCategoryMeta(
        section: section,
        title: l10n.desktopAndSystem,
        subtitle: l10n.desktopAndSystemSubtitle,
        icon: Icons.desktop_windows_rounded,
        iconColor: colorScheme.primary,
      );
    case SettingsSection.security:
      return SettingsCategoryMeta(
        section: section,
        title: l10n.securityAndEncryption,
        subtitle: l10n.settingsSecurityCategorySubtitle,
        icon: Icons.security,
        iconColor: Colors.green,
      );
    case SettingsSection.about:
      return SettingsCategoryMeta(
        section: section,
        title: l10n.aboutUnifyCloud,
        subtitle: l10n.settingsAboutCategorySubtitle,
        icon: Icons.info_outline_rounded,
        useLogo: true,
      );
  }
}

/// Returns the localized category title for [section].
String settingsSectionTitle(SettingsSection section, AppLocalizations l10n) {
  switch (section) {
    case SettingsSection.appearance:
      return l10n.appearanceAndTheme;
    case SettingsSection.files:
      return l10n.filesAndExploration;
    case SettingsSection.storage:
      return l10n.settingsStorageAndCache;
    case SettingsSection.notifications:
      return l10n.notificationsTitle;
    case SettingsSection.desktop:
      return l10n.desktopAndSystem;
    case SettingsSection.security:
      return l10n.securityAndEncryption;
    case SettingsSection.about:
      return l10n.aboutUnifyCloud;
  }
}

/// Searchable index entry mapping an individual setting to its parent [SettingsSection].
class SettingsSearchEntry {
  const SettingsSearchEntry({
    required this.id,
    required this.section,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.categoryTitle,
    this.keywords = const [],
  });

  final String id;
  final SettingsSection section;
  final IconData icon;
  final String title;
  final String subtitle;
  final String categoryTitle;
  final List<String> keywords;
}

/// Builds the full localized search index of individual settings across all available sections.
List<SettingsSearchEntry> buildSettingsSearchEntries(
  AppLocalizations l10n, {
  bool? isDesktopOverride,
}) {
  final isDesktop = isDesktopOverride ?? isDesktopSettingsPlatform();
  final appearanceCat = l10n.appearanceAndTheme;
  final filesCat = l10n.filesAndExploration;
  final storageCat = l10n.settingsStorageAndCache;
  final notificationsCat = l10n.notificationsTitle;
  final desktopCat = l10n.desktopAndSystem;
  final securityCat = l10n.securityAndEncryption;
  final aboutCat = l10n.aboutUnifyCloud;

  return [
    // Appearance & Language
    SettingsSearchEntry(
      id: 'theme_mode',
      section: SettingsSection.appearance,
      icon: Icons.brightness_auto_outlined,
      title: l10n.settingsThemeCardTitle,
      subtitle: l10n.chooseVisualThemeSubtitle,
      categoryTitle: appearanceCat,
      keywords: [
        'theme',
        'dark',
        'light',
        'system',
        l10n.themeDark,
        l10n.themeLight,
        l10n.themeSystem,
        l10n.themeCosmicName,
        l10n.themeLogoName,
        l10n.themeDynamicName,
        l10n.themeClassicName,
      ],
    ),
    SettingsSearchEntry(
      id: 'language',
      section: SettingsSection.appearance,
      icon: Icons.language_outlined,
      title: l10n.language,
      subtitle: l10n.languageSubtitle,
      categoryTitle: appearanceCat,
      keywords: [
        'language',
        'locale',
        'translation',
        l10n.langEnglish,
        l10n.langItalian,
        l10n.langFrench,
        l10n.langSpanish,
        l10n.langPolish,
        l10n.langArabic,
      ],
    ),

    // Files & Exploration
    SettingsSearchEntry(
      id: 'hidden_files',
      section: SettingsSection.files,
      icon: Icons.visibility_outlined,
      title: l10n.showHiddenFiles,
      subtitle: l10n.showHiddenFilesSubtitle,
      categoryTitle: filesCat,
      keywords: const ['hidden', 'dotfiles', '.env'],
    ),
    SettingsSearchEntry(
      id: 'device_mounts',
      section: SettingsSection.files,
      icon: Icons.storage_outlined,
      title: l10n.showAllDeviceMountsTitle,
      subtitle: l10n.showAllDeviceMountsSubtitle,
      categoryTitle: filesCat,
      keywords: const ['mounts', 'drives', 'usb', 'disks'],
    ),
    SettingsSearchEntry(
      id: 'confirm_delete',
      section: SettingsSection.files,
      icon: Icons.delete_sweep_outlined,
      title: l10n.confirmBeforeDelete,
      subtitle: l10n.confirmBeforeDeleteSubtitle,
      categoryTitle: filesCat,
      keywords: const ['delete', 'confirm', 'trash'],
    ),
    SettingsSearchEntry(
      id: 'open_in_native_web_apps',
      section: SettingsSection.files,
      icon: Icons.open_in_browser_outlined,
      title: l10n.openInNativeWebAppsTitle,
      subtitle: l10n.nativeWebAppModeCloudAndLocalDesc,
      categoryTitle: filesCat,
      keywords: [
        'web',
        'browser',
        'native',
        'google',
        'docs',
        'sheets',
        'slides',
        'gdoc',
        'gsheet',
        'gslides',
        'local',
        'downloaded',
        'microsoft',
        'office',
        'word',
        'excel',
        'powerpoint',
        'onedrive',
        'shared',
        l10n.nativeWebAppModeCloudOnly,
        l10n.nativeWebAppModeCloudAndLocal,
        l10n.nativeWebAppModeOff,
      ],
    ),
    SettingsSearchEntry(
      id: 'photo_quick_peek',
      section: SettingsSection.files,
      icon: Icons.preview_outlined,
      title: l10n.quickPeekViewerTitle,
      subtitle: l10n.quickPeekViewerDesc,
      categoryTitle: filesCat,
      keywords: [
        'photo',
        'photos',
        'video',
        'videos',
        'movie',
        'player',
        'image',
        'images',
        'gallery',
        'quickpeek',
        'quick peek',
        'viewer',
        'preview',
        'zoom',
        l10n.quickPeekTypePhotos,
        l10n.quickPeekTypeVideos,
      ],
    ),
    SettingsSearchEntry(
      id: 'quick_peek_quality',
      section: SettingsSection.files,
      icon: Icons.high_quality_outlined,
      title: l10n.quickPeekQualityTitle,
      subtitle: l10n.quickPeekQualityDesc,
      categoryTitle: filesCat,
      keywords: [
        'photo',
        'quality',
        'resolution',
        'original',
        'hd',
        'preview',
        'data saver',
        'quickpeek',
        l10n.quickPeekQualityOriginal,
        l10n.quickPeekQualityHdPreview,
      ],
    ),
    SettingsSearchEntry(
      id: 'default_search_scope',
      section: SettingsSection.files,
      icon: Icons.manage_search_outlined,
      title: l10n.defaultSearchScopeTitle,
      subtitle: l10n.defaultSearchScopeDesc,
      categoryTitle: filesCat,
      keywords: [
        'search',
        'global',
        'default',
        'scope',
        'drives',
        'clouds',
        'shared',
        'local',
        l10n.defaultSearchScopeCategoryClouds,
        l10n.defaultSearchScopeCategoryShared,
        l10n.defaultSearchScopeCategoryLocal,
      ],
    ),
    SettingsSearchEntry(
      id: 'dual_pane',
      section: SettingsSection.files,
      icon: Icons.splitscreen,
      title: l10n.dualPaneMode,
      subtitle: l10n.dualPaneModeLandscapeOnlyDesc,
      categoryTitle: filesCat,
      keywords: [
        'commander',
        'split',
        'dual',
        'pane',
        'landscape',
        'orientation',
        l10n.dualPaneModeAlways,
        l10n.dualPaneModeLandscapeOnly,
        l10n.dualPaneModeOff,
      ],
    ),
    SettingsSearchEntry(
      id: 'sidebar_shortcuts',
      section: SettingsSection.files,
      icon: Icons.dashboard_customize_outlined,
      title: l10n.showSidebarShortcuts,
      subtitle: l10n.showSidebarShortcutsSubtitle,
      categoryTitle: filesCat,
      keywords: const ['sidebar', 'shortcuts', 'quick'],
    ),
    SettingsSearchEntry(
      id: 'long_press',
      section: SettingsSection.files,
      icon: Icons.touch_app_outlined,
      title: l10n.longPressActionTitle,
      subtitle: l10n.longPressActionSelectDesc,
      categoryTitle: filesCat,
      keywords: [
        'long press',
        'gesture',
        'tap',
        l10n.longPressActionSelect,
        l10n.longPressActionMove,
        l10n.longPressActionMenu,
        l10n.longPressActionCut,
      ],
    ),

    // Storage, Downloads & Cache
    SettingsSearchEntry(
      id: 'download_folder',
      section: SettingsSection.storage,
      icon: Icons.downloading_outlined,
      title: l10n.defaultDownloadFolder,
      subtitle: l10n.defaultDownloadFolderSystem,
      categoryTitle: storageCat,
      keywords: const ['download', 'folder', 'path', 'directory'],
    ),
    SettingsSearchEntry(
      id: 'prefetch_mode',
      section: SettingsSection.storage,
      icon: Icons.bolt_outlined,
      title: l10n.navigationPrefetchTitle,
      subtitle: l10n.prefetchModeBalancedDesc,
      categoryTitle: storageCat,
      keywords: [
        'prefetch',
        'preload',
        'cache',
        'speed',
        'performance',
        l10n.prefetchModeOff,
        l10n.prefetchModeBalanced,
        l10n.prefetchModeAggressive,
      ],
    ),
    SettingsSearchEntry(
      id: 'file_thumbnails',
      section: SettingsSection.storage,
      icon: Icons.photo_library_outlined,
      title: l10n.fileThumbnailsTitle,
      subtitle: l10n.thumbnailModeWifiAndLocalDesc,
      categoryTitle: storageCat,
      keywords: [
        'thumbnails',
        'miniature',
        'miniatures',
        'photos',
        'images',
        'pdf',
        'video',
        'preview',
        'mobile data',
        'wifi',
        'bandwidth',
        l10n.thumbnailModeOff,
        l10n.thumbnailModeWifiAndLocal,
        l10n.thumbnailModeAlways,
      ],
    ),
    SettingsSearchEntry(
      id: 'preview_cache',
      section: SettingsSection.storage,
      icon: Icons.cached_rounded,
      title: l10n.previewCacheTitle,
      subtitle: l10n.previewCacheSubtitle,
      categoryTitle: storageCat,
      keywords: [
        'cache',
        'preview',
        'storage',
        'clear',
        l10n.previewCacheClearButton,
        l10n.previewCacheTriggerTime,
        l10n.previewCacheTriggerSize,
      ],
    ),

    // Notifications
    SettingsSearchEntry(
      id: 'transfer_notifications',
      section: SettingsSection.notifications,
      icon: Icons.swap_vert_circle_outlined,
      title: l10n.transferNotificationsTitle,
      subtitle: l10n.transferNotificationsSubtitle,
      categoryTitle: notificationsCat,
      keywords: const ['notifications', 'transfer', 'upload', 'download'],
    ),
    SettingsSearchEntry(
      id: 'sync_notifications',
      section: SettingsSection.notifications,
      icon: Icons.sync_outlined,
      title: l10n.syncNotificationsTitle,
      subtitle: l10n.syncNotificationsSubtitle,
      categoryTitle: notificationsCat,
      keywords: const ['notifications', 'sync', 'backup'],
    ),
    SettingsSearchEntry(
      id: 'error_notifications',
      section: SettingsSection.notifications,
      icon: Icons.bug_report_outlined,
      title: l10n.errorNotificationsTitle,
      subtitle: l10n.errorNotificationsSubtitle,
      categoryTitle: notificationsCat,
      keywords: const ['notifications', 'error', 'alert', 'bug'],
    ),

    // Desktop & System
    if (isDesktop) ...[
      SettingsSearchEntry(
        id: 'autostart',
        section: SettingsSection.desktop,
        icon: Icons.power_settings_new_rounded,
        title: l10n.autostartOnBoot,
        subtitle: l10n.autostartOnBootSubtitle,
        categoryTitle: desktopCat,
        keywords: const ['autostart', 'boot', 'login', 'startup'],
      ),
      SettingsSearchEntry(
        id: 'minimize_to_tray',
        section: SettingsSection.desktop,
        icon: Icons.vertical_align_bottom_rounded,
        title: l10n.minimizeToTray,
        subtitle: l10n.minimizeToTraySubtitle,
        categoryTitle: desktopCat,
        keywords: const ['tray', 'minimize', 'background', 'close'],
      ),
      SettingsSearchEntry(
        id: 'custom_title_bar',
        section: SettingsSection.desktop,
        icon: Icons.web_asset_outlined,
        title: l10n.customTitleBar,
        subtitle: l10n.customTitleBarSubtitle,
        categoryTitle: desktopCat,
        keywords: const [
          'titlebar',
          'title bar',
          'header',
          'window',
          'decorations',
          'frame',
        ],
      ),
    ],

    // Security & Encryption
    SettingsSearchEntry(
      id: 'app_lock',
      section: SettingsSection.security,
      icon: Icons.lock_outline_rounded,
      title: l10n.appLock,
      subtitle: l10n.appLockSubtitle,
      categoryTitle: securityCat,
      keywords: [
        'lock',
        'pin',
        'biometrics',
        'fingerprint',
        'password',
        l10n.changePin,
        l10n.biometricAuth,
        l10n.autoLock,
      ],
    ),
    SettingsSearchEntry(
      id: 'sync_accounts',
      section: SettingsSection.security,
      icon: Icons.sync_outlined,
      title: l10n.syncCloudAccounts,
      subtitle: l10n.syncCloudAccountsSubtitle,
      categoryTitle: securityCat,
      keywords: const ['cloud', 'accounts', 'remotes', 'sync', 'refresh'],
    ),
    SettingsSearchEntry(
      id: 'clear_credentials',
      section: SettingsSection.security,
      icon: Icons.delete_forever_outlined,
      title: l10n.clearAllCredentials,
      subtitle: l10n.clearAllCredentialsSubtitle,
      categoryTitle: securityCat,
      keywords: const ['clear', 'credentials', 'logout', 'reset', 'wipe'],
    ),

    // About UnifyCloud
    SettingsSearchEntry(
      id: 'quick_guide',
      section: SettingsSection.about,
      icon: Icons.auto_stories_outlined,
      title: l10n.quickGuideTitle,
      subtitle: l10n.quickGuideSettingsSubtitle,
      categoryTitle: aboutCat,
      keywords: const [
        'tutorial',
        'guide',
        'onboarding',
        'setup',
        'wizard',
        'help',
        'walkthrough',
        'tips',
      ],
    ),
    SettingsSearchEntry(
      id: 'feedback',
      section: SettingsSection.about,
      icon: Icons.mail_outline_rounded,
      title: l10n.feedbackButton,
      subtitle: l10n.feedbackDialogSubtitle,
      categoryTitle: aboutCat,
      keywords: [
        'email',
        'mail',
        'mailto',
        'feedback',
        'feature',
        'suggest',
        'suggestion',
        'help',
        'bug',
        'contact',
        'issue',
        'support',
        'gitlab',
        l10n.feedbackDialogTitle,
        l10n.feedbackTopicFeature,
        l10n.feedbackTopicHelp,
        l10n.feedbackTopicBug,
        l10n.feedbackTopicOther,
      ],
    ),
    SettingsSearchEntry(
      id: 'about',
      section: SettingsSection.about,
      icon: Icons.info_outline_rounded,
      title: l10n.aboutUnifyCloud,
      subtitle: l10n.appVersion,
      categoryTitle: aboutCat,
      keywords: [
        'about',
        'version',
        'license',
        'gpl',
        'website',
        'wiki',
        'gitlab',
        'liberapay',
        'kofi',
        'ko-fi',
        'donate',
        'support',
        l10n.websiteLink,
        l10n.wikiLink,
        l10n.viewSourceOnGitLab,
        l10n.donateButton,
        l10n.supportLiberapayTitle,
      ],
    ),
  ];
}

final RegExp _settingsSearchWhitespaceRegex = RegExp(r'\s+');

/// Filters [entries] with case-insensitive multi-token matching across title,
/// subtitle, category title, and keywords.
List<SettingsSearchEntry> filterSettingsSearchEntries(
  List<SettingsSearchEntry> entries,
  String query,
) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return const [];
  final tokens = normalized.split(_settingsSearchWhitespaceRegex);

  return entries.where((entry) {
    final haystack = [
      entry.title,
      entry.subtitle,
      entry.categoryTitle,
      ...entry.keywords,
    ].join(' ').toLowerCase();

    return tokens.every(haystack.contains);
  }).toList();
}
