import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../../../providers/app_lock_provider.dart';
import '../../../../providers/cloud_accounts_provider.dart';
import '../../../../providers/favorites_provider.dart';
import '../../../../providers/file_explorer_provider.dart';
import '../../../../providers/search_provider.dart';
import '../../../../providers/settings_provider.dart';
import '../../../../services/app_lock_service.dart';
import '../../../../services/directory_cache_service.dart';
import '../../../../services/file_opener_service.dart';
import '../../../../services/local_cloud_doc_service.dart';
import '../../../../services/rclone_service.dart';
import '../../../../services/secure_config_service.dart';
import '../../../../services/thumbnail_service.dart';
import '../../../widgets/pin_setup_dialog.dart';
import '../settings_shared_widgets.dart';

/// Security, App Lock, encrypted storage, and cloud account management sub-screen content.
class SecuritySettingsSection extends ConsumerWidget {
  const SecuritySettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context)!;
    final lockState = ref.watch(appLockProvider);
    final appLockService = ref.read(appLockServiceProvider);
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
                    final success = await showDialog<bool>(
                      context: context,
                      barrierDismissible: false,
                      builder: (ctx) => PinSetupDialog(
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

                    if (success == true && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(l10n.appLockEnabledSnackbar),
                        ),
                      );
                    }
                  } else {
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
                      await ref
                          .read(appLockProvider.notifier)
                          .refreshCapabilities();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(l10n.appLockDisabledSnackbar),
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
                          content: Text(l10n.pinChangedSnackbar),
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
                      ? notifier.setUseBiometrics
                      : null,
                ),
                const Divider(height: 1),
                ResponsiveSettingRow(
                  leadingIcon: Icons.timer_outlined,
                  title: l10n.autoLock,
                  subtitle: Text(l10n.autoLockSubtitle),
                  controlBuilder: (isCompact) => CompactDropdownWrapper(
                    isCompact: isCompact,
                    child: DropdownButton<int>(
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
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(l10n.clearCredentialsDialogTitle),
                      content: Text(l10n.clearCredentialsDialogContent),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          child: Text(l10n.cancel),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.red,
                          ),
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
