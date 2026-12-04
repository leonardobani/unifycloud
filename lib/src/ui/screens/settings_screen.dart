import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../models/settings_models.dart';
import '../../providers/app_lock_provider.dart';
import '../../providers/cloud_accounts_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/file_explorer_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/app_lock_service.dart';
import '../../services/desktop_autostart_service.dart';
import '../../services/directory_cache_service.dart';
import '../../services/file_opener_service.dart';
import '../../services/notification_service.dart';
import '../../services/rclone_service.dart';
import '../../services/secure_config_service.dart';
import '../../utils/url_utils.dart';
import '../theme/app_theme.dart';
import '../widgets/pin_setup_dialog.dart';
import '../widgets/unify_cloud_logo.dart';

/// Comprehensive settings, appearance, and developer support screen for UnifyCloud.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const String gitlabRepoUrl = 'https://gitlab.com/leonardobani/unifycloud';
  static const String wikiUrl =
      'https://gitlab.com/leonardobani/unifycloud/-/wikis/home';
  static const String websiteUrl =
      'https://unifycloud.leonardobani.dev/index.html';
  static const String liberapayUrl = 'https://liberapay.com/leonardobani/';

  /// Returns a human-friendly display label for any supported language code or 'system'.
  static String getLanguageDisplayName(String code, AppLocalizations l10n) {
    switch (code) {
      case 'en':
        return l10n.langEnglish;
      case 'it':
        return l10n.langItalian;
      case 'fr':
        return l10n.langFrench;
      case 'pl':
        return l10n.langPolish;
      case 'es':
        return l10n.langSpanish;
      case 'ar':
        return l10n.langArabic;
      case 'system':
        return l10n.langSystem;
      default:
        return code.toUpperCase();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settingsTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.restore_outlined),
            tooltip: l10n.resetDefaultsTooltip,
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(l10n.resetDialogTitle),
                  content: Text(l10n.resetDialogContent),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: Text(l10n.cancel),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: Text(l10n.reset),
                    ),
                  ],
                ),
              );

              if (confirm == true) {
                await settingsNotifier.resetToDefaults();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(l10n.resetSuccessSnackbar),
                    ),
                  );
                }
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        children: [
          // Section 1: Aspetto & Tema & Lingua
          _buildThemeCard(context, settings, settingsNotifier, l10n),
          const SizedBox(height: 16),

          // Section 2: File & Esplorazione
          _buildFilesCard(context, ref, settings, settingsNotifier, l10n),
          const SizedBox(height: 16),

          // Section 3: Notifiche & Segnalazione Errori
          _buildNotificationsCard(context, ref, settings, settingsNotifier, l10n),
          const SizedBox(height: 16),

          // Section 3: Desktop & Sistema (Avvio automatico & System Tray)
          if (!kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) ...[
            _buildDesktopCard(context, ref, settings, settingsNotifier, l10n),
            const SizedBox(height: 16),
          ],

          // Section 4: Sicurezza & Storage Cifrato
          _buildSecurityCard(context, ref, settings, settingsNotifier, l10n),
          const SizedBox(height: 16),

          // Section 5: Informazioni sull'Applicazione & Supporto
          _buildAboutCard(context, l10n),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  /// Theme, appearance, and language selection card.
  Widget _buildThemeCard(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader(
              icon: Icon(
                Icons.palette_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: l10n.appearanceAndTheme,
            ),
            const SizedBox(height: 6),
            Text(
              l10n.chooseVisualThemeSubtitle,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                return SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    segments: [
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.system,
                        icon: const Icon(Icons.brightness_auto_outlined),
                        label: Text(l10n.themeSystem),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.light,
                        icon: const Icon(Icons.light_mode_outlined),
                        label: Text(l10n.themeLight),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.dark,
                        icon: const Icon(Icons.dark_mode_outlined),
                        label: Text(l10n.themeDark),
                      ),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (newSelection) {
                      if (newSelection.isNotEmpty) {
                        notifier.setThemeMode(newSelection.first);
                      }
                    },
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            Text(
              l10n.themeStyleSubtitle,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            _buildThemePresetGrid(context, settings, notifier, l10n),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16.0),
              child: Divider(height: 1),
            ),
            _buildSectionHeader(
              icon: Icon(
                Icons.language_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: l10n.language,
            ),
            const SizedBox(height: 6),
            Text(
              l10n.languageSubtitle,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                const supported = AppLocalizations.supportedLocales;
                // If 2 or fewer languages (+ system = 3 segments), SegmentedButton fits nicely.
                // For 3+ languages (scaling up to 10-20+ languages), use DropdownButtonFormField to avoid RenderFlex overflow.
                if (supported.length <= 2) {
                  return SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<String>(
                      segments: [
                        ...supported.map(
                          (loc) => ButtonSegment<String>(
                            value: loc.languageCode,
                            icon: Icon(
                              loc.languageCode == 'en'
                                  ? Icons.language
                                  : Icons.translate,
                            ),
                            label: Text(
                              getLanguageDisplayName(loc.languageCode, l10n),
                            ),
                          ),
                        ),
                        ButtonSegment<String>(
                          value: 'system',
                          icon: const Icon(Icons.auto_mode_outlined),
                          label: Text(l10n.langSystem),
                        ),
                      ],
                      selected: {
                        if (supported.any((l) => l.languageCode == settings.language) ||
                                settings.language == 'system') settings.language else 'system',
                      },
                      onSelectionChanged: (newSelection) {
                        if (newSelection.isNotEmpty) {
                          notifier.setLanguage(newSelection.first);
                        }
                      },
                    ),
                  );
                }

                // Scalable Dropdown selector for 10-20+ languages
                final availableOptions = <String>[
                  'system',
                  ...supported.map((l) => l.languageCode),
                ];
                final currentSelected = availableOptions.contains(settings.language)
                    ? settings.language
                    : 'system';

                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.language_outlined, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            key: const ValueKey('settings_language_dropdown'),
                            value: currentSelected,
                            isExpanded: true,
                            items: availableOptions.map((code) {
                              return DropdownMenuItem<String>(
                                value: code,
                                child: Row(
                                  children: [
                                    Icon(
                                      code == 'system'
                                          ? Icons.auto_mode_outlined
                                          : Icons.translate,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(getLanguageDisplayName(code, l10n)),
                                  ],
                                ),
                              );
                            }).toList(),
                            onChanged: (newVal) {
                              if (newVal != null) {
                                notifier.setLanguage(newVal);
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThemePresetGrid(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 300 ? 2 : 1;
        const spacing = 10.0;
        final itemWidth = (constraints.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: AppThemePreset.values.map((preset) {
            final isSelected = settings.themePreset == preset;
            final swatches = AppTheme.previewSwatches(preset, theme.brightness);
            final title = _themePresetTitle(preset, l10n);
            final desc = _themePresetDesc(preset, l10n);

            return SizedBox(
              width: itemWidth,
              child: InkWell(
                key: ValueKey('theme_preset_${preset.name}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => notifier.setThemePreset(preset),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? colorScheme.primaryContainer.withValues(alpha: 0.45)
                        : colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? colorScheme.primary
                          : colorScheme.outlineVariant,
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (preset == AppThemePreset.dynamic)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.smartphone_outlined,
                                size: 15,
                                color: colorScheme.primary,
                              ),
                            ),
                          for (var i = 0; i < swatches.length; i++) ...[
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: swatches[i],
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colorScheme.outlineVariant,
                                  width: 0.8,
                                ),
                              ),
                            ),
                            if (i < swatches.length - 1)
                              const SizedBox(width: 4),
                          ],
                          const Spacer(),
                          if (isSelected)
                            Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        desc,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  String _themePresetTitle(AppThemePreset preset, AppLocalizations l10n) {
    switch (preset) {
      case AppThemePreset.logo:
        return l10n.themeLogoName;
      case AppThemePreset.cosmic:
        return l10n.themeCosmicName;
      case AppThemePreset.dynamic:
        return l10n.themeDynamicName;
      case AppThemePreset.classic:
        return l10n.themeClassicName;
    }
  }

  String _themePresetDesc(AppThemePreset preset, AppLocalizations l10n) {
    switch (preset) {
      case AppThemePreset.logo:
        return l10n.themeLogoDesc;
      case AppThemePreset.cosmic:
        return l10n.themeCosmicDesc;
      case AppThemePreset.dynamic:
        return l10n.themeDynamicDesc;
      case AppThemePreset.classic:
        return l10n.themeClassicDesc;
    }
  }

  String _longPressActionLabel(LongPressAction action, AppLocalizations l10n) {
    switch (action) {
      case LongPressAction.select:
        return l10n.longPressActionSelect;
      case LongPressAction.move:
        return l10n.longPressActionMove;
      case LongPressAction.contextMenu:
        return l10n.longPressActionMenu;
      case LongPressAction.cut:
        return l10n.longPressActionCut;
    }
  }

  String _longPressActionDesc(LongPressAction action, AppLocalizations l10n) {
    switch (action) {
      case LongPressAction.select:
        return l10n.longPressActionSelectDesc;
      case LongPressAction.move:
        return l10n.longPressActionMoveDesc;
      case LongPressAction.contextMenu:
        return l10n.longPressActionMenuDesc;
      case LongPressAction.cut:
        return l10n.longPressActionCutDesc;
    }
  }

  String _prefetchModeLabel(
    NavigationPrefetchMode mode,
    AppLocalizations l10n,
  ) {
    switch (mode) {
      case NavigationPrefetchMode.off:
        return l10n.prefetchModeOff;
      case NavigationPrefetchMode.balanced:
        return l10n.prefetchModeBalanced;
      case NavigationPrefetchMode.aggressive:
        return l10n.prefetchModeAggressive;
    }
  }

  String _prefetchModeDesc(
    NavigationPrefetchMode mode,
    AppLocalizations l10n,
  ) {
    switch (mode) {
      case NavigationPrefetchMode.off:
        return l10n.prefetchModeOffDesc;
      case NavigationPrefetchMode.balanced:
        return l10n.prefetchModeBalancedDesc;
      case NavigationPrefetchMode.aggressive:
        return l10n.prefetchModeAggressiveDesc;
    }
  }

  Widget _buildSectionHeader({
    required Widget icon,
    required String title,
  }) {
    return Row(
      children: [
        icon,
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  /// Renders a setting row side-by-side on wide screens and stacks [controlBuilder]
  /// cleanly beneath the text on narrow viewports so long labels/paths aren't squished.
  Widget _buildResponsiveSettingRow({
    required BuildContext context,
    required IconData leadingIcon,
    required String title,
    required Widget subtitle,
    required Widget Function(bool isCompact) controlBuilder,
    VoidCallback? onTap,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 520;
        if (!isCompact) {
          return ListTile(
            leading: Icon(leadingIcon),
            title: Text(title),
            subtitle: subtitle,
            onTap: onTap,
            trailing: controlBuilder(false),
          );
        }

        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;
        return InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    leadingIcon,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.bodyLarge),
                      const SizedBox(height: 2),
                      DefaultTextStyle.merge(
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        child: subtitle,
                      ),
                      const SizedBox(height: 10),
                      controlBuilder(true),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _wrapCompactDropdown(
    BuildContext context, {
    required bool isCompact,
    required Widget child,
  }) {
    if (!isCompact) return child;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: DropdownButtonHideUnderline(child: child),
    );
  }

  List<Widget> _buildDropdownSelectedItems(
    List<String> labels, {
    required bool isCompact,
  }) {
    final alignment = isCompact
        ? AlignmentDirectional.centerStart
        : AlignmentDirectional.centerEnd;
    return labels
        .map(
          (label) => Align(
            alignment: alignment,
            child: Padding(
              padding: isCompact
                  ? EdgeInsets.zero
                  : const EdgeInsetsDirectional.only(end: 4),
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        )
        .toList();
  }

  /// Notification and bug-report alert preferences card.
  Widget _buildNotificationsCard(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: _buildSectionHeader(
              icon: Icon(
                Icons.notifications_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: l10n.notificationsTitle,
            ),
          ),
          SwitchListTile(
            key: const ValueKey('settings_transfer_notifications_switch'),
            title: Text(l10n.transferNotificationsTitle),
            subtitle: Text(l10n.transferNotificationsSubtitle),
            secondary: const Icon(Icons.swap_vert_circle_outlined),
            value: settings.transferNotificationsEnabled,
            onChanged: (val) async {
              await notifier.setTransferNotificationsEnabled(val);
              if (val) {
                await ref
                    .read(appNotificationServiceProvider)
                    .requestPermissionsIfNeeded();
              }
            },
          ),
          const Divider(height: 1),
          SwitchListTile(
            key: const ValueKey('settings_sync_notifications_switch'),
            title: Text(l10n.syncNotificationsTitle),
            subtitle: Text(l10n.syncNotificationsSubtitle),
            secondary: const Icon(Icons.sync_outlined),
            value: settings.syncNotificationsEnabled,
            onChanged: (val) async {
              await notifier.setSyncNotificationsEnabled(val);
              if (val) {
                await ref
                    .read(appNotificationServiceProvider)
                    .requestPermissionsIfNeeded();
              }
            },
          ),
          const Divider(height: 1),
          SwitchListTile(
            key: const ValueKey('settings_error_notifications_switch'),
            title: Text(l10n.errorNotificationsTitle),
            subtitle: Text(l10n.errorNotificationsSubtitle),
            secondary: const Icon(Icons.bug_report_outlined),
            value: settings.errorNotificationsEnabled,
            onChanged: (val) async {
              await notifier.setErrorNotificationsEnabled(val);
              if (val) {
                await ref
                    .read(appNotificationServiceProvider)
                    .requestPermissionsIfNeeded();
              }
            },
          ),
        ],
      ),
    );
  }

  /// File explorer preferences and download directory card.
  Widget _buildFilesCard(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: _buildSectionHeader(
              icon: Icon(
                Icons.folder_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: l10n.filesAndExploration,
            ),
          ),
          SwitchListTile(
            title: Text(l10n.showHiddenFiles),
            subtitle: Text(l10n.showHiddenFilesSubtitle),
            secondary: const Icon(Icons.visibility_outlined),
            value: settings.showHiddenFiles,
            onChanged: (val) => notifier.setShowHiddenFiles(val),
          ),
          const Divider(height: 1),
          SwitchListTile(
            key: const ValueKey('settings_show_all_mounts_switch'),
            title: Text(l10n.showAllDeviceMountsTitle),
            subtitle: Text(l10n.showAllDeviceMountsSubtitle),
            secondary: const Icon(Icons.storage_outlined),
            value: settings.showAllDeviceMounts,
            onChanged: (val) => notifier.setShowAllDeviceMounts(val),
          ),
          const Divider(height: 1),
          SwitchListTile(
            title: Text(l10n.confirmBeforeDelete),
            subtitle: Text(l10n.confirmBeforeDeleteSubtitle),
            secondary: const Icon(Icons.delete_sweep_outlined),
            value: settings.confirmDelete,
            onChanged: (val) => notifier.setConfirmDelete(val),
          ),
          const Divider(height: 1),
          SwitchListTile(
            title: Text(l10n.dualPaneMode),
            subtitle: Text(l10n.dualPaneModeSubtitle),
            secondary: const Icon(Icons.splitscreen),
            value: settings.dualPaneEnabled,
            onChanged: (val) => notifier.setDualPaneEnabled(val),
          ),
          const Divider(height: 1),
          ListTile(
            key: const ValueKey('settings_sidebar_shortcuts_tile'),
            leading: const Icon(Icons.dashboard_customize_outlined),
            title: Text(l10n.showSidebarShortcuts),
            subtitle: Text(
              _sidebarShortcutsSummary(settings.sidebarShortcuts, l10n),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showSidebarShortcutsDialog(
              context,
              settings,
              notifier,
              l10n,
            ),
          ),
          const Divider(height: 1),
          _buildResponsiveSettingRow(
            context: context,
            leadingIcon: Icons.bolt_outlined,
            title: l10n.navigationPrefetchTitle,
            subtitle: Text(
              _prefetchModeDesc(settings.navigationPrefetchMode, l10n),
              style: const TextStyle(fontSize: 12),
            ),
            controlBuilder: (isCompact) => _wrapCompactDropdown(
              context,
              isCompact: isCompact,
              child: DropdownButton<NavigationPrefetchMode>(
                key: const ValueKey('settings_navigation_prefetch_dropdown'),
                value: settings.navigationPrefetchMode,
                isExpanded: isCompact,
                alignment: isCompact
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                underline: const SizedBox.shrink(),
                selectedItemBuilder: (context) => _buildDropdownSelectedItems(
                  NavigationPrefetchMode.values
                      .map((mode) => _prefetchModeLabel(mode, l10n))
                      .toList(),
                  isCompact: isCompact,
                ),
                items: NavigationPrefetchMode.values.map((mode) {
                  return DropdownMenuItem<NavigationPrefetchMode>(
                    value: mode,
                    child: Text(
                      _prefetchModeLabel(mode, l10n),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    notifier.setNavigationPrefetchMode(val);
                  }
                },
              ),
            ),
          ),
          const Divider(height: 1),
          _buildResponsiveSettingRow(
            context: context,
            leadingIcon: Icons.touch_app_outlined,
            title: l10n.longPressActionTitle,
            subtitle: Text(
              _longPressActionDesc(settings.longPressAction, l10n),
              style: const TextStyle(fontSize: 12),
            ),
            controlBuilder: (isCompact) => _wrapCompactDropdown(
              context,
              isCompact: isCompact,
              child: DropdownButton<LongPressAction>(
                key: const ValueKey('settings_long_press_dropdown'),
                value: settings.longPressAction,
                isExpanded: isCompact,
                alignment: isCompact
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                underline: const SizedBox.shrink(),
                selectedItemBuilder: (context) => _buildDropdownSelectedItems(
                  LongPressAction.values
                      .map((action) => _longPressActionLabel(action, l10n))
                      .toList(),
                  isCompact: isCompact,
                ),
                items: LongPressAction.values.map((action) {
                  return DropdownMenuItem<LongPressAction>(
                    value: action,
                    child: Text(
                      _longPressActionLabel(action, l10n),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    notifier.setLongPressAction(val);
                  }
                },
              ),
            ),
          ),
          const Divider(height: 1),
          _buildResponsiveSettingRow(
            context: context,
            leadingIcon: Icons.downloading_outlined,
            title: l10n.defaultDownloadFolder,
            subtitle: Text(
              settings.customDownloadPath != null &&
                      settings.customDownloadPath!.isNotEmpty
                  ? settings.customDownloadPath!
                  : l10n.defaultDownloadFolderSystem,
              style: TextStyle(
                color: settings.customDownloadPath != null
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
            onTap: () => _showCustomDownloadFolderDialog(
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
                    onPressed: () => notifier.setCustomDownloadPath(null),
                  ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(l10n.change),
                  onPressed: () => _showCustomDownloadFolderDialog(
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
          _buildPreviewCacheSection(context, ref, settings, notifier, l10n),
        ],
      ),
    );
  }

  static const List<int> _previewAgeHourPresets = [1, 6, 24, 72, 168, 720];
  static const List<int> _previewSizeMbPresets = [50, 100, 250, 500, 1024, 2048];
  static const int _customPreviewLimitSentinel = -1;

  String _formatPreviewAgeLabel(int hours, AppLocalizations l10n) {
    if (hours >= 24 && hours % 24 == 0) {
      return l10n.previewCacheDaysValue(hours ~/ 24);
    }
    return l10n.previewCacheHoursValue(hours);
  }

  String _formatPreviewSizeLabel(int mb, AppLocalizations l10n) {
    if (mb >= 1024 && mb % 1024 == 0) {
      return l10n.previewCacheGbValue((mb ~/ 1024).toString());
    }
    if (mb >= 1024 && mb % 512 == 0) {
      return l10n.previewCacheGbValue((mb / 1024).toStringAsFixed(1));
    }
    return l10n.previewCacheMbValue(mb);
  }

  Widget _buildPreviewCacheSection(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final isTimeMode =
        settings.previewCacheEvictionMode == PreviewCacheEvictionMode.time;

    final ageOptions = <int>[
      ..._previewAgeHourPresets,
      if (!_previewAgeHourPresets.contains(settings.previewCacheMaxAgeHours))
        settings.previewCacheMaxAgeHours,
    ]..sort();

    final sizeOptions = <int>[
      ..._previewSizeMbPresets,
      if (!_previewSizeMbPresets.contains(settings.previewCacheMaxSizeMb))
        settings.previewCacheMaxSizeMb,
    ]..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.cached_rounded,
                    size: 20,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.previewCacheTitle,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('settings_clear_preview_cache_button'),
                    icon: const Icon(Icons.cleaning_services_outlined, size: 16),
                    label: Text(l10n.previewCacheClearButton),
                    onPressed: () async {
                      await ref
                          .read(fileOpenerServiceProvider)
                          .clearRegularPreviews();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(l10n.previewCacheClearedFeedback),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                l10n.previewCacheSubtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<PreviewCacheEvictionMode>(
                  key: const ValueKey('settings_preview_cache_mode_segmented'),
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
                      notifier.setPreviewCacheEvictionMode(selection.first);
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        if (isTimeMode)
          _buildResponsiveSettingRow(
            context: context,
            leadingIcon: Icons.timer_outlined,
            title: l10n.previewCacheMaxAgeTitle,
            subtitle: Text(
              l10n.previewCacheMaxAgeSubtitle,
              style: const TextStyle(fontSize: 12),
            ),
            controlBuilder: (isCompact) => _wrapCompactDropdown(
              context,
              isCompact: isCompact,
              child: DropdownButton<int>(
                key: const ValueKey('settings_preview_cache_age_dropdown'),
                value: settings.previewCacheMaxAgeHours,
                isExpanded: isCompact,
                alignment: isCompact
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                underline: const SizedBox.shrink(),
                selectedItemBuilder: (context) => _buildDropdownSelectedItems(
                  [
                    ...ageOptions.map((h) => _formatPreviewAgeLabel(h, l10n)),
                    l10n.previewCacheCustomOption,
                  ],
                  isCompact: isCompact,
                ),
                items: [
                  ...ageOptions.map(
                    (h) => DropdownMenuItem<int>(
                      value: h,
                      child: Text(
                        _formatPreviewAgeLabel(h, l10n),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  DropdownMenuItem<int>(
                    value: _customPreviewLimitSentinel,
                    child: Text(
                      l10n.previewCacheCustomOption,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (val) async {
                  if (val == null) return;
                  if (val == _customPreviewLimitSentinel) {
                    final custom = await showDialog<int>(
                      context: context,
                      builder: (ctx) => _CustomNumericLimitDialog(
                        title: l10n.previewCacheCustomAgeDialogTitle,
                        labelText: l10n.previewCacheCustomAgeHint,
                        errorText: l10n.previewCacheCustomAgeError,
                        initialValue: settings.previewCacheMaxAgeHours,
                        minValue: AppSettings.minPreviewCacheAgeHours,
                        maxValue: AppSettings.maxPreviewCacheAgeHours,
                      ),
                    );
                    if (custom != null) {
                      await notifier.setPreviewCacheMaxAgeHours(custom);
                    }
                  } else {
                    await notifier.setPreviewCacheMaxAgeHours(val);
                  }
                },
              ),
            ),
          )
        else
          _buildResponsiveSettingRow(
            context: context,
            leadingIcon: Icons.sd_storage_outlined,
            title: l10n.previewCacheMaxSizeTitle,
            subtitle: Text(
              l10n.previewCacheMaxSizeSubtitle,
              style: const TextStyle(fontSize: 12),
            ),
            controlBuilder: (isCompact) => _wrapCompactDropdown(
              context,
              isCompact: isCompact,
              child: DropdownButton<int>(
                key: const ValueKey('settings_preview_cache_size_dropdown'),
                value: settings.previewCacheMaxSizeMb,
                isExpanded: isCompact,
                alignment: isCompact
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                underline: const SizedBox.shrink(),
                selectedItemBuilder: (context) => _buildDropdownSelectedItems(
                  [
                    ...sizeOptions.map((mb) => _formatPreviewSizeLabel(mb, l10n)),
                    l10n.previewCacheCustomOption,
                  ],
                  isCompact: isCompact,
                ),
                items: [
                  ...sizeOptions.map(
                    (mb) => DropdownMenuItem<int>(
                      value: mb,
                      child: Text(
                        _formatPreviewSizeLabel(mb, l10n),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  DropdownMenuItem<int>(
                    value: _customPreviewLimitSentinel,
                    child: Text(
                      l10n.previewCacheCustomOption,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (val) async {
                  if (val == null) return;
                  if (val == _customPreviewLimitSentinel) {
                    final custom = await showDialog<int>(
                      context: context,
                      builder: (ctx) => _CustomNumericLimitDialog(
                        title: l10n.previewCacheCustomSizeDialogTitle,
                        labelText: l10n.previewCacheCustomSizeHint,
                        errorText: l10n.previewCacheCustomSizeError,
                        initialValue: settings.previewCacheMaxSizeMb,
                        minValue: AppSettings.minPreviewCacheSizeMb,
                        maxValue: AppSettings.maxPreviewCacheSizeMb,
                      ),
                    );
                    if (custom != null) {
                      await notifier.setPreviewCacheMaxSizeMb(custom);
                    }
                  } else {
                    await notifier.setPreviewCacheMaxSizeMb(val);
                  }
                },
              ),
            ),
          ),
      ],
    );
  }

  /// Dialog allowing user to select or manually enter a custom download folder.
  Future<void> _showCustomDownloadFolderDialog(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _CustomDownloadFolderDialog(
        initialPath: settings.customDownloadPath,
        notifier: notifier,
        l10n: l10n,
      ),
    );
  }

  String _sidebarShortcutLabel(
    SidebarShortcut shortcut,
    AppLocalizations l10n,
  ) {
    switch (shortcut) {
      case SidebarShortcut.globalSearch:
        return l10n.globalSearch;
      case SidebarShortcut.addCloud:
        return l10n.addCloud;
      case SidebarShortcut.dualPaneMode:
        return l10n.dualPaneMode;
      case SidebarShortcut.settings:
        return l10n.settingsTitle;
    }
  }

  IconData _sidebarShortcutIcon(SidebarShortcut shortcut) {
    switch (shortcut) {
      case SidebarShortcut.globalSearch:
        return Icons.search_rounded;
      case SidebarShortcut.addCloud:
        return Icons.add_circle_outline_rounded;
      case SidebarShortcut.dualPaneMode:
        return Icons.splitscreen;
      case SidebarShortcut.settings:
        return Icons.settings_outlined;
    }
  }

  String _sidebarShortcutsSummary(
    Set<SidebarShortcut> shortcuts,
    AppLocalizations l10n,
  ) {
    if (shortcuts.isEmpty) {
      return l10n.sidebarShortcutsNone;
    }
    return SidebarShortcut.values
        .where(shortcuts.contains)
        .map((s) => _sidebarShortcutLabel(s, l10n))
        .join(', ');
  }

  Future<void> _showSidebarShortcutsDialog(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) async {
    final selected = Set<SidebarShortcut>.of(settings.sidebarShortcuts);

    final result = await showDialog<Set<SidebarShortcut>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(l10n.showSidebarShortcuts),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.sidebarShortcutsDialogDescription,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final shortcut in SidebarShortcut.values)
                    CheckboxListTile(
                      key: ValueKey('sidebar_shortcut_checkbox_${shortcut.name}'),
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(_sidebarShortcutIcon(shortcut)),
                      title: Text(_sidebarShortcutLabel(shortcut, l10n)),
                      value: selected.contains(shortcut),
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            selected.add(shortcut);
                          } else {
                            selected.remove(shortcut);
                          }
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(selected),
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );

    if (result != null) {
      await notifier.setSidebarShortcuts(result);
    }
  }

  /// Opens an external URL and shows a snackbar if launching fails.
  Future<void> _openExternalUrl(
    BuildContext context,
    AppLocalizations l10n,
    String url,
  ) async {
    final success = await UrlUtils.openWebUrl(Uri.parse(url));
    if (!success && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.errorOpenBrowser(url)),
        ),
      );
    }
  }

  /// Minimalistic action chip/button for external project & support links.
  Widget _buildAboutLinkButton({
    required BuildContext context,
    required AppLocalizations l10n,
    required IconData icon,
    required String label,
    required String url,
    bool tonal = false,
  }) {
    final style = OutlinedButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    );
    if (tonal) {
      return FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        icon: Icon(icon, size: 18),
        label: Text(label),
        onPressed: () => _openExternalUrl(context, l10n, url),
      );
    }
    return OutlinedButton.icon(
      style: style,
      icon: Icon(icon, size: 18),
      label: Text(label),
      onPressed: () => _openExternalUrl(context, l10n, url),
    );
  }

  /// Security and encrypted storage management card.
  Widget _buildSecurityCard(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final lockState = ref.watch(appLockProvider);
    final appLockService = ref.read(appLockServiceProvider);

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: _buildSectionHeader(
              icon: const Icon(Icons.security, color: Colors.green),
              title: l10n.securityAndEncryption,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              l10n.securityArchitectureDescription,
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
          ),
          const Divider(height: 16),

          // --- App Lock Section ---
          SwitchListTile(
            secondary: const Icon(Icons.lock_outline_rounded),
            title: Text(
              l10n.appLock,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              settings.appLockEnabled
                  ? l10n.appLockActiveSubtitle
                  : l10n.appLockSubtitle,
            ),
            value: settings.appLockEnabled,
            onChanged: (enabled) async {
              if (enabled) {
                // Open PIN setup dialog
                final success = await showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (ctx) => PinSetupDialog(
                    mode: PinDialogMode.setup,
                    onSaveNewPin: (pin) async {
                      await appLockService.savePin(pin);
                      await notifier.setAppLockEnabled(true);
                      await ref.read(appLockProvider.notifier).refreshCapabilities();
                    },
                  ),
                );

                if (success == true && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        l10n.appLockEnabledSnackbar,
                      ),
                    ),
                  );
                }
              } else {
                // Verify old PIN before disabling
                final verified = await showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (ctx) => PinSetupDialog(
                    mode: PinDialogMode.verify,
                    onVerifyOldPin: appLockService.verifyPin,
                  ),
                );

                if (verified == true) {
                  await notifier.setAppLockEnabled(false);
                  await appLockService.clearPin();
                  await ref.read(appLockProvider.notifier).refreshCapabilities();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          l10n.appLockDisabledSnackbar,
                        ),
                      ),
                    );
                  }
                }
              }
            },
          ),

          if (settings.appLockEnabled) ...[
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.password_rounded),
              title: Text(l10n.changePin),
              subtitle: Text(l10n.changePinSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final success = await showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (ctx) => PinSetupDialog(
                    mode: PinDialogMode.change,
                    onVerifyOldPin: appLockService.verifyPin,
                    onSaveNewPin: appLockService.savePin,
                  ),
                );

                if (success == true && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        l10n.pinChangedSnackbar,
                      ),
                    ),
                  );
                }
              },
            ),
            const Divider(height: 1),
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint_rounded),
              title: Text(l10n.biometricAuth),
              subtitle: Text(
                lockState.canCheckBiometrics
                    ? l10n.biometricAuthSubtitle
                    : l10n.biometricNotAvailable,
              ),
              value: settings.useBiometrics && lockState.canCheckBiometrics,
              onChanged: lockState.canCheckBiometrics
                  ? (val) => notifier.setUseBiometrics(val)
                  : null,
            ),
            const Divider(height: 1),
            _buildResponsiveSettingRow(
              context: context,
              leadingIcon: Icons.timer_outlined,
              title: l10n.autoLock,
              subtitle: Text(l10n.autoLockSubtitle),
              controlBuilder: (isCompact) => _wrapCompactDropdown(
                context,
                isCompact: isCompact,
                child: DropdownButton<int>(
                  value: settings.autoLockTimeoutMinutes,
                  isExpanded: isCompact,
                  alignment: isCompact
                      ? AlignmentDirectional.centerStart
                      : AlignmentDirectional.centerEnd,
                  underline: const SizedBox.shrink(),
                  selectedItemBuilder: (context) => _buildDropdownSelectedItems(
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

          const Divider(height: 16),
          ListTile(
            leading: const Icon(Icons.sync_outlined),
            title: Text(l10n.syncCloudAccounts),
            subtitle: Text(
              l10n.syncCloudAccountsSubtitle,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              ref.read(cloudAccountsProvider.notifier).loadRemotes();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    l10n.syncCloudAccountsSuccess,
                  ),
                ),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.delete_forever_outlined, color: Colors.red),
            title: Text(
              l10n.clearAllCredentials,
              style: const TextStyle(color: Colors.red),
            ),
            subtitle: Text(
              l10n.clearAllCredentialsSubtitle,
            ),
            onTap: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(
                    l10n.clearCredentialsDialogTitle,
                  ),
                  content: Text(
                    l10n.clearCredentialsDialogContent,
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: Text(l10n.cancel),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Colors.red),
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: Text(l10n.delete),
                    ),
                  ],
                ),
              );

              if (confirm == true) {
                await ref.read(secureConfigServiceProvider).clearConfig();
                await ref.read(rcloneServiceProvider).loadConfigInMemory('');
                ref.read(directoryCacheServiceProvider).clearAll();
                await ref.read(favoritesProvider.notifier).clearAll();
                await ref.read(searchProvider.notifier).clearSearch();
                ref.read(fileExplorerProvider.notifier).reset();
                ref.read(secondaryFileExplorerProvider.notifier).reset();
                await ref.read(fileOpenerServiceProvider).clearAllPreviews();
                await ref.read(cloudAccountsProvider.notifier).loadRemotes();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        l10n.clearCredentialsSuccess,
                      ),
                    ),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }

  /// App, technology information, links, and minimalistic Liberapay support card.
  Widget _buildAboutCard(BuildContext context, AppLocalizations l10n) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader(
              icon: const UnifyCloudLogo(size: 32),
              title: l10n.aboutUnifyCloud,
            ),
            const SizedBox(height: 12),
            Text(l10n.appVersion),
            const SizedBox(height: 4),
            Text(l10n.developerInfo),
            const SizedBox(height: 4),
            Text(
              l10n.engineInfo,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.frameworkInfo,
            ),
            const SizedBox(height: 4),
            Text(l10n.licenseInfo),
            const SizedBox(height: 4),
            Text(l10n.copyrightInfo),
            const Divider(height: 24),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildAboutLinkButton(
                  context: context,
                  l10n: l10n,
                  icon: Icons.language_rounded,
                  label: l10n.websiteLink,
                  url: websiteUrl,
                ),
                _buildAboutLinkButton(
                  context: context,
                  l10n: l10n,
                  icon: Icons.menu_book_rounded,
                  label: l10n.wikiLink,
                  url: wikiUrl,
                ),
                _buildAboutLinkButton(
                  context: context,
                  l10n: l10n,
                  icon: Icons.code_rounded,
                  label: l10n.viewSourceOnGitLab,
                  url: gitlabRepoUrl,
                ),
                _buildAboutLinkButton(
                  context: context,
                  l10n: l10n,
                  icon: Icons.volunteer_activism_outlined,
                  label: l10n.supportLiberapayTitle,
                  url: liberapayUrl,
                  tonal: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Desktop system integration, autostart, and system tray card.
  Widget _buildDesktopCard(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final autostartService = ref.watch(desktopAutostartServiceProvider);

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: _buildSectionHeader(
              icon: Icon(
                Icons.desktop_windows_rounded,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: l10n.desktopAndSystem,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              l10n.desktopAndSystemSubtitle,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const Divider(height: 16),

          // Autostart on Login (Linux XDG/Flatpak Portal, Windows Registry, macOS LaunchAgents)
          if (autostartService.isSupported) ...[
            SwitchListTile(
              key: const ValueKey('settings_autostart_switch'),
              secondary: const Icon(Icons.power_settings_new_rounded),
              title: Text(
                l10n.autostartOnBoot,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(l10n.autostartOnBootSubtitle),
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

          // Minimize to System Tray
          SwitchListTile(
            secondary: const Icon(Icons.vertical_align_bottom_rounded),
            title: Text(
              l10n.minimizeToTray,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(l10n.minimizeToTraySubtitle),
            value: settings.minimizeToTray,
            onChanged: (val) {
              notifier.setMinimizeToTray(val);
            },
          ),
        ],
      ),
    );
  }
}

class _CustomDownloadFolderDialog extends StatefulWidget {
  const _CustomDownloadFolderDialog({
    required this.initialPath,
    required this.notifier,
    required this.l10n,
  });

  final String? initialPath;
  final SettingsNotifier notifier;
  final AppLocalizations l10n;

  @override
  State<_CustomDownloadFolderDialog> createState() =>
      _CustomDownloadFolderDialogState();
}

class _CustomDownloadFolderDialogState
    extends State<_CustomDownloadFolderDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialPath ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.folder_outlined),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l10n.defaultDownloadFolder,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.customDownloadFolderDialogPrompt,
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: InputDecoration(
                      labelText: l10n.folderPath,
                      hintText: l10n.folderPathHint,
                      border: const OutlineInputBorder(),
                      isDense: true,
                      prefixIcon: const Icon(Icons.folder_open, size: 20),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  icon: const Icon(Icons.search),
                  tooltip: l10n.browseWithSystemPicker,
                  onPressed: () async {
                    try {
                      // Directory() and rclone require a filesystem path rather than an Android SAF content:// URI.
                      // ignore: deprecated_member_use
                      final selectedPath = await FilePicker.getDirectoryPath();
                      if (mounted &&
                          selectedPath != null &&
                          selectedPath.isNotEmpty) {
                        _controller.text = selectedPath;
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              l10n.errorOpenPicker(e.toString()),
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        if (widget.initialPath != null)
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              widget.notifier.setCustomDownloadPath(null);
            },
            child: Text(l10n.restoreDefault),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            final text = _controller.text.trim();
            widget.notifier.setCustomDownloadPath(text.isEmpty ? null : text);
            Navigator.of(context).pop();
          },
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

class _CustomNumericLimitDialog extends StatefulWidget {
  const _CustomNumericLimitDialog({
    required this.title,
    required this.labelText,
    required this.errorText,
    required this.initialValue,
    required this.minValue,
    required this.maxValue,
  });

  final String title;
  final String labelText;
  final String errorText;
  final int initialValue;
  final int minValue;
  final int maxValue;

  @override
  State<_CustomNumericLimitDialog> createState() =>
      _CustomNumericLimitDialogState();
}

class _CustomNumericLimitDialogState extends State<_CustomNumericLimitDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue.toString(),
  );
  String? _validationError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null ||
        parsed < widget.minValue ||
        parsed > widget.maxValue) {
      setState(() => _validationError = widget.errorText);
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('settings_preview_cache_custom_input'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        onChanged: (_) {
          if (_validationError != null) {
            setState(() => _validationError = null);
          }
        },
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: widget.labelText,
          errorText: _validationError,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('settings_preview_cache_custom_save'),
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
