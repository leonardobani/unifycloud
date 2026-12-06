import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../../../providers/settings_provider.dart';
import '../../../../services/notification_service.dart';

/// Notification and error alert preferences sub-screen content.
class NotificationsSettingsSection extends ConsumerWidget {
  const NotificationsSettingsSection({super.key});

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
}
