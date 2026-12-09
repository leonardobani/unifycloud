import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../../../providers/settings_provider.dart';
import '../settings_shared_widgets.dart';

/// Appearance, Theme Mode, Color Preset, and Language settings sub-screen content.
class AppearanceSettingsSection extends ConsumerWidget {
  const AppearanceSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingsSectionHeader(
                  icon: Icon(Icons.palette_outlined, color: cs.primary),
                  title: l10n.settingsThemeCardTitle,
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.chooseVisualThemeSubtitle,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                ThemeModeSegmentedControl(
                  themeMode: settings.themeMode,
                  onChanged: notifier.setThemeMode,
                  l10n: l10n,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.themeStyleSubtitle,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                ThemePresetGrid(
                  selectedPreset: settings.themePreset,
                  onSelected: notifier.setThemePreset,
                  l10n: l10n,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingsSectionHeader(
                  icon: Icon(Icons.language_outlined, color: cs.primary),
                  title: l10n.language,
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.languageSubtitle,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                LanguageSelector(
                  languageCode: settings.language,
                  onChanged: notifier.setLanguage,
                  l10n: l10n,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
