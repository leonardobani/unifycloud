import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../models/settings_models.dart';
import '../../../providers/settings_provider.dart';
import '../../../utils/url_utils.dart';

const String settingsGitlabRepoUrl =
    'https://gitlab.com/leonardobani/unifycloud';
const String settingsWikiUrl =
    'https://gitlab.com/leonardobani/unifycloud/-/wikis/home';
const String settingsWebsiteUrl =
    'https://unifycloud.leonardobani.dev/index.html';
const String settingsLiberapayUrl = 'https://liberapay.com/leonardobani/';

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
