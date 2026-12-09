import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../../../models/cloud_models.dart';
import '../../../../models/device_mount.dart';
import '../../../../models/settings_models.dart';
import '../../../../providers/cloud_accounts_provider.dart';
import '../../../../providers/device_mounts_provider.dart';
import '../../../../providers/settings_provider.dart';
import '../settings_shared_widgets.dart';

/// File explorer browsing, layout, shortcuts, and gesture settings sub-screen content.
class FilesSettingsSection extends ConsumerWidget {
  const FilesSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context)!;

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            title: Text(l10n.showHiddenFiles),
            subtitle: Text(l10n.showHiddenFilesSubtitle),
            secondary: const Icon(Icons.visibility_outlined),
            value: settings.showHiddenFiles,
            onChanged: notifier.setShowHiddenFiles,
          ),
          const Divider(height: 1),
          SwitchListTile(
            key: const ValueKey('settings_show_all_mounts_switch'),
            title: Text(l10n.showAllDeviceMountsTitle),
            subtitle: Text(l10n.showAllDeviceMountsSubtitle),
            secondary: const Icon(Icons.storage_outlined),
            value: settings.showAllDeviceMounts,
            onChanged: notifier.setShowAllDeviceMounts,
          ),
          const Divider(height: 1),
          SwitchListTile(
            title: Text(l10n.confirmBeforeDelete),
            subtitle: Text(l10n.confirmBeforeDeleteSubtitle),
            secondary: const Icon(Icons.delete_sweep_outlined),
            value: settings.confirmDelete,
            onChanged: notifier.setConfirmDelete,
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
                key: const ValueKey('settings_native_web_app_mode_dropdown'),
                value: settings.nativeWebAppMode,
                isExpanded: isCompact,
                alignment: isCompact
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                underline: const SizedBox.shrink(),
                selectedItemBuilder: (context) => buildDropdownSelectedItems(
                  NativeWebAppMode.values
                      .map((mode) => nativeWebAppModeLabel(mode, l10n))
                      .toList(),
                  isCompact: isCompact,
                ),
                items: NativeWebAppMode.values.map((mode) {
                  return DropdownMenuItem<NativeWebAppMode>(
                    value: mode,
                    child: Text(
                      nativeWebAppModeLabel(mode, l10n),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    notifier.setNativeWebAppMode(val);
                  }
                },
              ),
            ),
          ),
          const Divider(height: 1),
          SwitchListTile(
            key: const ValueKey('settings_photo_quick_peek_switch'),
            title: Text(l10n.photoQuickPeekTitle),
            subtitle: Text(l10n.photoQuickPeekDesc),
            secondary: const Icon(Icons.photo_library_outlined),
            value: settings.photoQuickPeekEnabled,
            onChanged: notifier.setPhotoQuickPeekEnabled,
          ),
          if (settings.photoQuickPeekEnabled) ...[
            const Divider(height: 1),
            ResponsiveSettingRow(
              leadingIcon: Icons.high_quality_outlined,
              title: l10n.quickPeekQualityTitle,
              subtitle: Text(
                l10n.quickPeekQualityDesc,
                style: const TextStyle(fontSize: 12),
              ),
              controlBuilder: (isCompact) => CompactDropdownWrapper(
                isCompact: isCompact,
                child: DropdownButton<QuickPeekQualityMode>(
                  key: const ValueKey('settings_quick_peek_quality_dropdown'),
                  value: settings.quickPeekQualityMode,
                  isExpanded: isCompact,
                  alignment: isCompact
                      ? AlignmentDirectional.centerStart
                      : AlignmentDirectional.centerEnd,
                  underline: const SizedBox.shrink(),
                  selectedItemBuilder: (context) => buildDropdownSelectedItems(
                    QuickPeekQualityMode.values
                        .map((mode) => quickPeekQualityLabel(mode, l10n))
                        .toList(),
                    isCompact: isCompact,
                  ),
                  items: QuickPeekQualityMode.values.map((mode) {
                    return DropdownMenuItem<QuickPeekQualityMode>(
                      value: mode,
                      child: Text(
                        quickPeekQualityLabel(mode, l10n),
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      notifier.setQuickPeekQualityMode(val);
                    }
                  },
                ),
              ),
            ),
          ],
          const Divider(height: 1),
          ListTile(
            key: const ValueKey('settings_default_search_scope_tile'),
            leading: const Icon(Icons.manage_search_outlined),
            title: Text(l10n.defaultSearchScopeTitle),
            subtitle: Text(defaultSearchScopeSummary(settings, l10n)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              var remotes = const <CloudRemote>[];
              var mounts = const <DeviceMount>[];
              try {
                remotes = ref.read(cloudAccountsProvider).remotes;
              } catch (_) {}
              try {
                mounts = ref.read(deviceMountsProvider).mounts;
              } catch (_) {}
              showDefaultSearchScopeDialog(
                context,
                settings: settings,
                notifier: notifier,
                remotes: remotes,
                mounts: mounts,
                l10n: l10n,
              );
            },
          ),
          const Divider(height: 1),
          SwitchListTile(
            title: Text(l10n.dualPaneMode),
            subtitle: Text(l10n.dualPaneModeSubtitle),
            secondary: const Icon(Icons.splitscreen),
            value: settings.dualPaneEnabled,
            onChanged: notifier.setDualPaneEnabled,
          ),
          const Divider(height: 1),
          ListTile(
            key: const ValueKey('settings_sidebar_shortcuts_tile'),
            leading: const Icon(Icons.dashboard_customize_outlined),
            title: Text(l10n.showSidebarShortcuts),
            subtitle: Text(
              sidebarShortcutsSummary(settings.sidebarShortcuts, l10n),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showSidebarShortcutsDialog(
              context,
              settings,
              notifier,
              l10n,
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
                key: const ValueKey('settings_long_press_dropdown'),
                value: settings.longPressAction,
                isExpanded: isCompact,
                alignment: isCompact
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                underline: const SizedBox.shrink(),
                selectedItemBuilder: (context) => buildDropdownSelectedItems(
                  LongPressAction.values
                      .map((action) => longPressActionLabel(action, l10n))
                      .toList(),
                  isCompact: isCompact,
                ),
                items: LongPressAction.values.map((action) {
                  return DropdownMenuItem<LongPressAction>(
                    value: action,
                    child: Text(
                      longPressActionLabel(action, l10n),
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
        ],
      ),
    );
  }
}
