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

  String _formatPreviewAgeLabel(int hours, AppLocalizations l10n) {
    if (hours >= 24 && hours % 24 == 0) {
      return l10n.previewCacheDaysValue(hours ~/ 24);
    }
    return l10n.previewCacheHoursValue(hours);
  }

  String _formatPreviewSizeLabel(int mb, AppLocalizations l10n) {
    if (mb >= 1024 && mb % 1024 == 0) {
      return l10n.previewCacheGbValue((mb ~/ 1024).toString());
    }
    if (mb >= 1024 && mb % 512 == 0) {
      return l10n.previewCacheGbValue((mb / 1024).toStringAsFixed(1));
    }
    return l10n.previewCacheMbValue(mb);
  }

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
              ResponsiveSettingRow(
                leadingIcon: Icons.folder_copy_outlined,
                title: l10n.defaultDownloadFolder,
                subtitle: Text(
                  settings.customDownloadPath != null &&
                          settings.customDownloadPath!.isNotEmpty
                      ? settings.customDownloadPath!
                      : l10n.defaultDownloadFolderSystem,
                  style: TextStyle(
                    color: settings.customDownloadPath != null
                        ? cs.primary
                        : cs.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                onTap: () => showCustomDownloadFolderDialog(
                  context,
                  settings,
                  notifier,
                  l10n,
                ),
                controlBuilder: (isCompact) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (settings.customDownloadPath != null)
                      IconButton(
                        icon: const Icon(Icons.restore, size: 20),
                        tooltip: l10n.restoreDefaultPath,
                        onPressed: () => notifier.setCustomDownloadPath(null),
                      ),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: Text(l10n.change),
                      onPressed: () => showCustomDownloadFolderDialog(
                        context,
                        settings,
                        notifier,
                        l10n,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ResponsiveSettingRow(
                leadingIcon: Icons.bolt_outlined,
                title: l10n.navigationPrefetchTitle,
                subtitle: Text(
                  prefetchModeDesc(settings.navigationPrefetchMode, l10n),
                  style: const TextStyle(fontSize: 12),
                ),
                controlBuilder: (isCompact) => CompactDropdownWrapper(
                  isCompact: isCompact,
                  child: DropdownButton<NavigationPrefetchMode>(
                    key: const ValueKey('settings_navigation_prefetch_dropdown'),
                    value: settings.navigationPrefetchMode,
                    isExpanded: isCompact,
                    alignment: isCompact
                        ? AlignmentDirectional.centerStart
                        : AlignmentDirectional.centerEnd,
                    underline: const SizedBox.shrink(),
                    selectedItemBuilder: (context) =>
                        buildDropdownSelectedItems(
                      NavigationPrefetchMode.values
                          .map((mode) => prefetchModeLabel(mode, l10n))
                          .toList(),
                      isCompact: isCompact,
                    ),
                    items: NavigationPrefetchMode.values.map((mode) {
                      return DropdownMenuItem<NavigationPrefetchMode>(
                        value: mode,
                        child: Text(
                          prefetchModeLabel(mode, l10n),
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        notifier.setNavigationPrefetchMode(val);
                      }
                    },
                  ),
                ),
              ),
              const Divider(height: 1),
              ResponsiveSettingRow(
                leadingIcon: Icons.photo_library_outlined,
                title: l10n.fileThumbnailsTitle,
                subtitle: Text(
                  thumbnailModeDesc(settings.thumbnailMode, l10n),
                  style: const TextStyle(fontSize: 12),
                ),
                controlBuilder: (isCompact) => CompactDropdownWrapper(
                  isCompact: isCompact,
                  child: DropdownButton<ThumbnailMode>(
                    key: const ValueKey('settings_thumbnails_dropdown'),
                    value: settings.thumbnailMode,
                    isExpanded: isCompact,
                    alignment: isCompact
                        ? AlignmentDirectional.centerStart
                        : AlignmentDirectional.centerEnd,
                    underline: const SizedBox.shrink(),
                    selectedItemBuilder: (context) =>
                        buildDropdownSelectedItems(
                      ThumbnailMode.values
                          .map((mode) => thumbnailModeLabel(mode, l10n))
                          .toList(),
                      isCompact: isCompact,
                    ),
                    items: ThumbnailMode.values.map((mode) {
                      return DropdownMenuItem<ThumbnailMode>(
                        value: mode,
                        child: Text(
                          thumbnailModeLabel(mode, l10n),
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        notifier.setThumbnailMode(val);
                      }
                    },
                  ),
                ),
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
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<PreviewCacheEvictionMode>(
                    key: const ValueKey(
                      'settings_preview_cache_mode_segmented',
                    ),
                    segments: [
                      ButtonSegment<PreviewCacheEvictionMode>(
                        value: PreviewCacheEvictionMode.time,
                        icon: const Icon(Icons.schedule_outlined),
                        label: Text(l10n.previewCacheTriggerTime),
                      ),
                      ButtonSegment<PreviewCacheEvictionMode>(
                        value: PreviewCacheEvictionMode.size,
                        icon: const Icon(Icons.data_usage_outlined),
                        label: Text(l10n.previewCacheTriggerSize),
                      ),
                    ],
                    selected: {settings.previewCacheEvictionMode},
                    onSelectionChanged: (selection) {
                      if (selection.isNotEmpty) {
                        notifier.setPreviewCacheEvictionMode(selection.first);
                      }
                    },
                  ),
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
                      ...ageOptions.map((h) => _formatPreviewAgeLabel(h, l10n)),
                      l10n.previewCacheCustomOption,
                    ],
                    isCompact: isCompact,
                  ),
                  items: [
                    ...ageOptions.map(
                      (h) => DropdownMenuItem<int>(
                        value: h,
                        child: Text(
                          _formatPreviewAgeLabel(h, l10n),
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
                          .map((mb) => _formatPreviewSizeLabel(mb, l10n)),
                      l10n.previewCacheCustomOption,
                    ],
                    isCompact: isCompact,
                  ),
                  items: [
                    ...sizeOptions.map(
                      (mb) => DropdownMenuItem<int>(
                        value: mb,
                        child: Text(
                          _formatPreviewSizeLabel(mb, l10n),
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
