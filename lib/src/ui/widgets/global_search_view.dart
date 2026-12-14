import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../l10n/l10n_extension.dart';
import '../../models/cloud_models.dart';
import '../../models/device_mount.dart';
import '../../models/quick_peek_models.dart';
import '../../models/search_models.dart';
import '../../models/settings_models.dart';
import '../../models/shared_models.dart';
import '../../providers/clipboard_provider.dart';
import '../../providers/cloud_accounts_provider.dart';
import '../../providers/device_mounts_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/file_explorer_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transfer_provider.dart';
import '../../services/directory_cache_service.dart';
import '../../services/file_opener_service.dart';
import '../../services/rclone_service.dart';
import '../../utils/url_utils.dart';
import '../screens/photo_quick_peek_screen.dart';
import '../screens/settings/settings_shared_widgets.dart';
import '../theme/app_theme.dart';
import 'expandable_error_box.dart';
import 'file_thumbnail.dart';
import 'shared_copy_to_cloud_dialog.dart';

/// Displays global cross-cloud search filters, live scanning progress,
/// and matched result rows with navigation and file actions.
class GlobalSearchView extends ConsumerStatefulWidget {
  const GlobalSearchView({
    super.key,
    required this.targetProvider,
    required this.onCloseSearch,
  });

  final NotifierProvider<FileExplorerNotifier, FileExplorerState> targetProvider;
  final VoidCallback onCloseSearch;

  @override
  ConsumerState<GlobalSearchView> createState() => _GlobalSearchViewState();
}

class _GlobalSearchViewState extends ConsumerState<GlobalSearchView> {
  static final RegExp _extSplitRegex = RegExp(r'[\s,;]+');
  String? _openingItemKey;

  String _displayRemoteLabel(
    String remoteName,
    List<DeviceMount> mounts,
    AppLocalizations l10n,
  ) {
    if (SharedRemoteKey.isSharedRemote(remoteName)) {
      return l10n.sharedRemoteTitle(SharedRemoteKey.baseRemote(remoteName));
    }
    for (final m in mounts) {
      if (m.remoteName == remoteName) return m.label;
    }
    return remoteName;
  }

  Future<void> _showDriveScopeDialog(
    BuildContext context,
    WidgetRef ref,
    GlobalSearchState searchState,
    List<CloudRemote> remotes,
    List<DeviceMount> mounts,
  ) async {
    final l10n = context.l10n;
    final draft = Set<String>.from(searchState.selectedRemotes);

    final confirmed = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final colorScheme = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: Text(l10n.selectDrivesToSearchTitle),
            content: SizedBox(
              width: 380,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                l10n.defaultSearchScopeDefaultOption,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                defaultSearchScopeSummary(
                                  ref.read(settingsProvider),
                                  l10n,
                                ),
                                style: const TextStyle(fontSize: 11),
                              ),
                              value: draft.isEmpty,
                              onChanged: (_) {
                                setDialogState(draft.clear);
                              },
                            ),
                          ),
                          IconButton(
                            key: const ValueKey(
                              'global_search_configure_default_scope',
                            ),
                            icon: const Icon(Icons.tune_outlined, size: 18),
                            tooltip: l10n.configureDefaultSearchScope,
                            onPressed: () async {
                              final saved = await showDefaultSearchScopeDialog(
                                ctx,
                                settings: ref.read(settingsProvider),
                                notifier: ref.read(settingsProvider.notifier),
                                remotes: remotes,
                                mounts: mounts,
                                l10n: l10n,
                              );
                              if (saved && ctx.mounted) {
                                setDialogState(() {});
                                if (draft.isEmpty) {
                                  _maybeRerunSearch(ref);
                                }
                              }
                            },
                          ),
                        ],
                      ),
                      if (remotes.isNotEmpty) ...[
                        const Divider(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            l10n.cloudAccountsSection,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                        ...remotes.map(
                          (r) => CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            secondary: Icon(
                              r.isCrypt
                                  ? Icons.lock_rounded
                                  : AppTheme.getProviderIcon(
                                      r.type,
                                      context: ctx,
                                    ),
                              size: 20,
                              color: r.isCrypt
                                  ? const Color(0xFF00BFA5)
                                  : AppTheme.getProviderColor(r.type),
                            ),
                            title: Text(r.name),
                            value: draft.contains(r.name),
                            onChanged: (checked) {
                              setDialogState(() {
                                if (checked == true) {
                                  draft.add(r.name);
                                } else {
                                  draft.remove(r.name);
                                }
                              });
                            },
                          ),
                        ),
                      ],
                      if (remotes.any((r) => r.supportsShared)) ...[
                        const Divider(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            l10n.sharedWithMeSection,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                        ...remotes.where((r) => r.supportsShared).map((r) {
                          final sharedKey = SharedRemoteKey.forRemote(r.name);
                          return CheckboxListTile(
                            key: ValueKey('global_search_scope_shared_${r.name}'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            secondary: Icon(
                              Icons.people_outline,
                              size: 20,
                              color: AppTheme.getProviderColor(r.type),
                            ),
                            title: Text(l10n.sharedRemoteTitle(r.name)),
                            value: draft.contains(sharedKey),
                            onChanged: (checked) {
                              setDialogState(() {
                                if (checked == true) {
                                  draft.add(sharedKey);
                                } else {
                                  draft.remove(sharedKey);
                                }
                              });
                            },
                          );
                        }),
                      ],
                      if (mounts.isNotEmpty) ...[
                        const Divider(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            l10n.deviceDisksSection,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                        ...mounts.map(
                          (m) => CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            secondary: Icon(
                              AppTheme.getMountIcon(m.kind, context: ctx),
                              size: 20,
                              color: AppTheme.getMountColor(m.kind),
                            ),
                            title: Text(m.label),
                            subtitle: Text(
                              m.mountPath,
                              style: const TextStyle(fontSize: 11),
                              overflow: TextOverflow.ellipsis,
                            ),
                            value: draft.contains(m.remoteName),
                            onChanged: (checked) {
                              setDialogState(() {
                                if (checked == true) {
                                  draft.add(m.remoteName);
                                } else {
                                  draft.remove(m.remoteName);
                                }
                              });
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(draft),
                child: Text(l10n.apply),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != null && mounted) {
      ref.read(searchProvider.notifier).setSelectedRemotes(confirmed);
      _maybeRerunSearch(ref);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '--';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = 0;
    var d = bytes.toDouble();
    while (d >= 1024 && i < suffixes.length - 1) {
      d /= 1024;
      i++;
    }
    return '${d.toStringAsFixed(1)} ${suffixes[i]}';
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '--';
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = local.year;
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$d/$m/$y $h:$min';
  }

  String _fileTypeLabel(GlobalSearchState state, AppLocalizations l10n) {
    switch (state.fileTypePreset) {
      case SearchFileTypePreset.all:
        return l10n.fileTypeAll;
      case SearchFileTypePreset.documents:
        return l10n.fileTypeDocuments;
      case SearchFileTypePreset.images:
        return l10n.fileTypeImages;
      case SearchFileTypePreset.videos:
        return l10n.fileTypeVideos;
      case SearchFileTypePreset.audio:
        return l10n.fileTypeAudio;
      case SearchFileTypePreset.archives:
        return l10n.fileTypeArchives;
      case SearchFileTypePreset.custom:
        if (state.customExtensions.isEmpty) {
          return l10n.fileTypeCustom;
        }
        return state.customExtensions.join(', ');
    }
  }

  String _sizeLabel(SearchSizePreset preset, AppLocalizations l10n) {
    switch (preset) {
      case SearchSizePreset.any:
        return l10n.sizeAny;
      case SearchSizePreset.under1Mb:
        return l10n.sizeUnder1Mb;
      case SearchSizePreset.from1To100Mb:
        return l10n.size1To100Mb;
      case SearchSizePreset.over100Mb:
        return l10n.sizeOver100Mb;
      case SearchSizePreset.over1Gb:
        return l10n.sizeOver1Gb;
    }
  }

  String _depthLabel(int maxDepth, AppLocalizations l10n) {
    if (maxDepth <= 0) return l10n.depthUnlimited;
    return l10n.depthLevel(maxDepth);
  }

  void _maybeRerunSearch(WidgetRef ref) {
    final s = ref.read(searchProvider);
    if (s.activeJobId != null ||
        s.query.trim().isNotEmpty ||
        s.effectiveExtensions.isNotEmpty ||
        s.sizePreset != SearchSizePreset.any ||
        s.maxDepth > 0) {
      unawaited(ref.read(searchProvider.notifier).startSearch());
    }
  }

  Future<void> _showCustomExtensionsDialog(
    BuildContext context,
    WidgetRef ref,
    GlobalSearchState searchState,
  ) async {
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => _CustomExtensionsDialog(
        initialText: searchState.customExtensions.join(', '),
      ),
    );

    if (result != null && mounted) {
      final exts = result
          .split(_extSplitRegex)
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .map((e) => e.startsWith('.') ? e.toLowerCase() : '.${e.toLowerCase()}')
          .toList();
      if (exts.isEmpty) {
        ref
            .read(searchProvider.notifier)
            .setFileTypePreset(SearchFileTypePreset.all, customExtensions: const []);
      } else {
        ref
            .read(searchProvider.notifier)
            .setFileTypePreset(SearchFileTypePreset.custom, customExtensions: exts);
      }
      _maybeRerunSearch(ref);
    }
  }

  Future<void> _openContainingFolder(
    BuildContext context,
    WidgetRef ref,
    CloudItem item,
  ) async {
    final remote = item.remote ?? '';
    if (remote.isEmpty) return;

    if (SharedRemoteKey.isSharedRemote(remote)) {
      widget.onCloseSearch();
      await ref.read(widget.targetProvider.notifier).openRemote(remote);
      return;
    }

    final dir = p.posix.dirname(item.path);
    final parentPath = (dir == '.' || dir == '/') ? '' : dir;
    widget.onCloseSearch();
    await ref.read(widget.targetProvider.notifier).openRemote(remote, path: parentPath);
  }

  Future<void> _openItem(
    BuildContext context,
    WidgetRef ref,
    CloudItem item, {
    bool forceLocal = false,
  }) async {
    final remote = item.remote ?? '';
    if (item.isDir) {
      if (remote.isEmpty) return;
      widget.onCloseSearch();
      if (SharedRemoteKey.isSharedRemote(remote)) {
        final baseRemote = SharedRemoteKey.baseRemote(remote);
        await ref.read(widget.targetProvider.notifier).openSharedFolderDirect(
              remote: baseRemote,
              folderId: item.id ?? '',
              remoteDriveId: item.remoteDriveId ?? '',
              folderPath: item.path,
              label: item.name,
            );
      } else {
        await ref.read(widget.targetProvider.notifier).openRemote(remote, path: item.path);
      }
      return;
    }

    final itemKey = '$remote:${item.path}';
    if (_openingItemKey != null) return;

    final opener = ref.read(fileOpenerServiceProvider);
    final settings = ref.read(settingsProvider);
    final remoteType = opener.resolveRemoteType(remote);
    final mediaType = FileOpenerService.classifyQuickPeekMedia(
      item,
      remoteType: remoteType,
    );

    // In Global Search, QuickPeek opens strictly the single tapped item
    // (no cross-folder/cross-cloud swiping) with "Open containing folder" in overflow.
    if (!forceLocal &&
        mediaType != null &&
        remote.isNotEmpty &&
        settings.quickPeekEnabledTypes.contains(mediaType)) {
      final isShared = SharedRemoteKey.isSharedRemote(remote);
      if (isShared) {
        final shared = SharedItem.fromCloudItem(
          item,
          remote: remote,
          remoteType: remoteType,
        );
        final sharedType =
            FileOpenerService.classifyQuickPeekSharedMedia(shared);
        if (sharedType != null &&
            settings.quickPeekEnabledTypes.contains(sharedType)) {
          final entry = PhotoQuickPeekEntry.fromSharedItem(sharedItem: shared);
          await PhotoQuickPeekScreen.open(
            context,
            entries: [entry],
            onOpenContainingFolder: () {
              unawaited(_openContainingFolder(context, ref, item));
            },
          );
          return;
        }
      } else {
        final isLocal = opener.isLocalRemote(remote);
        final displaySource = ref
                .read(deviceMountsProvider)
                .findByRemoteName(remote)
                ?.label ??
            remote;
        final entry = PhotoQuickPeekEntry.fromCloudItem(
          item: item,
          remote: remote,
          currentPath: '',
          remoteType: remoteType,
          displaySourceName: displaySource,
          isLocal: isLocal,
        );
        Future<void> onDelete(QuickPeekEntry deleted) async {
          await ref
              .read(rcloneServiceProvider)
              .deleteFile(remote: deleted.remote, filePath: deleted.canonicalPath);
          final dirCache = ref.read(directoryCacheServiceProvider);
          final parentDir = p.posix.dirname(deleted.canonicalPath);
          final normalizedParent =
              (parentDir == '.' || parentDir == '/') ? '' : parentDir;
          dirCache.invalidateDirectory(deleted.remote, normalizedParent);
          try {
            await ref.read(favoritesProvider.notifier).removeByPathOrSubtree(
                  deleted.remote,
                  deleted.canonicalPath,
                  isDir: deleted.item.isDir,
                );
          } catch (_) {}
          ref.read(searchProvider.notifier).removeResult(item);
          final explorer = ref.read(fileExplorerProvider);
          if (explorer.currentRemote == deleted.remote &&
              explorer.currentPath == normalizedParent) {
            unawaited(ref.read(fileExplorerProvider.notifier).refresh());
          }
        }

        await PhotoQuickPeekScreen.open(
          context,
          entries: [entry],
          onOpenContainingFolder: () {
            unawaited(_openContainingFolder(context, ref, item));
          },
          onDeleteEntry: onDelete,
        );
        return;
      }
    }

    setState(() => _openingItemKey = itemKey);

    await FileOpenerService.openCloudItemWithProgressDialog(
      context: context,
      opener: opener,
      item: item,
      remote: remote,
      currentPath: '',
      forceLocal: forceLocal,
      onSettled: () {
        if (mounted) {
          setState(() => _openingItemKey = null);
        }
      },
    );
  }

  Future<void> _deleteItem(
    BuildContext context,
    WidgetRef ref,
    CloudItem item,
  ) async {
    final l10n = context.l10n;
    final remote = item.remote ?? '';
    if (remote.isEmpty) return;

    final confirmDelete = ref.read(settingsProvider).confirmDelete;
    var shouldDelete = true;
    if (confirmDelete) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            item.isDir ? l10n.deleteSingleFolderTitle : l10n.deleteSingleFileTitle,
          ),
          content: Text(l10n.deleteSingleItemPrompt(item.name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.delete),
            ),
          ],
        ),
      );
      shouldDelete = confirmed == true;
    }

    if (!shouldDelete || !mounted) return;

    try {
      await ref
          .read(rcloneServiceProvider)
          .deleteFile(remote: remote, filePath: item.path);
      if (!mounted) return;
      final dirCache = ref.read(directoryCacheServiceProvider);
      final parentDir = p.posix.dirname(item.path);
      final normalizedParent =
          (parentDir == '.' || parentDir == '/') ? '' : parentDir;
      dirCache.invalidateDirectory(remote, normalizedParent);
      if (item.isDir) {
        dirCache.invalidateSubtree(remote, item.path);
      }
      try {
        await ref.read(favoritesProvider.notifier).removeByPathOrSubtree(
              remote,
              item.path,
              isDir: item.isDir,
            );
      } catch (_) {}
      ref.read(searchProvider.notifier).removeResult(item);
      final explorer = ref.read(fileExplorerProvider);
      if (explorer.currentRemote == remote &&
          explorer.currentPath == normalizedParent) {
        unawaited(ref.read(fileExplorerProvider.notifier).refresh());
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.itemDeletedSuccess)),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorDeleting(e.toString()))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final searchState = ref.watch(searchProvider);
    final settings = ref.watch(settingsProvider);
    final remotes = ref.watch(cloudAccountsProvider).remotes;
    final mounts = ref.watch(deviceMountsProvider).mounts;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final results = searchState.visibleResults;
    final selectedCount = searchState.selectedRemotes.length;
    final scopeLabel = selectedCount == 0
        ? defaultSearchScopeSummary(settings, l10n)
        : (selectedCount == 1
            ? _displayRemoteLabel(searchState.selectedRemotes.first, mounts, l10n)
            : l10n.selectedDrivesCount(selectedCount));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Filter Chips Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.dividerColor.withValues(alpha: 0.12),
              ),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                // Multi-select cloud & device disk scope selector
                Tooltip(
                  message: l10n.selectDrivesToSearchTitle,
                  child: InkWell(
                    key: const ValueKey('global_search_cloud_filter'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showDriveScopeDialog(
                      context,
                      ref,
                      searchState,
                      remotes,
                      mounts,
                    ),
                    child: Chip(
                      avatar: const Icon(Icons.storage_outlined, size: 16),
                      label: Text(scopeLabel),
                      backgroundColor: selectedCount > 0
                          ? colorScheme.primaryContainer
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // File type / extension preset selector
                PopupMenuButton<SearchFileTypePreset>(
                  key: const ValueKey('global_search_type_filter'),
                  tooltip: l10n.fileTypeFilter,
                  onSelected: (preset) {
                    if (preset == SearchFileTypePreset.custom) {
                      unawaited(
                        _showCustomExtensionsDialog(context, ref, searchState),
                      );
                      return;
                    }
                    ref.read(searchProvider.notifier).setFileTypePreset(preset);
                    _maybeRerunSearch(ref);
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: SearchFileTypePreset.all,
                      child: Text(l10n.fileTypeAll),
                    ),
                    PopupMenuItem(
                      value: SearchFileTypePreset.documents,
                      child: Text(l10n.fileTypeDocuments),
                    ),
                    PopupMenuItem(
                      value: SearchFileTypePreset.images,
                      child: Text(l10n.fileTypeImages),
                    ),
                    PopupMenuItem(
                      value: SearchFileTypePreset.videos,
                      child: Text(l10n.fileTypeVideos),
                    ),
                    PopupMenuItem(
                      value: SearchFileTypePreset.audio,
                      child: Text(l10n.fileTypeAudio),
                    ),
                    PopupMenuItem(
                      value: SearchFileTypePreset.archives,
                      child: Text(l10n.fileTypeArchives),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: SearchFileTypePreset.custom,
                      child: Text(l10n.fileTypeCustom),
                    ),
                  ],
                  child: Chip(
                    avatar: const Icon(Icons.category_outlined, size: 16),
                    label: Text(_fileTypeLabel(searchState, l10n)),
                    backgroundColor:
                        searchState.fileTypePreset != SearchFileTypePreset.all
                            ? colorScheme.primaryContainer
                            : null,
                  ),
                ),
                const SizedBox(width: 8),

                // Size filter selector
                PopupMenuButton<SearchSizePreset>(
                  key: const ValueKey('global_search_size_filter'),
                  tooltip: l10n.sizeFilter,
                  onSelected: (preset) {
                    ref.read(searchProvider.notifier).setSizePreset(preset);
                    _maybeRerunSearch(ref);
                  },
                  itemBuilder: (ctx) => SearchSizePreset.values
                      .map(
                        (preset) => PopupMenuItem(
                          value: preset,
                          child: Text(_sizeLabel(preset, l10n)),
                        ),
                      )
                      .toList(),
                  child: Chip(
                    avatar: const Icon(Icons.straighten_outlined, size: 16),
                    label: Text(_sizeLabel(searchState.sizePreset, l10n)),
                    backgroundColor: searchState.sizePreset != SearchSizePreset.any
                        ? colorScheme.primaryContainer
                        : null,
                  ),
                ),
                const SizedBox(width: 8),

                // Max depth selector
                PopupMenuButton<int>(
                  key: const ValueKey('global_search_depth_filter'),
                  tooltip: l10n.depthFilter,
                  onSelected: (depth) {
                    ref.read(searchProvider.notifier).setMaxDepth(depth);
                    _maybeRerunSearch(ref);
                  },
                  itemBuilder: (ctx) => [0, 1, 2, 3, 5]
                      .map(
                        (d) => PopupMenuItem(
                          value: d,
                          child: Text(_depthLabel(d, l10n)),
                        ),
                      )
                      .toList(),
                  child: Chip(
                    avatar: const Icon(Icons.account_tree_outlined, size: 16),
                    label: Text(_depthLabel(searchState.maxDepth, l10n)),
                    backgroundColor: searchState.maxDepth > 0
                        ? colorScheme.primaryContainer
                        : null,
                  ),
                ),
                const SizedBox(width: 8),

                // Include folders toggle chip
                FilterChip(
                  key: const ValueKey('global_search_include_dirs_chip'),
                  label: Text(l10n.includeFoldersChip),
                  selected: searchState.includeDirs,
                  onSelected: (selected) {
                    ref.read(searchProvider.notifier).setIncludeDirs(selected);
                    _maybeRerunSearch(ref);
                  },
                ),
              ],
            ),
          ),
        ),

        // Live scanning progress bar + Stop button
        if (searchState.isSearching) ...[
          const LinearProgressIndicator(minHeight: 3),
          Container(
            color: colorScheme.surfaceContainerLow,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    searchState.activeRemotes.length > 1
                        ? l10n.scanningMultipleDrivesProgress(
                            searchState.activeRemotes.length,
                            searchState.scannedFiles,
                            searchState.scannedDirs,
                          )
                        : searchState.activeRemotes.length == 1
                            ? l10n.scanningProgress(
                                _displayRemoteLabel(
                                  searchState.activeRemotes.first,
                                  mounts,
                                  l10n,
                                ),
                                searchState.scannedFiles,
                                searchState.scannedDirs,
                              )
                            : searchState.currentRemote.isNotEmpty
                                ? l10n.scanningProgress(
                                    _displayRemoteLabel(
                                      searchState.currentRemote,
                                      mounts,
                                      l10n,
                                    ),
                                    searchState.scannedFiles,
                                    searchState.scannedDirs,
                                  )
                                : l10n.scanningAllProgress(
                                    searchState.scannedFiles,
                                    searchState.scannedDirs,
                                  ),
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: const ValueKey('global_search_stop_button'),
                  onPressed: () =>
                      ref.read(searchProvider.notifier).stopSearch(),
                  icon: const Icon(Icons.stop_circle_outlined, size: 16),
                  label: Text(l10n.stopSearch),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
          ),
        ] else if (searchState.activeJobId != null &&
            searchState.status != SearchStatus.failed) ...[
          Container(
            color: colorScheme.surfaceContainerLow,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.searchResultsSummary(
                      results.length,
                      searchState.scannedFiles,
                      searchState.scannedDirs,
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (searchState.status == SearchStatus.cancelled) ...[
                  const SizedBox(width: 8),
                  Chip(
                    label: Text(
                      l10n.searchCancelledLabel,
                      style: const TextStyle(fontSize: 11),
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                ],
              ],
            ),
          ),
        ],

        if (searchState.truncated)
          MaterialBanner(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            backgroundColor: colorScheme.secondaryContainer.withValues(alpha: 0.45),
            leading: Icon(
              Icons.info_outline,
              size: 18,
              color: colorScheme.onSecondaryContainer,
            ),
            content: Text(
              l10n.searchTruncatedNotice(searchState.results.length),
              style: const TextStyle(fontSize: 12),
            ),
            actions: const [SizedBox.shrink()],
          ),

        if (searchState.warnings.isNotEmpty)
          ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            dense: true,
            leading: const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 20),
            title: Text(
              l10n.searchWarningsTitle(searchState.warnings.length),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            children: searchState.warnings
                .map(
                  (w) => ListTile(
                    dense: true,
                    title: Text(w, style: const TextStyle(fontSize: 12)),
                  ),
                )
                .toList(),
          ),

        // Main Results Area
        Expanded(
          child: _buildResultsBody(
            context,
            ref,
            searchState,
            results,
            remotes,
            mounts,
          ),
        ),
      ],
    );
  }

  Widget _buildResultsBody(
    BuildContext context,
    WidgetRef ref,
    GlobalSearchState searchState,
    List<CloudItem> results,
    List<CloudRemote> remotes,
    List<DeviceMount> mounts,
  ) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;

    if (searchState.status == SearchStatus.failed &&
        searchState.error != null &&
        results.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExpandableErrorBox(error: searchState.error!),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () =>
                    ref.read(searchProvider.notifier).startSearch(),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    if (searchState.activeJobId == null && !searchState.isSearching) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.manage_search_rounded,
                size: 56,
                color: colorScheme.primary.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 14),
              Text(
                l10n.globalSearchEmptyPrompt,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (results.isEmpty && !searchState.isSearching) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 52,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.globalSearchNoResults,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final remoteByName = <String, CloudRemote>{
      for (final r in remotes) r.name: r,
    };
    final mountByName = <String, DeviceMount>{
      for (final m in mounts) m.remoteName: m,
    };

    return ListView.separated(
      itemCount: results.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final item = results[index];
        final remoteName = item.remote ?? '';
        final isSharedResult = SharedRemoteKey.isSharedRemote(remoteName);
        final baseRemoteName = SharedRemoteKey.baseRemote(remoteName);
        final remoteObj = remoteByName[baseRemoteName];
        final mountObj = isSharedResult ? null : mountByName[remoteName];
        final displaySource = isSharedResult
            ? l10n.sharedRemoteTitle(baseRemoteName)
            : (mountObj?.label ?? remoteName);
        final badgeColor = mountObj != null
            ? AppTheme.getMountColor(mountObj.kind)
            : (remoteObj != null
                ? AppTheme.getProviderColor(remoteObj.type)
                : colorScheme.primary);
        final isCrypt = !isSharedResult && (remoteObj?.isCrypt ?? false);
        final sharedItem = isSharedResult
            ? SharedItem.fromCloudItem(
                item,
                remoteType: remoteObj?.type ?? '',
              )
            : null;
        final opener = ref.read(fileOpenerServiceProvider);
        final isLocalResult =
            !isSharedResult && (mountObj != null || opener.isLocalRemote(remoteName));
        final webAppEligible = isLocalResult
            ? opener.isLocalWebAppCandidate(
                remote: remoteName,
                item: item,
                currentPath: '',
              )
            : FileOpenerService.isNativeWebAppEligible(
                remoteType: remoteObj?.type,
                item: item,
              );
        final nativeWebAppMode = ref.watch(
          settingsProvider.select((s) => s.nativeWebAppMode),
        );
        final openInWebApps = isLocalResult
            ? nativeWebAppMode == NativeWebAppMode.cloudAndLocal
            : nativeWebAppMode != NativeWebAppMode.off;
        ref.watch(favoritesProvider);
        final isPinnedShared = sharedItem != null &&
            ref.read(favoritesProvider.notifier).isSharedPinned(sharedItem);

        return ListTile(
          leading: FileThumbnail(
            remote: remoteName,
            remoteType: mountObj != null ? 'local' : remoteObj?.type,
            item: sharedItem != null ? sharedItem.toCloudItem() : item,
          ),
          title: Text(
            item.name,
            style: TextStyle(
              fontWeight: item.isDir ? FontWeight.bold : FontWeight.normal,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 2),
              Row(
                children: [
                  if (remoteName.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: badgeColor.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isSharedResult) ...[
                            Icon(
                              Icons.people_outline,
                              size: 10,
                              color: badgeColor,
                            ),
                            const SizedBox(width: 3),
                          ] else if (isCrypt) ...[
                            const Icon(
                              Icons.lock_rounded,
                              size: 10,
                              color: Color(0xFF00BFA5),
                            ),
                            const SizedBox(width: 3),
                          ] else if (mountObj != null) ...[
                            Icon(
                              AppTheme.getMountIcon(
                                mountObj.kind,
                                context: context,
                              ),
                              size: 10,
                              color: badgeColor,
                            ),
                            const SizedBox(width: 3),
                          ],
                          Text(
                            displaySource,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: badgeColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      isSharedResult &&
                              (item.sharedBy?.trim().isNotEmpty ?? false)
                          ? l10n.sharedByUser(item.sharedBy!.trim())
                          : item.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${item.isDir ? l10n.folder : _formatBytes(item.size)} • ${_formatDate(item.modTime)}',
                style: TextStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_openingItemKey == '$remoteName:${item.path}')
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                IconButton(
                  icon: Icon(
                    isSharedResult
                        ? Icons.people_outline
                        : Icons.folder_open_outlined,
                    size: 20,
                  ),
                  tooltip: isSharedResult
                      ? l10n.sharedRemoteTitle(baseRemoteName)
                      : l10n.openContainingFolder,
                  onPressed: remoteName.isEmpty
                      ? null
                      : () => _openContainingFolder(context, ref, item),
                ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 18),
                tooltip: l10n.optionsForItem(item.name),
                onSelected: (action) {
                  switch (action) {
                    case 'open_folder':
                      unawaited(_openContainingFolder(context, ref, item));
                    case 'open':
                      unawaited(_openItem(context, ref, item));
                    case 'open_web_app':
                      unawaited(
                        ref.read(fileOpenerServiceProvider).openInWebApp(
                              context: context,
                              remote: remoteName,
                              item: item,
                              directWebUrl: item.webUrl,
                              showErrorSnackbar: true,
                            ),
                      );
                    case 'open_local':
                      unawaited(
                        _openItem(context, ref, item, forceLocal: true),
                      );
                    case 'shared_download':
                      if (sharedItem != null) {
                        unawaited(
                          ref
                              .read(transferProvider.notifier)
                              .downloadSharedItem(sharedItem)
                              .then((job) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    l10n.downloadStartedSavedTo(job.dstPath),
                                  ),
                                ),
                              );
                            }
                          }).catchError((Object e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    l10n.errorStartingDownload(e.toString()),
                                  ),
                                ),
                              );
                            }
                          }),
                        );
                      }
                    case 'shared_copy_to_cloud':
                      if (sharedItem != null) {
                        unawaited(
                          SharedCopyToCloudDialog.show(
                            context,
                            ref,
                            item: sharedItem,
                          ),
                        );
                      }
                    case 'shared_pin':
                      if (sharedItem != null) {
                        unawaited(
                          ref
                              .read(favoritesProvider.notifier)
                              .toggleSharedFavorite(sharedItem)
                              .then((nowPinned) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    nowPinned
                                        ? l10n.pinnedToHomeFeedback(
                                            sharedItem.name,
                                          )
                                        : l10n.unpinnedFromHomeFeedback(
                                            sharedItem.name,
                                          ),
                                  ),
                                ),
                              );
                            }
                          }),
                        );
                      }
                    case 'open_browser':
                      final rawUrl = item.webUrl?.trim() ?? '';
                      if (rawUrl.isNotEmpty) {
                        final uri = Uri.tryParse(rawUrl);
                        if (uri != null && UrlUtils.isValidWebUrl(uri)) {
                          unawaited(UrlUtils.openWebUrl(uri));
                        }
                      }
                    case 'copy':
                      if (remoteName.isNotEmpty && !isSharedResult) {
                        ref.read(clipboardProvider.notifier).copy(item, remoteName);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(l10n.itemCopiedToClipboard(item.name)),
                          ),
                        );
                      }
                    case 'cut':
                      if (remoteName.isNotEmpty && !isSharedResult) {
                        ref.read(clipboardProvider.notifier).cut(item, remoteName);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(l10n.itemCutToClipboard(item.name)),
                          ),
                        );
                      }
                    case 'delete':
                      if (!isSharedResult) {
                        unawaited(_deleteItem(context, ref, item));
                      }
                  }
                },
                itemBuilder: (ctx) {
                  if (isSharedResult && sharedItem != null) {
                    return [
                      PopupMenuItem(
                        value: 'open',
                        child: ListTile(
                          leading: const Icon(Icons.open_in_new_rounded),
                          title: Text(l10n.openAction),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      if (webAppEligible && !openInWebApps)
                        PopupMenuItem(
                          value: 'open_web_app',
                          child: ListTile(
                            leading: const Icon(Icons.open_in_browser_outlined),
                            title: Text(l10n.openInWebApp),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      if (webAppEligible &&
                          openInWebApps &&
                          sharedItem.supportsDirectDownload)
                        PopupMenuItem(
                          value: 'open_local',
                          child: ListTile(
                            leading: const Icon(Icons.file_open_outlined),
                            title: Text(l10n.downloadAndOpenLocally),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      PopupMenuItem(
                        value: 'shared_pin',
                        child: ListTile(
                          leading: Icon(
                            isPinnedShared
                                ? Icons.push_pin
                                : Icons.push_pin_outlined,
                          ),
                          title: Text(
                            isPinnedShared ? l10n.unpinFromHome : l10n.pinToHome,
                          ),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      if (!item.isDir && sharedItem.supportsDirectDownload) ...[
                        PopupMenuItem(
                          value: 'shared_download',
                          child: ListTile(
                            leading: const Icon(Icons.download_outlined),
                            title: Text(l10n.download),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'shared_copy_to_cloud',
                          child: ListTile(
                            leading: const Icon(Icons.cloud_upload_outlined),
                            title: Text(l10n.copyToMyCloud),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                      if ((item.webUrl?.trim().isNotEmpty ?? false))
                        PopupMenuItem(
                          value: 'open_browser',
                          child: ListTile(
                            leading: const Icon(Icons.public_outlined),
                            title: Text(l10n.openInBrowser),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                    ];
                  }

                  return [
                    PopupMenuItem(
                      value: 'open_folder',
                      enabled: remoteName.isNotEmpty,
                      child: ListTile(
                        leading: const Icon(Icons.folder_open_outlined),
                        title: Text(l10n.openContainingFolder),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'open',
                      child: ListTile(
                        leading: const Icon(Icons.open_in_new_rounded),
                        title: Text(l10n.openAction),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    if (webAppEligible && !openInWebApps)
                      PopupMenuItem(
                        value: 'open_web_app',
                        child: ListTile(
                          leading: const Icon(Icons.open_in_browser_outlined),
                          title: Text(l10n.openInWebApp),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    if (webAppEligible && openInWebApps)
                      PopupMenuItem(
                        value: 'open_local',
                        child: ListTile(
                          leading: const Icon(Icons.file_open_outlined),
                          title: Text(
                            isLocalResult
                                ? l10n.openWithSystemApp
                                : l10n.downloadAndOpenLocally,
                          ),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    PopupMenuItem(
                      value: 'copy',
                      enabled: remoteName.isNotEmpty,
                      child: ListTile(
                        leading: const Icon(Icons.copy_rounded),
                        title: Text(l10n.copy),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'cut',
                      enabled: remoteName.isNotEmpty,
                      child: ListTile(
                        leading: const Icon(Icons.cut_rounded),
                        title: Text(l10n.cut),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'delete',
                      enabled: remoteName.isNotEmpty,
                      child: ListTile(
                        leading: const Icon(Icons.delete_outline, color: Colors.red),
                        title: Text(
                          l10n.delete,
                          style: const TextStyle(color: Colors.red),
                        ),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ];
                },
              ),
            ],
          ),
          onTap: () => _openItem(context, ref, item),
        );
      },
    );
  }
}

class _CustomExtensionsDialog extends StatefulWidget {
  const _CustomExtensionsDialog({required this.initialText});

  final String initialText;

  @override
  State<_CustomExtensionsDialog> createState() =>
      _CustomExtensionsDialogState();
}

class _CustomExtensionsDialogState extends State<_CustomExtensionsDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.customExtensionsTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: l10n.customExtensionsHint,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}
