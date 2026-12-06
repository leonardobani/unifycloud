import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../../../models/settings_models.dart';
import '../../../../providers/settings_provider.dart';
import '../../../theme/app_theme.dart';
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
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    segments: [
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.system,
                        icon: const Icon(Icons.brightness_auto_outlined),
                        label: Text(l10n.themeSystem),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.light,
                        icon: const Icon(Icons.light_mode_outlined),
                        label: Text(l10n.themeLight),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.dark,
                        icon: const Icon(Icons.dark_mode_outlined),
                        label: Text(l10n.themeDark),
                      ),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (newSelection) {
                      if (newSelection.isNotEmpty) {
                        notifier.setThemeMode(newSelection.first);
                      }
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.themeStyleSubtitle,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                _ThemePresetGrid(
                  settings: settings,
                  notifier: notifier,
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
                _LanguageSelector(
                  settings: settings,
                  notifier: notifier,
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

class _ThemePresetGrid extends StatelessWidget {
  const _ThemePresetGrid({
    required this.settings,
    required this.notifier,
    required this.l10n,
  });

  final AppSettings settings;
  final SettingsNotifier notifier;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 300 ? 2 : 1;
        const spacing = 10.0;
        final itemWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: AppThemePreset.values.map((preset) {
            final isSelected = settings.themePreset == preset;
            final swatches = AppTheme.previewSwatches(preset, theme.brightness);
            final title = themePresetTitle(preset, l10n);
            final desc = themePresetDesc(preset, l10n);

            return SizedBox(
              width: itemWidth,
              child: InkWell(
                key: ValueKey('theme_preset_${preset.name}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => notifier.setThemePreset(preset),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? colorScheme.primaryContainer.withValues(alpha: 0.45)
                        : colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? colorScheme.primary
                          : colorScheme.outlineVariant,
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (preset == AppThemePreset.dynamic)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.smartphone_outlined,
                                size: 15,
                                color: colorScheme.primary,
                              ),
                            ),
                          for (var i = 0; i < swatches.length; i++) ...[
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: swatches[i],
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colorScheme.outlineVariant,
                                  width: 0.8,
                                ),
                              ),
                            ),
                            if (i < swatches.length - 1)
                              const SizedBox(width: 4),
                          ],
                          const Spacer(),
                          if (isSelected)
                            Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        desc,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

class _LanguageSelector extends StatelessWidget {
  const _LanguageSelector({
    required this.settings,
    required this.notifier,
    required this.l10n,
  });

  final AppSettings settings;
  final SettingsNotifier notifier;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    const supported = AppLocalizations.supportedLocales;
    if (supported.length <= 2) {
      return SizedBox(
        width: double.infinity,
        child: SegmentedButton<String>(
          segments: [
            ...supported.map(
              (loc) => ButtonSegment<String>(
                value: loc.languageCode,
                icon: Icon(
                  loc.languageCode == 'en' ? Icons.language : Icons.translate,
                ),
                label: Text(getLanguageDisplayName(loc.languageCode, l10n)),
              ),
            ),
            ButtonSegment<String>(
              value: 'system',
              icon: const Icon(Icons.auto_mode_outlined),
              label: Text(l10n.langSystem),
            ),
          ],
          selected: {
            if (supported.any((l) => l.languageCode == settings.language) ||
                settings.language == 'system')
              settings.language
            else
              'system',
          },
          onSelectionChanged: (newSelection) {
            if (newSelection.isNotEmpty) {
              notifier.setLanguage(newSelection.first);
            }
          },
        ),
      );
    }

    final availableOptions = <String>[
      'system',
      ...supported.map((l) => l.languageCode),
    ];
    final currentSelected = availableOptions.contains(settings.language)
        ? settings.language
        : 'system';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.language_outlined, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const ValueKey('settings_language_dropdown'),
                value: currentSelected,
                isExpanded: true,
                items: availableOptions.map((code) {
                  return DropdownMenuItem<String>(
                    value: code,
                    child: Row(
                      children: [
                        Icon(
                          code == 'system'
                              ? Icons.auto_mode_outlined
                              : Icons.translate,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(getLanguageDisplayName(code, l10n)),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (newVal) {
                  if (newVal != null) {
                    notifier.setLanguage(newVal);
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
