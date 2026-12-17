import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../../../providers/cloud_accounts_provider.dart';
import '../../../../providers/favorites_provider.dart';
import '../../../../providers/file_explorer_provider.dart';
import '../../../../providers/search_provider.dart';
import '../../../../providers/settings_provider.dart';
import '../../../../services/cloud_link_service.dart';
import '../../../../services/directory_cache_service.dart';
import '../../../../services/file_opener_service.dart';
import '../../../../services/local_cloud_doc_service.dart';
import '../../../../services/rclone_service.dart';
import '../../../../services/secure_config_service.dart';
import '../../../../services/thumbnail_service.dart';
import '../../../widgets/app_dialogs.dart';
import '../settings_shared_widgets.dart';

/// Security, App Lock, encrypted storage, and cloud account management sub-screen content.
class SecuritySettingsSection extends ConsumerWidget {
  const SecuritySettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  l10n.securityArchitectureDescription,
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
              ),
              const Divider(height: 16),
              const AppLockControlsGroup(boldTitle: true),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: SettingsSectionHeader(
                  icon: Icon(Icons.cloud_done_outlined, color: cs.primary),
                  title: l10n.settingsSecurityAccountsCardTitle,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.sync_outlined),
                title: Text(l10n.syncCloudAccounts),
                subtitle: Text(l10n.syncCloudAccountsSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  ref.read(cloudAccountsProvider.notifier).loadRemotes();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(l10n.syncCloudAccountsSuccess),
                    ),
                  );
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading:
                    const Icon(Icons.delete_forever_outlined, color: Colors.red),
                title: Text(
                  l10n.clearAllCredentials,
                  style: const TextStyle(color: Colors.red),
                ),
                subtitle: Text(l10n.clearAllCredentialsSubtitle),
                onTap: () async {
                  final confirm = await DestructiveConfirmDialog.show(
                    context,
                    title: l10n.clearCredentialsDialogTitle,
                    message: l10n.clearCredentialsDialogContent,
                    confirmLabel: l10n.delete,
                  );

                  if (confirm) {
                    await ref.read(secureConfigServiceProvider).clearConfig();
                    final rclone = ref.read(rcloneServiceProvider);
                    await rclone.loadConfigInMemory('');
                    try {
                      await rclone.stopAllMediaStreams();
                    } catch (_) {}
                    ref.read(pendingCloudLinkProvider.notifier).clear();
                    ref.read(directoryCacheServiceProvider).clearAll();
                    await ref.read(favoritesProvider.notifier).clearAll();
                    await ref.read(searchProvider.notifier).clearSearch();
                    ref.read(fileExplorerProvider.notifier).reset();
                    ref.read(secondaryFileExplorerProvider.notifier).reset();
                    await ref.read(fileOpenerServiceProvider).clearAllPreviews();
                    ref.read(thumbnailServiceProvider).clearMemoryCache();
                    PaintingBinding.instance.imageCache.clear();
                    PaintingBinding.instance.imageCache.clearLiveImages();
                    await ref
                        .read(settingsProvider.notifier)
                        .clearSearchDriveOverrides();
                    await ref
                        .read(localCloudDocRegistryProvider.notifier)
                        .clearAll();
                    await ref.read(cloudAccountsProvider.notifier).loadRemotes();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(l10n.clearCredentialsSuccess),
                        ),
                      );
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
