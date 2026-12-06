import 'package:material_ui/material_ui.dart';

import '../../../../l10n/app_localizations.dart';
import 'sections/about_settings_section.dart';
import 'sections/appearance_settings_section.dart';
import 'sections/desktop_settings_section.dart';
import 'sections/files_settings_section.dart';
import 'sections/notifications_settings_section.dart';
import 'sections/security_settings_section.dart';
import 'sections/storage_settings_section.dart';
import 'settings_section.dart';

/// Builds the section widget for [section], shared by the desktop detail pane
/// and pushed mobile [SettingsSubScreen].
Widget buildSettingsSectionContent(SettingsSection section) {
  switch (section) {
    case SettingsSection.appearance:
      return const AppearanceSettingsSection();
    case SettingsSection.files:
      return const FilesSettingsSection();
    case SettingsSection.storage:
      return const StorageSettingsSection();
    case SettingsSection.notifications:
      return const NotificationsSettingsSection();
    case SettingsSection.desktop:
      return const DesktopSettingsSection();
    case SettingsSection.security:
      return const SecuritySettingsSection();
    case SettingsSection.about:
      return const AboutSettingsSection();
  }
}

/// Dedicated sub-screen pushed on narrow/mobile viewports when selecting a category.
class SettingsSubScreen extends StatelessWidget {
  const SettingsSubScreen({
    super.key,
    required this.section,
  });

  final SettingsSection section;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(settingsSectionTitle(section, l10n)),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            children: [
              buildSettingsSectionContent(section),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
