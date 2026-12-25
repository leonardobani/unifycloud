import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../../../providers/settings_provider.dart';
import '../../../../services/desktop_autostart_service.dart';

/// Desktop system integration, autostart, and system tray sub-screen content.
class DesktopSettingsSection extends ConsumerWidget {
  const DesktopSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context)!;
    final autostartService = ref.watch(desktopAutostartServiceProvider);

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              l10n.desktopAndSystemSubtitle,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const Divider(height: 16),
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
          SwitchListTile(
            secondary: const Icon(Icons.vertical_align_bottom_rounded),
            title: Text(
              l10n.minimizeToTray,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(l10n.minimizeToTraySubtitle),
            value: settings.minimizeToTray,
            onChanged: notifier.setMinimizeToTray,
          ),
          const Divider(height: 1),
          SwitchListTile(
            key: const ValueKey('settings_custom_titlebar_switch'),
            secondary: const Icon(Icons.web_asset_outlined),
            title: Text(
              l10n.customTitleBar,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(l10n.customTitleBarSubtitle),
            value: settings.useCustomTitleBar,
            onChanged: notifier.setUseCustomTitleBar,
          ),
        ],
      ),
    );
  }
}
