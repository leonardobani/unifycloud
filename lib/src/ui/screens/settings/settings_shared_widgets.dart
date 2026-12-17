import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../models/cloud_models.dart';
import '../../../models/device_mount.dart';
import '../../../models/settings_models.dart';
import '../../../models/shared_models.dart';
import '../../../providers/app_lock_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/app_lock_service.dart';
import '../../../utils/url_utils.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pin_setup_dialog.dart';

const String settingsGitlabRepoUrl =
    'https://gitlab.com/unifycloud-app/unifycloud';
const String settingsWikiUrl =
    'https://gitlab.com/unifycloud-app/unifycloud/-/wikis/home';
const String settingsWebsiteUrl =
    'https://unifycloud.leonardobani.dev/index.html';
const String settingsLiberapayUrl = 'https://liberapay.com/leonardobani/';
const String settingsKofiUrl = 'https://ko-fi.com/leonardobani';
const String settingsSupportEmail =
    'contact-project+unifycloud-app-unifycloud-86536105-issue-@incoming.gitlab.com';

/// Returns a human-friendly display label for any supported language code or 'system'.
String getLanguageDisplayName(String code, AppLocalizations l10n) {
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

String themePresetTitle(AppThemePreset preset, AppLocalizations l10n) {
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

String themePresetDesc(AppThemePreset preset, AppLocalizations l10n) {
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

String longPressActionLabel(LongPressAction action, AppLocalizations l10n) {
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

String longPressActionDesc(LongPressAction action, AppLocalizations l10n) {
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

String prefetchModeLabel(NavigationPrefetchMode mode, AppLocalizations l10n) {
  switch (mode) {
    case NavigationPrefetchMode.off:
      return l10n.prefetchModeOff;
    case NavigationPrefetchMode.balanced:
      return l10n.prefetchModeBalanced;
    case NavigationPrefetchMode.aggressive:
      return l10n.prefetchModeAggressive;
  }
}

String prefetchModeDesc(NavigationPrefetchMode mode, AppLocalizations l10n) {
  switch (mode) {
    case NavigationPrefetchMode.off:
      return l10n.prefetchModeOffDesc;
    case NavigationPrefetchMode.balanced:
      return l10n.prefetchModeBalancedDesc;
    case NavigationPrefetchMode.aggressive:
      return l10n.prefetchModeAggressiveDesc;
  }
}

String thumbnailModeLabel(ThumbnailMode mode, AppLocalizations l10n) {
  switch (mode) {
    case ThumbnailMode.off:
      return l10n.thumbnailModeOff;
    case ThumbnailMode.wifiAndLocal:
      return l10n.thumbnailModeWifiAndLocal;
    case ThumbnailMode.always:
      return l10n.thumbnailModeAlways;
  }
}

String thumbnailModeDesc(ThumbnailMode mode, AppLocalizations l10n) {
  switch (mode) {
    case ThumbnailMode.off:
      return l10n.thumbnailModeOffDesc;
    case ThumbnailMode.wifiAndLocal:
      return l10n.thumbnailModeWifiAndLocalDesc;
    case ThumbnailMode.always:
      return l10n.thumbnailModeAlwaysDesc;
  }
}

/// Formats a preview-cache max age in hours as localized hours or whole days.
String formatPreviewAgeLabel(int hours, AppLocalizations l10n) {
  if (hours >= 24 && hours % 24 == 0) {
    return l10n.previewCacheDaysValue(hours ~/ 24);
  }
  return l10n.previewCacheHoursValue(hours);
}

/// Formats a preview-cache max size in MB as localized MB or GB.
String formatPreviewSizeLabel(int mb, AppLocalizations l10n) {
  if (mb >= 1024 && mb % 1024 == 0) {
    return l10n.previewCacheGbValue((mb ~/ 1024).toString());
  }
  if (mb >= 1024 && mb % 512 == 0) {
    return l10n.previewCacheGbValue((mb / 1024).toStringAsFixed(1));
  }
  return l10n.previewCacheMbValue(mb);
}

String quickPeekQualityLabel(
  QuickPeekQualityMode mode,
  AppLocalizations l10n,
) {
  switch (mode) {
    case QuickPeekQualityMode.original:
      return l10n.quickPeekQualityOriginal;
    case QuickPeekQualityMode.hdPreview:
      return l10n.quickPeekQualityHdPreview;
  }
}

String nativeWebAppModeLabel(NativeWebAppMode mode, AppLocalizations l10n) {
  switch (mode) {
    case NativeWebAppMode.cloudOnly:
      return l10n.nativeWebAppModeCloudOnly;
    case NativeWebAppMode.cloudAndLocal:
      return l10n.nativeWebAppModeCloudAndLocal;
    case NativeWebAppMode.off:
      return l10n.nativeWebAppModeOff;
  }
}

String nativeWebAppModeDesc(NativeWebAppMode mode, AppLocalizations l10n) {
  switch (mode) {
    case NativeWebAppMode.cloudOnly:
      return l10n.nativeWebAppModeCloudOnlyDesc;
    case NativeWebAppMode.cloudAndLocal:
      return l10n.nativeWebAppModeCloudAndLocalDesc;
    case NativeWebAppMode.off:
      return l10n.nativeWebAppModeOffDesc;
  }
}

String dualPaneModeLabel(DualPaneMode mode, AppLocalizations l10n) {
  switch (mode) {
    case DualPaneMode.always:
      return l10n.dualPaneModeAlways;
    case DualPaneMode.landscapeOnly:
      return l10n.dualPaneModeLandscapeOnly;
    case DualPaneMode.off:
      return l10n.dualPaneModeOff;
  }
}

String dualPaneModeDesc(DualPaneMode mode, AppLocalizations l10n) {
  switch (mode) {
    case DualPaneMode.always:
      return l10n.dualPaneModeAlwaysDesc;
    case DualPaneMode.landscapeOnly:
      return l10n.dualPaneModeLandscapeOnlyDesc;
    case DualPaneMode.off:
      return l10n.dualPaneModeOffDesc;
  }
}

String sidebarShortcutLabel(SidebarShortcut shortcut, AppLocalizations l10n) {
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

IconData sidebarShortcutIcon(SidebarShortcut shortcut) {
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

String sidebarShortcutsSummary(
  Set<SidebarShortcut> shortcuts,
  AppLocalizations l10n,
) {
  if (shortcuts.isEmpty) {
    return l10n.sidebarShortcutsNone;
  }
  return SidebarShortcut.values
      .where(shortcuts.contains)
      .map((s) => sidebarShortcutLabel(s, l10n))
      .join(', ');
}

/// Shared Light / Dark / System segmented control.
class ThemeModeSegmentedControl extends StatelessWidget {
  const ThemeModeSegmentedControl({
    super.key,
    required this.themeMode,
    required this.onChanged,
    required this.l10n,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onChanged;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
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
        selected: {themeMode},
        onSelectionChanged: (newSelection) {
          if (newSelection.isNotEmpty) {
            onChanged(newSelection.first);
          }
        },
      ),
    );
  }
}

/// Shared 2-column responsive visual theme preset selector grid.
class ThemePresetGrid extends StatelessWidget {
  const ThemePresetGrid({
    super.key,
    required this.selectedPreset,
    required this.onSelected,
    required this.l10n,
    this.keyPrefix = 'theme_preset_',
  });

  final AppThemePreset selectedPreset;
  final ValueChanged<AppThemePreset> onSelected;
  final AppLocalizations l10n;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 300 ? 2 : 1;
        const spacing = 10.0;
        final itemWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: AppThemePreset.values.map((preset) {
            final isSelected = selectedPreset == preset;
            final swatches = AppTheme.previewSwatches(preset, theme.brightness);
            final title = themePresetTitle(preset, l10n);
            final desc = themePresetDesc(preset, l10n);

            return SizedBox(
              width: itemWidth,
              child: InkWell(
                key: ValueKey('$keyPrefix${preset.name}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => onSelected(preset),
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
                                AppTheme.getDeviceIcon(context: context),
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
}

/// Shared scalable language selector dropdown / segmented control.
class LanguageSelector extends StatelessWidget {
  const LanguageSelector({
    super.key,
    required this.languageCode,
    required this.onChanged,
    required this.l10n,
    this.dropdownKey = const ValueKey('settings_language_dropdown'),
  });

  final String languageCode;
  final ValueChanged<String> onChanged;
  final AppLocalizations l10n;
  final Key dropdownKey;

  @override
  Widget build(BuildContext context) {
    const supported = AppLocalizations.supportedLocales;
    if (supported.length <= 2) {
      return SizedBox(
        width: double.infinity,
        child: SegmentedButton<String>(
          segments: [
            ...supported.map(
              (loc) => ButtonSegment<String>(
                value: loc.languageCode,
                icon: Icon(
                  loc.languageCode == 'en' ? Icons.language : Icons.translate,
                ),
                label: Text(getLanguageDisplayName(loc.languageCode, l10n)),
              ),
            ),
            ButtonSegment<String>(
              value: 'system',
              icon: const Icon(Icons.auto_mode_outlined),
              label: Text(l10n.langSystem),
            ),
          ],
          selected: {
            if (supported.any((l) => l.languageCode == languageCode) ||
                languageCode == 'system')
              languageCode
            else
              'system',
          },
          onSelectionChanged: (newSelection) {
            if (newSelection.isNotEmpty) {
              onChanged(newSelection.first);
            }
          },
        ),
      );
    }

    final availableOptions = <String>[
      'system',
      ...supported.map((l) => l.languageCode),
    ];
    final currentSelected = availableOptions.contains(languageCode)
        ? languageCode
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
                key: dropdownKey,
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
                    onChanged(newVal);
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared responsive dropdown row for choosing [DualPaneMode]
/// (`Always` / `Landscape only` / `Off`), reused across Settings and Quick Guide.
class DualPaneModeSettingRow extends StatelessWidget {
  const DualPaneModeSettingRow({
    super.key,
    required this.mode,
    required this.onChanged,
    required this.l10n,
    this.dropdownKey = const ValueKey('settings_dual_pane_mode_dropdown'),
  });

  final DualPaneMode mode;
  final ValueChanged<DualPaneMode> onChanged;
  final AppLocalizations l10n;
  final Key dropdownKey;

  @override
  Widget build(BuildContext context) {
    return ResponsiveSettingRow(
      leadingIcon: Icons.splitscreen,
      title: l10n.dualPaneMode,
      subtitle: Text(
        dualPaneModeDesc(mode, l10n),
        style: const TextStyle(fontSize: 12),
      ),
      controlBuilder: (isCompact) => CompactDropdownWrapper(
        isCompact: isCompact,
        child: DropdownButton<DualPaneMode>(
          key: dropdownKey,
          value: mode,
          isExpanded: isCompact,
          alignment: isCompact
              ? AlignmentDirectional.centerStart
              : AlignmentDirectional.centerEnd,
          underline: const SizedBox.shrink(),
          selectedItemBuilder: (context) => buildDropdownSelectedItems(
            DualPaneMode.values
                .map((m) => dualPaneModeLabel(m, l10n))
                .toList(),
            isCompact: isCompact,
          ),
          items: DualPaneMode.values.map((m) {
            return DropdownMenuItem<DualPaneMode>(
              value: m,
              child: Text(
                dualPaneModeLabel(m, l10n),
                overflow: TextOverflow.ellipsis,
              ),
            );
          }).toList(),
          onChanged: (val) {
            if (val != null) {
              onChanged(val);
            }
          },
        ),
      ),
    );
  }
}

/// Consistent section card header row used across Settings sub-screens.
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({
    super.key,
    required this.icon,
    required this.title,
  });

  final Widget icon;
  final String title;

  @override
  Widget build(BuildContext context) {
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
}

/// Renders a setting row side-by-side on wide containers and stacks [controlBuilder]
/// cleanly beneath the text on narrow viewports so long labels/paths aren't squished.
class ResponsiveSettingRow extends StatelessWidget {
  const ResponsiveSettingRow({
    super.key,
    required this.leadingIcon,
    required this.title,
    required this.subtitle,
    required this.controlBuilder,
    this.onTap,
  });

  final IconData leadingIcon;
  final String title;
  final Widget subtitle;
  final Widget Function(bool isCompact) controlBuilder;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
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
}

/// Wraps a [DropdownButton] in an outlined container when stacked in compact mode.
class CompactDropdownWrapper extends StatelessWidget {
  const CompactDropdownWrapper({
    super.key,
    required this.isCompact,
    required this.child,
  });

  final bool isCompact;
  final Widget child;

  @override
  Widget build(BuildContext context) {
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
}

/// Builds selected dropdown button labels aligned right on wide rows and left on compact rows.
List<Widget> buildDropdownSelectedItems(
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

/// Opens an external URL and shows a snackbar if launching fails.
Future<void> openExternalUrl(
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

/// Dialog letting users choose which quick shortcuts appear in the wide-screen sidebar.
Future<void> showSidebarShortcutsDialog(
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
                    secondary: Icon(sidebarShortcutIcon(shortcut)),
                    title: Text(sidebarShortcutLabel(shortcut, l10n)),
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

/// Dialog allowing user to select or manually enter a custom download folder.
Future<void> showCustomDownloadFolderDialog(
  BuildContext context,
  AppSettings settings,
  SettingsNotifier notifier,
  AppLocalizations l10n,
) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => CustomDownloadFolderDialog(
      initialPath: settings.customDownloadPath,
      notifier: notifier,
      l10n: l10n,
    ),
  );
}

class CustomDownloadFolderDialog extends StatefulWidget {
  const CustomDownloadFolderDialog({
    super.key,
    required this.initialPath,
    required this.notifier,
    required this.l10n,
  });

  final String? initialPath;
  final SettingsNotifier notifier;
  final AppLocalizations l10n;

  @override
  State<CustomDownloadFolderDialog> createState() =>
      _CustomDownloadFolderDialogState();
}

class _CustomDownloadFolderDialogState
    extends State<CustomDownloadFolderDialog> {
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

class CustomNumericLimitDialog extends StatefulWidget {
  const CustomNumericLimitDialog({
    super.key,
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
  State<CustomNumericLimitDialog> createState() =>
      _CustomNumericLimitDialogState();
}

class _CustomNumericLimitDialogState extends State<CustomNumericLimitDialog> {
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

/// Builds a concise localized summary of the configured default Global Search scope.
String defaultSearchScopeSummary(
  AppSettings settings,
  AppLocalizations l10n,
) {
  final categories = <String>[
    if (settings.searchIncludeCloudsByDefault)
      l10n.defaultSearchScopeCategoryClouds,
    if (settings.searchIncludeSharedByDefault)
      l10n.defaultSearchScopeCategoryShared,
    if (settings.searchIncludeLocalByDefault)
      l10n.defaultSearchScopeCategoryLocal,
  ];
  final overrideCount = settings.searchDefaultDriveOverrides.length;
  if (categories.isEmpty && overrideCount == 0) {
    return l10n.defaultSearchScopeNone;
  }
  final base = categories.isEmpty
      ? l10n.defaultSearchScopeCustomOverrides(overrideCount)
      : categories.join(', ');
  if (categories.isNotEmpty && overrideCount > 0) {
    return '$base • ${l10n.defaultSearchScopeCustomOverrides(overrideCount)}';
  }
  return base;
}

/// Dialog letting users configure which categories (Cloud Accounts, Shared with me,
/// Local Device Disks) and individual drives are searched by default in Global Search.
///
/// Returns `true` if the user saved changes, `false` if cancelled.
Future<bool> showDefaultSearchScopeDialog(
  BuildContext context, {
  required AppSettings settings,
  required SettingsNotifier notifier,
  required List<CloudRemote> remotes,
  required List<DeviceMount> mounts,
  required AppLocalizations l10n,
}) async {
  var includeClouds = settings.searchIncludeCloudsByDefault;
  var includeShared = settings.searchIncludeSharedByDefault;
  var includeLocal = settings.searchIncludeLocalByDefault;
  final overrides = Map<String, bool>.from(settings.searchDefaultDriveOverrides);

  final sharedCapableRemotes = remotes.where((r) => r.supportsShared).toList();
  final cloudKeys = remotes.map((r) => r.name).toSet();
  final sharedKeys =
      sharedCapableRemotes.map((r) => SharedRemoteKey.forRemote(r.name)).toSet();
  final mountKeys = mounts.map((m) => m.remoteName).toSet();

  bool isCloudSelected(String name) => overrides[name] ?? includeClouds;
  bool isSharedSelected(String name) =>
      overrides[SharedRemoteKey.forRemote(name)] ?? includeShared;
  bool isLocalSelected(String remoteName) =>
      overrides[remoteName] ?? includeLocal;

  void setDriveOverride(String key, bool newValue, bool categoryDefault) {
    if (newValue == categoryDefault) {
      overrides.remove(key);
    } else {
      overrides[key] = newValue;
    }
  }

  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final colorScheme = Theme.of(ctx).colorScheme;

        Widget categoryHeader({
          required Key switchKey,
          required IconData icon,
          required String title,
          required bool value,
          required ValueChanged<bool> onChanged,
        }) {
          return Row(
            children: [
              Icon(icon, size: 18, color: colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.primary,
                  ),
                ),
              ),
              Switch(
                key: switchKey,
                value: value,
                onChanged: onChanged,
              ),
            ],
          );
        }

        return AlertDialog(
          title: Text(l10n.defaultSearchScopeTitle),
          content: SizedBox(
            width: 400,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 460),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.defaultSearchScopeDesc,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 1. Connected Cloud Accounts category + per-drive toggles
                    categoryHeader(
                      switchKey: const ValueKey('default_search_category_clouds'),
                      icon: Icons.cloud_outlined,
                      title: l10n.cloudAccountsSection,
                      value: includeClouds,
                      onChanged: (val) {
                        setDialogState(() {
                          includeClouds = val;
                          overrides.removeWhere(
                            (k, _) =>
                                cloudKeys.contains(k) ||
                                (!SharedRemoteKey.isSharedRemote(k) &&
                                    !k.startsWith(kDeviceMountRemotePrefix)),
                          );
                        });
                      },
                    ),
                    for (final r in remotes)
                      CheckboxListTile(
                        key: ValueKey('default_search_drive_${r.name}'),
                        dense: true,
                        contentPadding: const EdgeInsets.only(left: 12),
                        secondary: Icon(
                          r.isCrypt
                              ? Icons.lock_rounded
                              : AppTheme.getProviderIcon(r.type, context: ctx),
                          size: 18,
                          color: r.isCrypt
                              ? const Color(0xFF00BFA5)
                              : AppTheme.getProviderColor(r.type),
                        ),
                        title: Text(r.name),
                        value: isCloudSelected(r.name),
                        onChanged: (checked) {
                          if (checked == null) return;
                          setDialogState(() {
                            setDriveOverride(r.name, checked, includeClouds);
                          });
                        },
                      ),

                    const Divider(height: 16),

                    // 2. Shared with me category + per-account toggles
                    categoryHeader(
                      switchKey: const ValueKey('default_search_category_shared'),
                      icon: Icons.people_outline,
                      title: l10n.sharedWithMeSection,
                      value: includeShared,
                      onChanged: (val) {
                        setDialogState(() {
                          includeShared = val;
                          overrides.removeWhere(
                            (k, _) =>
                                sharedKeys.contains(k) ||
                                SharedRemoteKey.isSharedRemote(k),
                          );
                        });
                      },
                    ),
                    for (final r in sharedCapableRemotes)
                      CheckboxListTile(
                        key: ValueKey(
                          'default_search_drive_${SharedRemoteKey.forRemote(r.name)}',
                        ),
                        dense: true,
                        contentPadding: const EdgeInsets.only(left: 12),
                        secondary: Icon(
                          Icons.people_outline,
                          size: 18,
                          color: AppTheme.getProviderColor(r.type),
                        ),
                        title: Text(l10n.sharedRemoteTitle(r.name)),
                        value: isSharedSelected(r.name),
                        onChanged: (checked) {
                          if (checked == null) return;
                          setDialogState(() {
                            setDriveOverride(
                              SharedRemoteKey.forRemote(r.name),
                              checked,
                              includeShared,
                            );
                          });
                        },
                      ),

                    const Divider(height: 16),

                    // 3. Local Device Disks category + per-disk toggles
                    categoryHeader(
                      switchKey: const ValueKey('default_search_category_local'),
                      icon: Icons.storage_outlined,
                      title: l10n.deviceDisksSection,
                      value: includeLocal,
                      onChanged: (val) {
                        setDialogState(() {
                          includeLocal = val;
                          overrides.removeWhere(
                            (k, _) =>
                                mountKeys.contains(k) ||
                                k.startsWith(kDeviceMountRemotePrefix),
                          );
                        });
                      },
                    ),
                    for (final m in mounts)
                      CheckboxListTile(
                        key: ValueKey('default_search_drive_${m.remoteName}'),
                        dense: true,
                        contentPadding: const EdgeInsets.only(left: 12),
                        secondary: Icon(
                          AppTheme.getMountIcon(m.kind, context: ctx),
                          size: 18,
                          color: AppTheme.getMountColor(m.kind),
                        ),
                        title: Text(m.label),
                        subtitle: Text(
                          m.mountPath,
                          style: const TextStyle(fontSize: 11),
                          overflow: TextOverflow.ellipsis,
                        ),
                        value: isLocalSelected(m.remoteName),
                        onChanged: (checked) {
                          if (checked == null) return;
                          setDialogState(() {
                            setDriveOverride(
                              m.remoteName,
                              checked,
                              includeLocal,
                            );
                          });
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const ValueKey('default_search_scope_save_button'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.save),
            ),
          ],
        );
      },
    ),
  );

  if (saved == true) {
    await notifier.setDefaultSearchScope(
      includeClouds: includeClouds,
      includeShared: includeShared,
      includeLocal: includeLocal,
      driveOverrides: overrides,
    );
    return true;
  }
  return false;
}

/// Generic responsive setting row with a Material dropdown selector.
///
/// Consolidates the repeated [ResponsiveSettingRow] + [CompactDropdownWrapper] +
/// [DropdownButton] boilerplate shared between Settings sections and
/// [QuickGuideDialog].
class ValueDropdownSettingRow<T> extends StatelessWidget {
  const ValueDropdownSettingRow({
    super.key,
    required this.leadingIcon,
    required this.title,
    required this.subtitleText,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
    this.dropdownKey,
    this.subtitleFontSize = 12,
  });

  final IconData leadingIcon;
  final String title;
  final String subtitleText;
  final T value;
  final List<T> options;
  final String Function(T option) labelOf;
  final ValueChanged<T> onChanged;
  final Key? dropdownKey;
  final double? subtitleFontSize;

  @override
  Widget build(BuildContext context) {
    return ResponsiveSettingRow(
      leadingIcon: leadingIcon,
      title: title,
      subtitle: Text(
        subtitleText,
        style: subtitleFontSize != null
            ? TextStyle(fontSize: subtitleFontSize)
            : null,
      ),
      controlBuilder: (isCompact) => CompactDropdownWrapper(
        isCompact: isCompact,
        child: DropdownButton<T>(
          key: dropdownKey,
          value: value,
          isExpanded: isCompact,
          alignment: isCompact
              ? AlignmentDirectional.centerStart
              : AlignmentDirectional.centerEnd,
          underline: const SizedBox.shrink(),
          selectedItemBuilder: (context) => buildDropdownSelectedItems(
            options.map(labelOf).toList(growable: false),
            isCompact: isCompact,
          ),
          items: options
              .map(
                (option) => DropdownMenuItem<T>(
                  value: option,
                  child: Text(
                    labelOf(option),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(growable: false),
          onChanged: (val) {
            if (val != null) {
              onChanged(val);
            }
          },
        ),
      ),
    );
  }
}

/// Shared QuickPeek media-type chip toggle row reused across Settings -> Files
/// and the Quick Guide Setup Wizard.
class QuickPeekMediaTypesSettingRow extends StatelessWidget {
  const QuickPeekMediaTypesSettingRow({
    super.key,
    required this.settings,
    required this.notifier,
    required this.l10n,
    this.photosChipKey,
    this.videosChipKey,
    this.mutedIcon = false,
  });

  final AppSettings settings;
  final SettingsNotifier notifier;
  final AppLocalizations l10n;
  final Key? photosChipKey;
  final Key? videosChipKey;
  final bool mutedIcon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.preview_outlined,
                color: mutedIcon ? cs.onSurfaceVariant : null,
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
                  key: photosChipKey,
                  avatar: const Icon(Icons.photo_outlined, size: 16),
                  label: Text(l10n.quickPeekTypePhotos),
                  selected: settings.photoQuickPeekEnabled,
                  onSelected: (selected) => notifier.toggleQuickPeekMediaType(
                    QuickPeekMediaType.photos,
                    selected,
                  ),
                ),
                FilterChip(
                  key: videosChipKey,
                  avatar: const Icon(Icons.movie_outlined, size: 16),
                  label: Text(l10n.quickPeekTypeVideos),
                  selected: settings.videoQuickPeekEnabled,
                  onSelected: (selected) => notifier.toggleQuickPeekMediaType(
                    QuickPeekMediaType.videos,
                    selected,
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

/// Shared default download folder picker row reused across Settings -> Storage
/// and the Quick Guide Setup Wizard.
class DefaultDownloadFolderSettingRow extends StatelessWidget {
  const DefaultDownloadFolderSettingRow({
    super.key,
    required this.settings,
    required this.notifier,
    required this.l10n,
    this.changeButtonKey,
  });

  final AppSettings settings;
  final SettingsNotifier notifier;
  final AppLocalizations l10n;
  final Key? changeButtonKey;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasCustom = settings.customDownloadPath != null &&
        settings.customDownloadPath!.isNotEmpty;
    return ResponsiveSettingRow(
      leadingIcon: Icons.folder_copy_outlined,
      title: l10n.defaultDownloadFolder,
      subtitle: Text(
        hasCustom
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
              onPressed: () => notifier.setCustomDownloadPath(null),
            ),
          FilledButton.tonalIcon(
            key: changeButtonKey,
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
    );
  }
}

/// Shared Time / Size segmented trigger selector for Preview Cache eviction.
class PreviewCacheModeSegmentedControl extends StatelessWidget {
  const PreviewCacheModeSegmentedControl({
    super.key,
    required this.mode,
    required this.onChanged,
    required this.l10n,
    this.segmentedKey,
  });

  final PreviewCacheEvictionMode mode;
  final ValueChanged<PreviewCacheEvictionMode> onChanged;
  final AppLocalizations l10n;
  final Key? segmentedKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<PreviewCacheEvictionMode>(
        key: segmentedKey,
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
        selected: {mode},
        onSelectionChanged: (selection) {
          if (selection.isNotEmpty) {
            onChanged(selection.first);
          }
        },
      ),
    );
  }
}

/// Shared App Lock controls (PIN toggle, optional Change PIN row, Biometrics
/// toggle, and Auto-Lock timeout dropdown) reused across Settings -> Security
/// and the Quick Guide Setup Wizard.
class AppLockControlsGroup extends ConsumerWidget {
  const AppLockControlsGroup({
    super.key,
    this.dense = false,
    this.showChangePin = true,
    this.showStatusSnackbars = true,
    this.boldTitle = false,
    this.highlightActiveLockIcon = false,
    this.appLockSwitchKey,
    this.biometricsSwitchKey,
    this.autoLockDropdownKey,
  });

  static const List<int> autoLockMinuteOptions = [0, 1, 5, 15, 30];

  final bool dense;
  final bool showChangePin;
  final bool showStatusSnackbars;
  final bool boldTitle;
  final bool highlightActiveLockIcon;
  final Key? appLockSwitchKey;
  final Key? biometricsSwitchKey;
  final Key? autoLockDropdownKey;

  static String autoLockLabel(int minutes, AppLocalizations l10n) {
    return switch (minutes) {
      0 => l10n.lockImmediately,
      1 => l10n.lockAfter1Minute,
      5 => l10n.lockAfter5Minutes,
      15 => l10n.lockAfter15Minutes,
      30 => l10n.lockAfter30Minutes,
      _ => l10n.lockAfter5Minutes,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final lockState = ref.watch(appLockProvider);
    final appLockService = ref.read(appLockServiceProvider);
    final l10n = AppLocalizations.of(context)!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          key: appLockSwitchKey,
          dense: dense,
          secondary: Icon(
            highlightActiveLockIcon && settings.appLockEnabled
                ? Icons.lock_rounded
                : Icons.lock_outline_rounded,
            color: highlightActiveLockIcon && settings.appLockEnabled
                ? Colors.green
                : null,
          ),
          title: Text(
            l10n.appLock,
            style: boldTitle
                ? const TextStyle(fontWeight: FontWeight.w600)
                : null,
          ),
          subtitle: Text(
            settings.appLockEnabled
                ? l10n.appLockActiveSubtitle
                : l10n.appLockSubtitle,
            maxLines: dense ? 2 : null,
            overflow: dense ? TextOverflow.ellipsis : null,
          ),
          value: settings.appLockEnabled,
          onChanged: (enabled) async {
            if (enabled) {
              final success = await showDialog<bool>(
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
              if (showStatusSnackbars && success == true && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.appLockEnabledSnackbar)),
                );
              }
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
                await ref.read(appLockProvider.notifier).refreshCapabilities();
                if (showStatusSnackbars && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.appLockDisabledSnackbar)),
                  );
                }
              }
            }
          },
        ),
        if (settings.appLockEnabled) ...[
          if (showChangePin) ...[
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
                  builder: (_) => PinSetupDialog(
                    mode: PinDialogMode.change,
                    onVerifyOldPin: appLockService.verifyPin,
                    onSaveNewPin: appLockService.savePin,
                  ),
                );
                if (showStatusSnackbars && success == true && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.pinChangedSnackbar)),
                  );
                }
              },
            ),
          ],
          const Divider(height: 1),
          SwitchListTile(
            key: biometricsSwitchKey,
            dense: dense,
            secondary: const Icon(Icons.fingerprint_rounded),
            title: Text(l10n.biometricAuth),
            subtitle: Text(
              lockState.canCheckBiometrics
                  ? l10n.biometricAuthSubtitle
                  : l10n.biometricNotAvailable,
              maxLines: dense ? 2 : null,
              overflow: dense ? TextOverflow.ellipsis : null,
            ),
            value: settings.useBiometrics && lockState.canCheckBiometrics,
            onChanged:
                lockState.canCheckBiometrics ? notifier.setUseBiometrics : null,
          ),
          const Divider(height: 1),
          ValueDropdownSettingRow<int>(
            dropdownKey: autoLockDropdownKey,
            leadingIcon: Icons.timer_outlined,
            title: l10n.autoLock,
            subtitleText: l10n.autoLockSubtitle,
            subtitleFontSize: dense ? 12 : null,
            value: settings.autoLockTimeoutMinutes,
            options: autoLockMinuteOptions,
            labelOf: (minutes) => autoLockLabel(minutes, l10n),
            onChanged: notifier.setAutoLockTimeoutMinutes,
          ),
        ],
      ],
    );
  }
}
