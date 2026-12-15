import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../models/settings_models.dart';
import '../../providers/app_lock_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/app_lock_service.dart';
import '../../services/desktop_autostart_service.dart';
import '../../services/notification_service.dart';
import '../screens/settings/settings_section.dart';
import '../screens/settings/settings_shared_widgets.dart';
import 'donate_dialog.dart';
import 'feedback_dialog.dart';
import 'pin_setup_dialog.dart';
import 'unify_cloud_logo.dart';

/// Outcome returned when [QuickGuideDialog] closes.
enum QuickGuideAction {
  skipped,
  completed,
  connectCloud,
}

/// Interactive settings-aligned Setup Wizard & Quick Guide modal.
///
/// Mirrors [availableSettingsSections] (7 pages on Desktop, 6 on Mobile):
/// 1. Welcome & Language (plain-language app intro + live language selector)
/// 2. Files & Exploration (Dual-Pane, QuickPeek, Native Web Apps, Long-Press)
/// 3. Storage, Downloads & Cache (Download folder, Thumbnails, Prefetch, Cache policy)
/// 4. Notifications (proactive OS permission prompt + Transfer/Sync/Error toggles)
/// 5. Desktop & System (Desktop only: Autostart on Boot & Minimize to Tray)
/// 6. Security & Encryption (Zero-plaintext & Vaults info + App Lock PIN/Biometrics/Auto-Lock)
/// 7. Active Development & Support (Contact/Feedback, Free & Donate, Wiki)
class QuickGuideDialog extends ConsumerStatefulWidget {
  const QuickGuideDialog({
    super.key,
    this.showConnectCloudAction = false,
    this.isDesktopOverride,
  });

  final bool showConnectCloudAction;

  /// Optional platform override primarily for deterministic widget testing of
  /// both the 7-page desktop wizard and the 6-page mobile wizard.
  final bool? isDesktopOverride;

  static Future<QuickGuideAction?> show(
    BuildContext context, {
    bool showConnectCloudAction = false,
    bool? isDesktopOverride,
  }) {
    return showDialog<QuickGuideAction>(
      context: context,
      builder: (_) => QuickGuideDialog(
        showConnectCloudAction: showConnectCloudAction,
        isDesktopOverride: isDesktopOverride,
      ),
    );
  }

  @override
  ConsumerState<QuickGuideDialog> createState() => _QuickGuideDialogState();
}

class _QuickGuideDialogState extends ConsumerState<QuickGuideDialog> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  bool _notificationPermissionPromptedOnPage = false;
  bool? _notificationPermissionGranted;
  bool _requestingNotificationPermission = false;

  List<SettingsSection> get _sections =>
      availableSettingsSections(isDesktopOverride: widget.isDesktopOverride);

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    final pageCount = _sections.length;
    if (index < 0 || index >= pageCount) return;
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _requestNotificationPermission({bool force = false}) async {
    if (_requestingNotificationPermission) return;
    setState(() => _requestingNotificationPermission = true);
    try {
      final granted = await ref
          .read(appNotificationServiceProvider)
          .requestPermissionsIfNeeded(force: force);
      if (mounted) {
        setState(() {
          _notificationPermissionGranted = granted;
          _requestingNotificationPermission = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _requestingNotificationPermission = false);
      }
    }
  }

  void _handlePageChanged(int index, List<SettingsSection> sections) {
    setState(() => _currentPage = index);
    if (index >= 0 &&
        index < sections.length &&
        sections[index] == SettingsSection.notifications &&
        !_notificationPermissionPromptedOnPage) {
      _notificationPermissionPromptedOnPage = true;
      final settings = ref.read(settingsProvider);
      final anyEnabled = settings.transferNotificationsEnabled ||
          settings.syncNotificationsEnabled ||
          settings.errorNotificationsEnabled;
      if (anyEnabled) {
        unawaited(_requestNotificationPermission());
      }
    }
  }

  String _stepLabel(SettingsSection section, AppLocalizations l10n) {
    switch (section) {
      case SettingsSection.appearance:
        return l10n.quickGuideStepWelcome;
      case SettingsSection.about:
        return l10n.quickGuideAboutTitle;
      case SettingsSection.files:
      case SettingsSection.storage:
      case SettingsSection.notifications:
      case SettingsSection.desktop:
      case SettingsSection.security:
        return settingsSectionTitle(section, l10n);
    }
  }

  Widget _buildHeroHeader({
    required BuildContext context,
    required Widget visual,
    required Color tint,
    required String title,
    required String body,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Center(child: visual),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          body,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildWelcomePage(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeroHeader(
            context: context,
            visual: const UnifyCloudLogo(size: 32),
            tint: cs.primary,
            title: l10n.quickGuidePage1Title,
            body: l10n.quickGuidePage1Body,
          ),
          const SizedBox(height: 16),
          Text(
            l10n.language,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          LanguageSelector(
            languageCode: settings.language,
            onChanged: notifier.setLanguage,
            l10n: l10n,
            dropdownKey: const ValueKey('quick_guide_language_dropdown'),
          ),
          const SizedBox(height: 16),
          _IntroFeatureTile(
            icon: Icons.cloud_queue_rounded,
            color: cs.primary,
            title: l10n.quickGuideIntroUnifiedTitle,
            description: l10n.quickGuideIntroUnifiedDesc,
          ),
          const SizedBox(height: 8),
          _IntroFeatureTile(
            icon: Icons.sync_rounded,
            color: const Color(0xFF00BFA5),
            title: l10n.quickGuideIntroSyncTitle,
            description: l10n.quickGuideIntroSyncDesc,
          ),
          const SizedBox(height: 8),
          _IntroFeatureTile(
            icon: Icons.verified_user_outlined,
            color: Colors.green,
            title: l10n.quickGuideIntroPrivacyTitle,
            description: l10n.quickGuideIntroPrivacyDesc,
          ),
        ],
      ),
    );
  }

  Widget _buildFilesPage(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeroHeader(
            context: context,
            visual:
                Icon(Icons.folder_open_rounded, color: cs.primary, size: 26),
            tint: cs.primary,
            title: l10n.filesAndExploration,
            body: l10n.quickGuideFilesBody,
          ),
          const SizedBox(height: 14),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DualPaneModeSettingRow(
                  dropdownKey: const ValueKey('quick_guide_dual_pane_dropdown'),
                  mode: settings.dualPaneMode,
                  onChanged: notifier.setDualPaneMode,
                  l10n: l10n,
                ),
                const Divider(height: 1),
                Padding(
                  key: const ValueKey('quick_guide_quick_peek_row'),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.preview_outlined,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.quickPeekViewerTitle,
                                  style: Theme.of(context).textTheme.bodyLarge,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  settings.quickPeekEnabledTypes.isEmpty
                                      ? l10n.quickPeekDisabledSummary
                                      : l10n.quickPeekViewerDesc,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 40),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            FilterChip(
                              key: const ValueKey(
                                'quick_guide_quick_peek_photos',
                              ),
                              avatar:
                                  const Icon(Icons.photo_outlined, size: 16),
                              label: Text(l10n.quickPeekTypePhotos),
                              selected: settings.photoQuickPeekEnabled,
                              onSelected: (selected) =>
                                  notifier.toggleQuickPeekMediaType(
                                QuickPeekMediaType.photos,
                                selected,
                              ),
                            ),
                            FilterChip(
                              key: const ValueKey(
                                'quick_guide_quick_peek_videos',
                              ),
                              avatar:
                                  const Icon(Icons.movie_outlined, size: 16),
                              label: Text(l10n.quickPeekTypeVideos),
                              selected: settings.videoQuickPeekEnabled,
                              onSelected: (selected) =>
                                  notifier.toggleQuickPeekMediaType(
                                QuickPeekMediaType.videos,
                                selected,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ResponsiveSettingRow(
                  leadingIcon: Icons.open_in_browser_outlined,
                  title: l10n.openInNativeWebAppsTitle,
                  subtitle: Text(
                    nativeWebAppModeDesc(settings.nativeWebAppMode, l10n),
                    style: const TextStyle(fontSize: 12),
                  ),
                  controlBuilder: (isCompact) => CompactDropdownWrapper(
                    isCompact: isCompact,
                    child: DropdownButton<NativeWebAppMode>(
                      key: const ValueKey(
                        'quick_guide_native_web_app_dropdown',
                      ),
                      value: settings.nativeWebAppMode,
                      isExpanded: isCompact,
                      alignment: isCompact
                          ? AlignmentDirectional.centerStart
                          : AlignmentDirectional.centerEnd,
                      underline: const SizedBox.shrink(),
                      selectedItemBuilder: (context) =>
                          buildDropdownSelectedItems(
                        NativeWebAppMode.values
                            .map((mode) => nativeWebAppModeLabel(mode, l10n))
                            .toList(),
                        isCompact: isCompact,
                      ),
                      items: NativeWebAppMode.values
                          .map(
                            (mode) => DropdownMenuItem<NativeWebAppMode>(
                              value: mode,
                              child: Text(
                                nativeWebAppModeLabel(mode, l10n),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          notifier.setNativeWebAppMode(val);
                        }
                      },
                    ),
                  ),
                ),
                const Divider(height: 1),
                ResponsiveSettingRow(
                  leadingIcon: Icons.touch_app_outlined,
                  title: l10n.longPressActionTitle,
                  subtitle: Text(
                    longPressActionDesc(settings.longPressAction, l10n),
                    style: const TextStyle(fontSize: 12),
                  ),
                  controlBuilder: (isCompact) => CompactDropdownWrapper(
                    isCompact: isCompact,
                    child: DropdownButton<LongPressAction>(
                      key: const ValueKey('quick_guide_long_press_dropdown'),
                      value: settings.longPressAction,
                      isExpanded: isCompact,
                      alignment: isCompact
                          ? AlignmentDirectional.centerStart
                          : AlignmentDirectional.centerEnd,
                      underline: const SizedBox.shrink(),
                      selectedItemBuilder: (context) =>
                          buildDropdownSelectedItems(
                        LongPressAction.values
                            .map((action) => longPressActionLabel(action, l10n))
                            .toList(),
                        isCompact: isCompact,
                      ),
                      items: LongPressAction.values
                          .map(
                            (action) => DropdownMenuItem<LongPressAction>(
                              value: action,
                              child: Text(
                                longPressActionLabel(action, l10n),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          notifier.setLongPressAction(val);
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStoragePage(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final cs = Theme.of(context).colorScheme;
    final isTimeMode =
        settings.previewCacheEvictionMode == PreviewCacheEvictionMode.time;
    final activeLimitLabel = isTimeMode
        ? formatPreviewAgeLabel(settings.previewCacheMaxAgeHours, l10n)
        : formatPreviewSizeLabel(settings.previewCacheMaxSizeMb, l10n);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeroHeader(
            context: context,
            visual:
                Icon(Icons.sd_storage_outlined, color: cs.primary, size: 26),
            tint: cs.primary,
            title: l10n.settingsStorageAndCache,
            body: l10n.quickGuideStorageBody,
          ),
          const SizedBox(height: 14),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ResponsiveSettingRow(
                  leadingIcon: Icons.folder_copy_outlined,
                  title: l10n.defaultDownloadFolder,
                  subtitle: Text(
                    settings.customDownloadPath != null &&
                            settings.customDownloadPath!.isNotEmpty
                        ? settings.customDownloadPath!
                        : l10n.defaultDownloadFolderSystem,
                    style: TextStyle(
                      color: settings.customDownloadPath != null
                          ? cs.primary
                          : cs.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                  onTap: () => showCustomDownloadFolderDialog(
                    context,
                    settings,
                    notifier,
                    l10n,
                  ),
                  controlBuilder: (isCompact) => Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (settings.customDownloadPath != null)
                        IconButton(
                          icon: const Icon(Icons.restore, size: 20),
                          tooltip: l10n.restoreDefaultPath,
                          onPressed: () =>
                              notifier.setCustomDownloadPath(null),
                        ),
                      FilledButton.tonalIcon(
                        key: const ValueKey(
                          'quick_guide_download_folder_button',
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: Text(l10n.change),
                        onPressed: () => showCustomDownloadFolderDialog(
                          context,
                          settings,
                          notifier,
                          l10n,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ResponsiveSettingRow(
                  leadingIcon: Icons.photo_library_outlined,
                  title: l10n.fileThumbnailsTitle,
                  subtitle: Text(
                    thumbnailModeDesc(settings.thumbnailMode, l10n),
                    style: const TextStyle(fontSize: 12),
                  ),
                  controlBuilder: (isCompact) => CompactDropdownWrapper(
                    isCompact: isCompact,
                    child: DropdownButton<ThumbnailMode>(
                      key: const ValueKey('quick_guide_thumbnails_dropdown'),
                      value: settings.thumbnailMode,
                      isExpanded: isCompact,
                      alignment: isCompact
                          ? AlignmentDirectional.centerStart
                          : AlignmentDirectional.centerEnd,
                      underline: const SizedBox.shrink(),
                      selectedItemBuilder: (context) =>
                          buildDropdownSelectedItems(
                        ThumbnailMode.values
                            .map((mode) => thumbnailModeLabel(mode, l10n))
                            .toList(),
                        isCompact: isCompact,
                      ),
                      items: ThumbnailMode.values
                          .map(
                            (mode) => DropdownMenuItem<ThumbnailMode>(
                              value: mode,
                              child: Text(
                                thumbnailModeLabel(mode, l10n),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          notifier.setThumbnailMode(val);
                        }
                      },
                    ),
                  ),
                ),
                const Divider(height: 1),
                ResponsiveSettingRow(
                  leadingIcon: Icons.bolt_outlined,
                  title: l10n.navigationPrefetchTitle,
                  subtitle: Text(
                    prefetchModeDesc(settings.navigationPrefetchMode, l10n),
                    style: const TextStyle(fontSize: 12),
                  ),
                  controlBuilder: (isCompact) => CompactDropdownWrapper(
                    isCompact: isCompact,
                    child: DropdownButton<NavigationPrefetchMode>(
                      key: const ValueKey('quick_guide_prefetch_dropdown'),
                      value: settings.navigationPrefetchMode,
                      isExpanded: isCompact,
                      alignment: isCompact
                          ? AlignmentDirectional.centerStart
                          : AlignmentDirectional.centerEnd,
                      underline: const SizedBox.shrink(),
                      selectedItemBuilder: (context) =>
                          buildDropdownSelectedItems(
                        NavigationPrefetchMode.values
                            .map((mode) => prefetchModeLabel(mode, l10n))
                            .toList(),
                        isCompact: isCompact,
                      ),
                      items: NavigationPrefetchMode.values
                          .map(
                            (mode) => DropdownMenuItem<NavigationPrefetchMode>(
                              value: mode,
                              child: Text(
                                prefetchModeLabel(mode, l10n),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          notifier.setNavigationPrefetchMode(val);
                        }
                      },
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.cached_rounded,
                            size: 20,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              l10n.previewCacheTitle,
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<PreviewCacheEvictionMode>(
                          key: const ValueKey(
                            'quick_guide_preview_cache_mode_segmented',
                          ),
                          segments: [
                            ButtonSegment<PreviewCacheEvictionMode>(
                              value: PreviewCacheEvictionMode.time,
                              icon: const Icon(Icons.schedule_outlined),
                              label: Text(l10n.previewCacheTriggerTime),
                            ),
                            ButtonSegment<PreviewCacheEvictionMode>(
                              value: PreviewCacheEvictionMode.size,
                              icon: const Icon(Icons.data_usage_outlined),
                              label: Text(l10n.previewCacheTriggerSize),
                            ),
                          ],
                          selected: {settings.previewCacheEvictionMode},
                          onSelectionChanged: (selection) {
                            if (selection.isNotEmpty) {
                              notifier.setPreviewCacheEvictionMode(
                                selection.first,
                              );
                            }
                          },
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.quickGuidePreviewCacheCurrentLimit(
                          activeLimitLabel,
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationsPage(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final cs = Theme.of(context).colorScheme;
    final permissionGranted = _notificationPermissionGranted == true;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeroHeader(
            context: context,
            visual: Icon(
              Icons.notifications_outlined,
              color: cs.primary,
              size: 26,
            ),
            tint: cs.primary,
            title: l10n.notificationsTitle,
            body: l10n.quickGuideNotificationsBody,
          ),
          const SizedBox(height: 14),
          if (permissionGranted)
            Container(
              key: const ValueKey('quick_guide_notifications_permission_granted'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.green.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline_rounded,
                    color: Colors.green,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.quickGuideNotificationsPermissionGranted,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: cs.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.notifications_active_outlined,
                        color: cs.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.quickGuideNotificationsPermissionPrompt,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton.tonalIcon(
                      key: const ValueKey(
                        'quick_guide_request_notifications_permission_button',
                      ),
                      icon: const Icon(
                        Icons.notifications_active_outlined,
                        size: 16,
                      ),
                      label: Text(l10n.quickGuideAllowNotifications),
                      onPressed: _requestingNotificationPermission
                          ? null
                          : () => _requestNotificationPermission(force: true),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey(
                    'quick_guide_transfer_notifications_switch',
                  ),
                  dense: true,
                  secondary: const Icon(Icons.swap_vert_circle_outlined),
                  title: Text(l10n.transferNotificationsTitle),
                  subtitle: Text(
                    l10n.transferNotificationsSubtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.transferNotificationsEnabled,
                  onChanged: (val) async {
                    await notifier.setTransferNotificationsEnabled(val);
                    if (val) {
                      await _requestNotificationPermission(
                        force: _notificationPermissionGranted != true,
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey('quick_guide_sync_notifications_switch'),
                  dense: true,
                  secondary: const Icon(Icons.sync_outlined),
                  title: Text(l10n.syncNotificationsTitle),
                  subtitle: Text(
                    l10n.syncNotificationsSubtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.syncNotificationsEnabled,
                  onChanged: (val) async {
                    await notifier.setSyncNotificationsEnabled(val);
                    if (val) {
                      await _requestNotificationPermission(
                        force: _notificationPermissionGranted != true,
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey('quick_guide_error_notifications_switch'),
                  dense: true,
                  secondary: const Icon(Icons.bug_report_outlined),
                  title: Text(l10n.errorNotificationsTitle),
                  subtitle: Text(
                    l10n.errorNotificationsSubtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.errorNotificationsEnabled,
                  onChanged: (val) async {
                    await notifier.setErrorNotificationsEnabled(val);
                    if (val) {
                      await _requestNotificationPermission(
                        force: _notificationPermissionGranted != true,
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _FeatureHighlightTile(
            icon: Icons.sync_rounded,
            color: cs.primary,
            text: l10n.quickGuideSyncHighlight,
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopPage(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final cs = Theme.of(context).colorScheme;
    final autostartService = ref.watch(desktopAutostartServiceProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeroHeader(
            context: context,
            visual: Icon(
              Icons.desktop_windows_rounded,
              color: cs.primary,
              size: 26,
            ),
            tint: cs.primary,
            title: l10n.desktopAndSystem,
            body: l10n.quickGuideDesktopBody,
          ),
          const SizedBox(height: 14),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                if (autostartService.isSupported) ...[
                  SwitchListTile(
                    key: const ValueKey('quick_guide_autostart_switch'),
                    dense: true,
                    secondary: const Icon(Icons.power_settings_new_rounded),
                    title: Text(l10n.autostartOnBoot),
                    subtitle: Text(
                      l10n.autostartOnBootSubtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    value: settings.autostartOnBoot,
                    onChanged: (val) async {
                      final ok = await notifier.setAutostartOnBoot(val);
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.autostartUpdateFailed)),
                        );
                      }
                    },
                  ),
                  const Divider(height: 1),
                ],
                SwitchListTile(
                  key: const ValueKey('quick_guide_minimize_to_tray_switch'),
                  dense: true,
                  secondary: const Icon(Icons.vertical_align_bottom_rounded),
                  title: Text(l10n.minimizeToTray),
                  subtitle: Text(
                    l10n.minimizeToTraySubtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.minimizeToTray,
                  onChanged: notifier.setMinimizeToTray,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityPage(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final appLockService = ref.read(appLockServiceProvider);
    final lockState = ref.watch(appLockProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeroHeader(
            context: context,
            visual: const Icon(
              Icons.shield_outlined,
              color: Color(0xFF00BFA5),
              size: 26,
            ),
            tint: const Color(0xFF00BFA5),
            title: l10n.securityAndEncryption,
            body: l10n.quickGuideSecurityBody,
          ),
          const SizedBox(height: 14),
          _FeatureHighlightTile(
            icon: Icons.verified_user_outlined,
            color: Colors.green,
            text: l10n.quickGuidePrivacyBadge,
          ),
          const SizedBox(height: 8),
          _FeatureHighlightTile(
            icon: Icons.enhanced_encryption_outlined,
            color: const Color(0xFF00BFA5),
            text: l10n.quickGuideVaultHighlight,
          ),
          const SizedBox(height: 14),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey('quick_guide_app_lock_switch'),
                  dense: true,
                  secondary: Icon(
                    settings.appLockEnabled
                        ? Icons.lock_rounded
                        : Icons.lock_outline_rounded,
                    color: settings.appLockEnabled ? Colors.green : null,
                  ),
                  title: Text(l10n.appLock),
                  subtitle: Text(
                    settings.appLockEnabled
                        ? l10n.appLockActiveSubtitle
                        : l10n.appLockSubtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.appLockEnabled,
                  onChanged: (enabled) async {
                    if (enabled) {
                      await showDialog<bool>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => PinSetupDialog(
                          mode: PinDialogMode.setup,
                          onSaveNewPin: (pin) async {
                            await appLockService.savePin(pin);
                            await notifier.setAppLockEnabled(true);
                            await ref
                                .read(appLockProvider.notifier)
                                .refreshCapabilities();
                          },
                        ),
                      );
                    } else {
                      final verified = await showDialog<bool>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => PinSetupDialog(
                          mode: PinDialogMode.verify,
                          onVerifyOldPin: appLockService.verifyPin,
                        ),
                      );
                      if (verified == true) {
                        await notifier.setAppLockEnabled(false);
                        await appLockService.clearPin();
                        await ref
                            .read(appLockProvider.notifier)
                            .refreshCapabilities();
                      }
                    }
                  },
                ),
                if (settings.appLockEnabled) ...[
                  const Divider(height: 1),
                  SwitchListTile(
                    key: const ValueKey('quick_guide_biometrics_switch'),
                    dense: true,
                    secondary: const Icon(Icons.fingerprint_rounded),
                    title: Text(l10n.biometricAuth),
                    subtitle: Text(
                      lockState.canCheckBiometrics
                          ? l10n.biometricAuthSubtitle
                          : l10n.biometricNotAvailable,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    value:
                        settings.useBiometrics && lockState.canCheckBiometrics,
                    onChanged: lockState.canCheckBiometrics
                        ? notifier.setUseBiometrics
                        : null,
                  ),
                  const Divider(height: 1),
                  ResponsiveSettingRow(
                    leadingIcon: Icons.timer_outlined,
                    title: l10n.autoLock,
                    subtitle: Text(
                      l10n.autoLockSubtitle,
                      style: const TextStyle(fontSize: 12),
                    ),
                    controlBuilder: (isCompact) => CompactDropdownWrapper(
                      isCompact: isCompact,
                      child: DropdownButton<int>(
                        key: const ValueKey('quick_guide_auto_lock_dropdown'),
                        value: settings.autoLockTimeoutMinutes,
                        isExpanded: isCompact,
                        alignment: isCompact
                            ? AlignmentDirectional.centerStart
                            : AlignmentDirectional.centerEnd,
                        underline: const SizedBox.shrink(),
                        selectedItemBuilder: (context) =>
                            buildDropdownSelectedItems(
                          [
                            l10n.lockImmediately,
                            l10n.lockAfter1Minute,
                            l10n.lockAfter5Minutes,
                            l10n.lockAfter15Minutes,
                            l10n.lockAfter30Minutes,
                          ],
                          isCompact: isCompact,
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 0,
                            child: Text(l10n.lockImmediately),
                          ),
                          DropdownMenuItem(
                            value: 1,
                            child: Text(l10n.lockAfter1Minute),
                          ),
                          DropdownMenuItem(
                            value: 5,
                            child: Text(l10n.lockAfter5Minutes),
                          ),
                          DropdownMenuItem(
                            value: 15,
                            child: Text(l10n.lockAfter15Minutes),
                          ),
                          DropdownMenuItem(
                            value: 30,
                            child: Text(l10n.lockAfter30Minutes),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            notifier.setAutoLockTimeoutMinutes(val);
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAboutSupportPage(
    BuildContext context,
    AppLocalizations l10n,
  ) {
    final cs = Theme.of(context).colorScheme;
    const heartColor = Colors.pinkAccent;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeroHeader(
            context: context,
            visual: const UnifyCloudLogo(size: 32),
            tint: cs.primary,
            title: l10n.quickGuideAboutTitle,
            body: l10n.quickGuideAboutBody,
          ),
          const SizedBox(height: 16),
          _SupportActionCard(
            icon: Icons.support_agent_rounded,
            accentColor: cs.primary,
            title: l10n.quickGuideContactCardTitle,
            body: l10n.quickGuideContactCardBody,
            buttonKey: const ValueKey('quick_guide_feedback_button'),
            buttonIcon: Icons.mail_outline_rounded,
            buttonLabel: l10n.feedbackButton,
            onPressed: () => FeedbackDialog.show(context),
          ),
          const SizedBox(height: 12),
          _SupportActionCard(
            icon: Icons.favorite_rounded,
            accentColor: heartColor,
            title: l10n.quickGuideDonateCardTitle,
            body: l10n.quickGuideDonateCardBody,
            buttonKey: const ValueKey('quick_guide_donate_button'),
            buttonIcon: Icons.favorite_rounded,
            buttonLabel: l10n.donateButton,
            onPressed: () => DonateDialog.show(context),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('quick_guide_wiki_button'),
              icon: const Icon(Icons.menu_book_rounded, size: 18),
              label: Text(l10n.wikiLink),
              onPressed: () => openExternalUrl(context, l10n, settingsWikiUrl),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionPage(
    SettingsSection section,
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    switch (section) {
      case SettingsSection.appearance:
        return _buildWelcomePage(context, settings, notifier, l10n);
      case SettingsSection.files:
        return _buildFilesPage(context, settings, notifier, l10n);
      case SettingsSection.storage:
        return _buildStoragePage(context, settings, notifier, l10n);
      case SettingsSection.notifications:
        return _buildNotificationsPage(context, settings, notifier, l10n);
      case SettingsSection.desktop:
        return _buildDesktopPage(context, settings, notifier, l10n);
      case SettingsSection.security:
        return _buildSecurityPage(context, settings, notifier, l10n);
      case SettingsSection.about:
        return _buildAboutSupportPage(context, l10n);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final sections = _sections;
    final pageCount = sections.length;
    final safePage = _currentPage.clamp(0, pageCount - 1);
    final currentSection = sections[safePage];
    final isLastPage = safePage == pageCount - 1;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(QuickGuideAction.skipped),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _goToPage(safePage + 1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _goToPage(safePage - 1),
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Top bar: step counter + section name + Skip
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${safePage + 1} / $pageCount • ${_stepLabel(currentSection, l10n)}',
                          key: const ValueKey('quick_guide_step_indicator'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        key: const ValueKey('quick_guide_skip_button'),
                        onPressed: () =>
                            Navigator.of(context).pop(QuickGuideAction.skipped),
                        child: Text(l10n.quickGuideSkip),
                      ),
                    ],
                  ),
                ),

                // Interactive settings-aligned pages
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: pageCount,
                    onPageChanged: (index) =>
                        _handlePageChanged(index, sections),
                    itemBuilder: (context, index) => _buildSectionPage(
                      sections[index],
                      context,
                      settings,
                      notifier,
                      l10n,
                    ),
                  ),
                ),

                // Interactive page indicator dots
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(pageCount, (index) {
                      final section = sections[index];
                      final active = index == safePage;
                      return Tooltip(
                        message: _stepLabel(section, l10n),
                        child: InkWell(
                          key: ValueKey('quick_guide_dot_${section.name}'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _goToPage(index),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: 4,
                            ),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: active ? 20 : 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: active ? cs.primary : cs.outlineVariant,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),

                const Divider(height: 1),

                // Bottom navigation bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Row(
                    children: [
                      if (safePage > 0)
                        TextButton(
                          key: const ValueKey('quick_guide_back_button'),
                          onPressed: () => _goToPage(safePage - 1),
                          child: Text(l10n.quickGuideBack),
                        ),
                      const Spacer(),
                      if (!isLastPage)
                        FilledButton(
                          key: const ValueKey('quick_guide_next_button'),
                          onPressed: () => _goToPage(safePage + 1),
                          child: Text(l10n.quickGuideNext),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          children: [
                            if (widget.showConnectCloudAction) ...[
                              TextButton(
                                key: const ValueKey('quick_guide_done_button'),
                                onPressed: () => Navigator.of(context)
                                    .pop(QuickGuideAction.completed),
                                child: Text(l10n.quickGuideDone),
                              ),
                              FilledButton.icon(
                                key: const ValueKey(
                                  'quick_guide_connect_cloud_button',
                                ),
                                icon: const Icon(Icons.add, size: 18),
                                label: Text(l10n.quickGuideConnectCloud),
                                onPressed: () => Navigator.of(context)
                                    .pop(QuickGuideAction.connectCloud),
                              ),
                            ] else
                              FilledButton(
                                key: const ValueKey('quick_guide_done_button'),
                                onPressed: () => Navigator.of(context)
                                    .pop(QuickGuideAction.completed),
                                child: Text(l10n.quickGuideDone),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IntroFeatureTile extends StatelessWidget {
  const _IntroFeatureTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SupportActionCard extends StatelessWidget {
  const _SupportActionCard({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.body,
    required this.buttonKey,
    required this.buttonIcon,
    required this.buttonLabel,
    required this.onPressed,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String body;
  final Key buttonKey;
  final IconData buttonIcon;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accentColor.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accentColor, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.tonalIcon(
              key: buttonKey,
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              icon: Icon(buttonIcon, size: 18),
              label: Text(buttonLabel),
              onPressed: onPressed,
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureHighlightTile extends StatelessWidget {
  const _FeatureHighlightTile({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
