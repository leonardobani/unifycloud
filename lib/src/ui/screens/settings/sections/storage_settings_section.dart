import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../../../models/settings_models.dart';
import '../../../../providers/settings_provider.dart';
import '../../../../services/file_opener_service.dart';
import '../../../../services/thumbnail_service.dart';
import '../settings_shared_widgets.dart';

/// Storage, download folder, subfolder prefetching, and preview cache policy settings.
class StorageSettingsSection extends ConsumerWidget {
  const StorageSettingsSection({super.key});

  static const List<int> _previewAgeHourPresets = [1, 6, 24, 72, 168, 720];
  static const List<int> _previewSizeMbPresets = [
    50,
    100,
    250,
    500,
    1024,
    2048,
  ];
  static const int _customPreviewLimitSentinel = -1;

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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: SettingsSectionHeader(
                  icon: Icon(Icons.downloading_outlined, color: cs.primary),
                  title: l10n.settingsStorageDownloadsCardTitle,
                ),
              ),
              DefaultDownloadFolderSettingRow(
                settings: settings,
                notifier: notifier,
                l10n: l10n,
              ),
              const Divider(height: 1),
              ValueDropdownSettingRow<NavigationPrefetchMode>(
                dropdownKey:
                    const ValueKey('settings_navigation_prefetch_dropdown'),
                leadingIcon: Icons.bolt_outlined,
                title: l10n.navigationPrefetchTitle,
                subtitleText:
                    prefetchModeDesc(settings.navigationPrefetchMode, l10n),
                value: settings.navigationPrefetchMode,
                options: NavigationPrefetchMode.values,
                labelOf: (mode) => prefetchModeLabel(mode, l10n),
                onChanged: notifier.setNavigationPrefetchMode,
              ),
              const Divider(height: 1),
              ValueDropdownSettingRow<ThumbnailMode>(
                dropdownKey: const ValueKey('settings_thumbnails_dropdown'),
                leadingIcon: Icons.photo_library_outlined,
                title: l10n.fileThumbnailsTitle,
                subtitleText: thumbnailModeDesc(settings.thumbnailMode, l10n),
                value: settings.thumbnailMode,
                options: ThumbnailMode.values,
                labelOf: (mode) => thumbnailModeLabel(mode, l10n),
                onChanged: notifier.setThumbnailMode,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildPreviewCacheCard(context, ref, settings, notifier, l10n),
      ],
    );
  }

  Widget _buildPreviewCacheCard(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
    SettingsNotifier notifier,
    AppLocalizations l10n,
  ) {
    final isTimeMode =
        settings.previewCacheEvictionMode == PreviewCacheEvictionMode.time;

    final ageOptions = <int>[
      ..._previewAgeHourPresets,
      if (!_previewAgeHourPresets.contains(settings.previewCacheMaxAgeHours))
        settings.previewCacheMaxAgeHours,
    ]..sort();

    final sizeOptions = <int>[
      ..._previewSizeMbPresets,
      if (!_previewSizeMbPresets.contains(settings.previewCacheMaxSizeMb))
        settings.previewCacheMaxSizeMb,
    ]..sort();

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.cached_rounded,
                      size: 22,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        l10n.previewCacheTitle,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      key: const ValueKey('settings_clear_preview_cache_button'),
                      icon: const Icon(
                        Icons.cleaning_services_outlined,
                        size: 16,
                      ),
                      label: Text(l10n.previewCacheClearButton),
                      onPressed: () async {
                        await ref
                            .read(fileOpenerServiceProvider)
                            .clearRegularPreviews();
                        ref.read(thumbnailServiceProvider).clearMemoryCache();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(l10n.previewCacheClearedFeedback),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.previewCacheSubtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                PreviewCacheModeSegmentedControl(
                  segmentedKey:
                      const ValueKey('settings_preview_cache_mode_segmented'),
                  mode: settings.previewCacheEvictionMode,
                  onChanged: notifier.setPreviewCacheEvictionMode,
                  l10n: l10n,
                ),
              ],
            ),
          ),
          if (isTimeMode)
            ResponsiveSettingRow(
              leadingIcon: Icons.timer_outlined,
              title: l10n.previewCacheMaxAgeTitle,
              subtitle: Text(
                l10n.previewCacheMaxAgeSubtitle,
                style: const TextStyle(fontSize: 12),
              ),
              controlBuilder: (isCompact) => CompactDropdownWrapper(
                isCompact: isCompact,
                child: DropdownButton<int>(
                  key: const ValueKey('settings_preview_cache_age_dropdown'),
                  value: settings.previewCacheMaxAgeHours,
                  isExpanded: isCompact,
                  alignment: isCompact
                      ? AlignmentDirectional.centerStart
                      : AlignmentDirectional.centerEnd,
                  underline: const SizedBox.shrink(),
                  selectedItemBuilder: (context) => buildDropdownSelectedItems(
                    [
                      ...ageOptions.map((h) => formatPreviewAgeLabel(h, l10n)),
                      l10n.previewCacheCustomOption,
                    ],
                    isCompact: isCompact,
                  ),
                  items: [
                    ...ageOptions.map(
                      (h) => DropdownMenuItem<int>(
                        value: h,
                        child: Text(
                          formatPreviewAgeLabel(h, l10n),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DropdownMenuItem<int>(
                      value: _customPreviewLimitSentinel,
                      child: Text(
                        l10n.previewCacheCustomOption,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    if (val == _customPreviewLimitSentinel) {
                      final custom = await showDialog<int>(
                        context: context,
                        builder: (ctx) => CustomNumericLimitDialog(
                          title: l10n.previewCacheCustomAgeDialogTitle,
                          labelText: l10n.previewCacheCustomAgeHint,
                          errorText: l10n.previewCacheCustomAgeError,
                          initialValue: settings.previewCacheMaxAgeHours,
                          minValue: AppSettings.minPreviewCacheAgeHours,
                          maxValue: AppSettings.maxPreviewCacheAgeHours,
                        ),
                      );
                      if (custom != null) {
                        await notifier.setPreviewCacheMaxAgeHours(custom);
                      }
                    } else {
                      await notifier.setPreviewCacheMaxAgeHours(val);
                    }
                  },
                ),
              ),
            )
          else
            ResponsiveSettingRow(
              leadingIcon: Icons.sd_storage_outlined,
              title: l10n.previewCacheMaxSizeTitle,
              subtitle: Text(
                l10n.previewCacheMaxSizeSubtitle,
                style: const TextStyle(fontSize: 12),
              ),
              controlBuilder: (isCompact) => CompactDropdownWrapper(
                isCompact: isCompact,
                child: DropdownButton<int>(
                  key: const ValueKey('settings_preview_cache_size_dropdown'),
                  value: settings.previewCacheMaxSizeMb,
                  isExpanded: isCompact,
                  alignment: isCompact
                      ? AlignmentDirectional.centerStart
                      : AlignmentDirectional.centerEnd,
                  underline: const SizedBox.shrink(),
                  selectedItemBuilder: (context) => buildDropdownSelectedItems(
                    [
                      ...sizeOptions
                          .map((mb) => formatPreviewSizeLabel(mb, l10n)),
                      l10n.previewCacheCustomOption,
                    ],
                    isCompact: isCompact,
                  ),
                  items: [
                    ...sizeOptions.map(
                      (mb) => DropdownMenuItem<int>(
                        value: mb,
                        child: Text(
                          formatPreviewSizeLabel(mb, l10n),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DropdownMenuItem<int>(
                      value: _customPreviewLimitSentinel,
                      child: Text(
                        l10n.previewCacheCustomOption,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    if (val == _customPreviewLimitSentinel) {
                      final custom = await showDialog<int>(
                        context: context,
                        builder: (ctx) => CustomNumericLimitDialog(
                          title: l10n.previewCacheCustomSizeDialogTitle,
                          labelText: l10n.previewCacheCustomSizeHint,
                          errorText: l10n.previewCacheCustomSizeError,
                          initialValue: settings.previewCacheMaxSizeMb,
                          minValue: AppSettings.minPreviewCacheSizeMb,
                          maxValue: AppSettings.maxPreviewCacheSizeMb,
                        ),
                      );
                      if (custom != null) {
                        await notifier.setPreviewCacheMaxSizeMb(custom);
                      }
                    } else {
                      await notifier.setPreviewCacheMaxSizeMb(val);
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
