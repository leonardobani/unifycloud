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
          SwitchListTile(
            key: const ValueKey('settings_managed_trash_switch'),
            title: Text(l10n.managedTrashTitle),
            subtitle: Text(l10n.managedTrashSubtitle),
            secondary: const Icon(Icons.restore_from_trash_outlined),
            value: settings.managedTrashEnabled,
            onChanged: (enabled) async {
              await notifier.setManagedTrashEnabled(enabled);
              try {
                await ref.read(cloudAccountsProvider.notifier).loadRemotes();
              } catch (_) {}
            },
          ),
          const Divider(height: 1),
          ValueDropdownSettingRow<NativeWebAppMode>(
            dropdownKey: const ValueKey('settings_native_web_app_mode_dropdown'),
            leadingIcon: Icons.open_in_browser_outlined,
            title: l10n.openInNativeWebAppsTitle,
            subtitleText: nativeWebAppModeDesc(settings.nativeWebAppMode, l10n),
            value: settings.nativeWebAppMode,
            options: NativeWebAppMode.values,
            labelOf: (mode) => nativeWebAppModeLabel(mode, l10n),
            onChanged: notifier.setNativeWebAppMode,
          ),
          const Divider(height: 1),
          QuickPeekMediaTypesSettingRow(
            key: const ValueKey('settings_quick_peek_types_row'),
            settings: settings,
            notifier: notifier,
            l10n: l10n,
            photosChipKey: const ValueKey('settings_quick_peek_chip_photos'),
            videosChipKey: const ValueKey('settings_quick_peek_chip_videos'),
          ),
          if (settings.photoQuickPeekEnabled) ...[
            const Divider(height: 1),
            ValueDropdownSettingRow<QuickPeekQualityMode>(
              dropdownKey: const ValueKey('settings_quick_peek_quality_dropdown'),
              leadingIcon: Icons.high_quality_outlined,
              title: l10n.quickPeekQualityTitle,
              subtitleText: l10n.quickPeekQualityDesc,
              value: settings.quickPeekQualityMode,
              options: QuickPeekQualityMode.values,
              labelOf: (mode) => quickPeekQualityLabel(mode, l10n),
              onChanged: notifier.setQuickPeekQualityMode,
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
          DualPaneModeSettingRow(
            mode: settings.dualPaneMode,
            onChanged: notifier.setDualPaneMode,
            l10n: l10n,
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
          ValueDropdownSettingRow<LongPressAction>(
            dropdownKey: const ValueKey('settings_long_press_dropdown'),
            leadingIcon: Icons.touch_app_outlined,
            title: l10n.longPressActionTitle,
            subtitleText: longPressActionDesc(settings.longPressAction, l10n),
            value: settings.longPressAction,
            options: LongPressAction.values,
            labelOf: (action) => longPressActionLabel(action, l10n),
            onChanged: notifier.setLongPressAction,
          ),
        ],
      ),
    );
  }
}
