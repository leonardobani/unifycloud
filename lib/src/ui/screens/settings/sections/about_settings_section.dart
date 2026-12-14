import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../../../utils/app_build_info.dart';
import '../../../widgets/donate_dialog.dart';
import '../../../widgets/feedback_dialog.dart';
import '../../../widgets/quick_guide_dialog.dart';
import '../../../widgets/unify_cloud_logo.dart';
import '../settings_shared_widgets.dart';

/// App, technology information, project links, and minimalistic Liberapay support view.
class AboutSettingsSection extends StatelessWidget {
  const AboutSettingsSection({super.key});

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
        onPressed: () => openExternalUrl(context, l10n, url),
      );
    }
    return OutlinedButton.icon(
      style: style,
      icon: Icon(icon, size: 18),
      label: Text(label),
      onPressed: () => openExternalUrl(context, l10n, url),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: ListTile(
            key: const ValueKey('settings_open_quick_guide_tile'),
            leading: Icon(
              Icons.auto_stories_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: Text(l10n.quickGuideTitle),
            subtitle: Text(l10n.quickGuideSettingsSubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => QuickGuideDialog.show(context),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SettingsSectionHeader(
                  icon: UnifyCloudLogo(size: 32),
                  title: 'UnifyCloud',
                ),
                const SizedBox(height: 12),
                Text(
                  AppBuildInfo.formatVersionWithBuildMethod(l10n.appVersion),
                  key: const ValueKey('about_app_version_text'),
                ),
                const SizedBox(height: 4),
                Text(l10n.developerInfo),
                const SizedBox(height: 4),
                Text(l10n.engineInfo),
                const SizedBox(height: 4),
                Text(l10n.frameworkInfo),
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
                      url: settingsWebsiteUrl,
                    ),
                    _buildAboutLinkButton(
                      context: context,
                      l10n: l10n,
                      icon: Icons.menu_book_rounded,
                      label: l10n.wikiLink,
                      url: settingsWikiUrl,
                    ),
                    _buildAboutLinkButton(
                      context: context,
                      l10n: l10n,
                      icon: Icons.code_rounded,
                      label: l10n.viewSourceOnGitLab,
                      url: settingsGitlabRepoUrl,
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('about_feedback_button'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.mail_outline_rounded, size: 18),
                      label: Text(l10n.feedbackButton),
                      onPressed: () => FeedbackDialog.show(context),
                    ),
                    FilledButton.tonalIcon(
                      key: const ValueKey('about_donate_button'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.favorite_rounded, size: 18),
                      label: Text(l10n.donateButton),
                      onPressed: () => DonateDialog.show(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
