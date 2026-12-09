import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../models/settings_models.dart';
import '../../providers/app_lock_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/app_lock_service.dart';
import '../../services/notification_service.dart';
import '../screens/settings/settings_shared_widgets.dart';
import 'pin_setup_dialog.dart';
import 'unify_cloud_logo.dart';

/// Outcome returned when [QuickGuideDialog] closes.
enum QuickGuideAction {
  skipped,
  completed,
  connectCloud,
}

/// Interactive 4-page Setup Wizard & Quick Guide modal.
///
/// Allows new users (and returning users via Settings -> About) to configure
/// Language, Appearance, Explorer/Workspace options, and Notifications/App Lock
/// live while learning UnifyCloud's core capabilities.
class QuickGuideDialog extends ConsumerStatefulWidget {
  const QuickGuideDialog({
    super.key,
    this.showConnectCloudAction = false,
  });

  final bool showConnectCloudAction;

  static Future<QuickGuideAction?> show(
    BuildContext context, {
    bool showConnectCloudAction = false,
  }) {
    return showDialog<QuickGuideAction>(
      context: context,
      builder: (_) => QuickGuideDialog(
        showConnectCloudAction: showConnectCloudAction,
      ),
    );
  }

  @override
  ConsumerState<QuickGuideDialog> createState() => _QuickGuideDialogState();
}

class _QuickGuideDialogState extends ConsumerState<QuickGuideDialog> {
  static const int _pageCount = 4;

  final PageController _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    if (index < 0 || index >= _pageCount) return;
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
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

  Widget _buildPage1Welcome(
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
          const SizedBox(height: 18),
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
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.green.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Colors.green.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.verified_user_outlined, color: Colors.green),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.quickGuidePrivacyBadge,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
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

  Widget _buildPage2Appearance(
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
            visual: Icon(Icons.palette_outlined, color: cs.primary, size: 26),
            tint: cs.primary,
            title: l10n.quickGuidePage2Title,
            body: l10n.quickGuidePage2Body,
          ),
          const SizedBox(height: 16),
          ThemeModeSegmentedControl(
            themeMode: settings.themeMode,
            onChanged: notifier.setThemeMode,
            l10n: l10n,
          ),
          const SizedBox(height: 14),
          ThemePresetGrid(
            selectedPreset: settings.themePreset,
            onSelected: notifier.setThemePreset,
            l10n: l10n,
            keyPrefix: 'quick_guide_theme_preset_',
          ),
        ],
      ),
    );
  }

  Widget _buildPage3Workspace(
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
            title: l10n.quickGuidePage3Title,
            body: l10n.quickGuidePage3Body,
          ),
          const SizedBox(height: 14),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey('quick_guide_dual_pane_switch'),
                  dense: true,
                  secondary: const Icon(Icons.splitscreen),
                  title: Text(l10n.dualPaneMode),
                  subtitle: Text(
                    l10n.dualPaneModeSubtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.dualPaneEnabled,
                  onChanged: notifier.setDualPaneEnabled,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey('quick_guide_hidden_files_switch'),
                  dense: true,
                  secondary: const Icon(Icons.visibility_outlined),
                  title: Text(l10n.showHiddenFiles),
                  subtitle: Text(
                    l10n.showHiddenFilesSubtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.showHiddenFiles,
                  onChanged: notifier.setShowHiddenFiles,
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.touch_app_outlined,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          l10n.longPressActionTitle,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<LongPressAction>(
                        key: const ValueKey('quick_guide_long_press_dropdown'),
                        value: settings.longPressAction,
                        underline: const SizedBox.shrink(),
                        isDense: true,
                        items: LongPressAction.values
                            .map(
                              (action) => DropdownMenuItem<LongPressAction>(
                                value: action,
                                child: Text(longPressActionLabel(action, l10n)),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            notifier.setLongPressAction(val);
                          }
                        },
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

  Widget _buildPage4SecurityAndSync(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final cs = Theme.of(context).colorScheme;
    final appLockService = ref.read(appLockServiceProvider);
    final notificationsOn =
        settings.transferNotificationsEnabled || settings.syncNotificationsEnabled;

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
            title: l10n.quickGuidePage4Title,
            body: l10n.quickGuidePage4Body,
          ),
          const SizedBox(height: 14),
          _FeatureHighlightTile(
            icon: Icons.enhanced_encryption_outlined,
            color: const Color(0xFF00BFA5),
            text: l10n.quickGuideVaultHighlight,
          ),
          const SizedBox(height: 8),
          _FeatureHighlightTile(
            icon: Icons.sync_rounded,
            color: cs.primary,
            text: l10n.quickGuideSyncHighlight,
          ),
          const SizedBox(height: 14),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey('quick_guide_notifications_switch'),
                  dense: true,
                  secondary: const Icon(Icons.notifications_outlined),
                  title: Text(l10n.notificationsTitle),
                  subtitle: Text(
                    l10n.settingsNotificationsCategorySubtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: notificationsOn,
                  onChanged: (enabled) async {
                    await notifier.setTransferNotificationsEnabled(enabled);
                    await notifier.setSyncNotificationsEnabled(enabled);
                    if (enabled) {
                      await ref
                          .read(appNotificationServiceProvider)
                          .requestPermissionsIfNeeded();
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  key: const ValueKey('quick_guide_app_lock_tile'),
                  dense: true,
                  leading: Icon(
                    settings.appLockEnabled
                        ? Icons.lock_rounded
                        : Icons.lock_outline_rounded,
                    color: settings.appLockEnabled ? Colors.green : null,
                  ),
                  title: Text(
                    settings.appLockEnabled
                        ? l10n.quickGuideAppLockConfigured
                        : l10n.quickGuideSetupAppLock,
                  ),
                  trailing: settings.appLockEnabled
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: Colors.green,
                          size: 20,
                        )
                      : const Icon(Icons.chevron_right),
                  onTap: settings.appLockEnabled
                      ? null
                      : () async {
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
                        },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final isLastPage = _currentPage == _pageCount - 1;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(QuickGuideAction.skipped),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _goToPage(_currentPage + 1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _goToPage(_currentPage - 1),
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
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 580),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Top bar: step indicator + Skip
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                  child: Row(
                    children: [
                      Text(
                        '${_currentPage + 1} / $_pageCount',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        key: const ValueKey('quick_guide_skip_button'),
                        onPressed: () =>
                            Navigator.of(context).pop(QuickGuideAction.skipped),
                        child: Text(l10n.quickGuideSkip),
                      ),
                    ],
                  ),
                ),

                // Interactive pages
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (index) =>
                        setState(() => _currentPage = index),
                    children: [
                      _buildPage1Welcome(context, settings, notifier, l10n),
                      _buildPage2Appearance(context, settings, notifier, l10n),
                      _buildPage3Workspace(context, settings, notifier, l10n),
                      _buildPage4SecurityAndSync(
                        context,
                        settings,
                        notifier,
                        l10n,
                      ),
                    ],
                  ),
                ),

                // Page indicator dots
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(_pageCount, (index) {
                      final active = index == _currentPage;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: active ? 20 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: active ? cs.primary : cs.outlineVariant,
                          borderRadius: BorderRadius.circular(4),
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
                      if (_currentPage > 0)
                        TextButton(
                          key: const ValueKey('quick_guide_back_button'),
                          onPressed: () => _goToPage(_currentPage - 1),
                          child: Text(l10n.quickGuideBack),
                        ),
                      const Spacer(),
                      if (!isLastPage)
                        FilledButton(
                          key: const ValueKey('quick_guide_next_button'),
                          onPressed: () => _goToPage(_currentPage + 1),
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
