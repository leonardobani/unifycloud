import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../l10n/l10n_extension.dart';
import '../../models/cloud_error.dart';
import '../../models/cloud_models.dart';
import '../../models/device_mount.dart';
import '../../models/drive_section.dart';
import '../../models/pane_drag_data.dart';
import '../../models/quick_peek_models.dart';
import '../../models/settings_models.dart';
import '../../models/shared_models.dart';
import '../../models/trash_models.dart';
import '../../providers/clipboard_provider.dart';
import '../../providers/cloud_accounts_provider.dart';
import '../../providers/device_mounts_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/file_explorer_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transfer_provider.dart';
import '../../services/file_opener_service.dart';
import '../../services/rclone_service.dart';
import '../../services/storage_permission_service.dart';
import '../../services/thumbnail_service.dart';
import '../../utils/url_utils.dart';
import '../screens/photo_quick_peek_screen.dart';
import '../theme/app_theme.dart';
import 'adaptive_draggable.dart';
import 'breadcrumbs_bar.dart';
import 'drive_section_switcher.dart';
import 'expandable_error_box.dart';
import 'file_context_menu.dart';
import 'file_thumbnail.dart';
import 'file_type_icon.dart';
import 'global_search_view.dart';
import 'share_link_dialog.dart';
import 'shared_copy_to_cloud_dialog.dart';

/// Reusable explorer pane view supporting independent navigation, selection,
/// drag-and-drop file transfer, and direct cross-pane actions.
class FileExplorerPaneView extends ConsumerStatefulWidget {

  const FileExplorerPaneView({
    super.key,
    required this.provider,
    this.oppositeProvider,
    this.paneTitle,
    this.isDualPane = false,
    this.showDualPaneToggle = false,
  });
  final NotifierProvider<FileExplorerNotifier, FileExplorerState> provider;
  final NotifierProvider<FileExplorerNotifier, FileExplorerState>? oppositeProvider;
  final String? paneTitle;
  final bool isDualPane;
  final bool showDualPaneToggle;

  @override
  ConsumerState<FileExplorerPaneView> createState() =>
      _FileExplorerPaneViewState();
}

class _FileExplorerPaneViewState extends ConsumerState<FileExplorerPaneView> {
  final _searchController = TextEditingController();
  bool _isGlobalSearch = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _closeSearchMode() {
    final wasGlobal = _isGlobalSearch;
    _searchController.clear();
    if (_isGlobalSearch) {
      setState(() => _isGlobalSearch = false);
    }
    ref.read(widget.provider.notifier).setSearching(false);
    if (wasGlobal) {
      unawaited(ref.read(searchProvider.notifier).clearSearch());
    }
  }

  void _toggleSearchScope(bool global) {
    if (_isGlobalSearch == global) return;
    setState(() => _isGlobalSearch = global);
    if (global) {
      final q = _searchController.text;
      ref.read(searchProvider.notifier).setQuery(q);
      if (q.trim().isNotEmpty) {
        unawaited(ref.read(searchProvider.notifier).startSearch(queryOverride: q));
      }
    } else {
      unawaited(ref.read(searchProvider.notifier).stopSearch());
      ref.read(widget.provider.notifier).setSearchQuery(_searchController.text);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '--';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = 0;
    double d = bytes.toDouble();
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

  void _showNewFolderDialog() async {
    final l10n = context.l10n;
    final folderName = await showDialog<String>(
      context: context,
      builder: (ctx) => _TextPromptDialog(
        title: l10n.newFolder,
        labelText: l10n.folderName,
        confirmLabel: l10n.create,
      ),
    );

    if (!mounted || folderName == null) return;
    final trimmed = folderName.trim();
    if (trimmed.isNotEmpty) {
      try {
        await ref.read(widget.provider.notifier).createDirectory(trimmed);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.errorCreatingFolder(e.toString()))),
          );
        }
      }
    }
  }

  void _handleBatchTransferToOpposite({required bool isMove}) async {
    if (widget.oppositeProvider == null) return;
    final l10n = context.l10n;
    final srcState = ref.read(widget.provider);
    final dstState = ref.read(widget.oppositeProvider!);

    final srcRemote = srcState.currentRemote ?? '';
    final dstRemote = dstState.currentRemote ?? '';
    final items = srcState.selectedItems;

    if (srcRemote.isEmpty || dstRemote.isEmpty || items.isEmpty) return;

    final messenger = ScaffoldMessenger.of(context);
    final actionLabel = isMove ? l10n.moveAction : l10n.copyAction;
    final count = items.length;

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          l10n.transferBatchStarted(actionLabel, count, dstRemote),
        ),
        duration: const Duration(seconds: 2),
      ),
    );

    try {
      await ref.read(widget.provider.notifier).transferItemsDirectly(
            items: items,
            dstRemote: dstRemote,
            dstPath: dstState.currentPath,
            isMove: isMove,
          );
      if (!mounted) return;
      ref.read(widget.provider.notifier).clearSelection();
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.errorTransferring(e.toString()))),
        );
      }
    }
  }

  void _handleBatchCopy(FileExplorerState state) {
    final l10n = context.l10n;
    final items = state.selectedItems;
    final currentRemote = state.currentRemote ?? '';
    if (items.isEmpty || currentRemote.isEmpty) return;

    ref.read(clipboardProvider.notifier).copyAll(items, currentRemote);
    ref.read(widget.provider.notifier).clearSelection();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          items.length == 1
              ? l10n.itemCopiedToClipboard(items.first.name)
              : l10n.itemsCopiedToClipboard(items.length),
        ),
      ),
    );
  }

  void _handleBatchCut(FileExplorerState state) {
    final l10n = context.l10n;
    final items = state.selectedItems;
    final currentRemote = state.currentRemote ?? '';
    if (items.isEmpty || currentRemote.isEmpty) return;

    ref.read(clipboardProvider.notifier).cutAll(items, currentRemote);
    ref.read(widget.provider.notifier).clearSelection();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          items.length == 1
              ? l10n.itemCutToClipboard(items.first.name)
              : l10n.itemsCutToClipboard(items.length),
        ),
      ),
    );
  }

  void _handleBatchDownload(FileExplorerState state) async {
    final l10n = context.l10n;
    final items = state.selectedItems;
    final currentRemote = state.currentRemote ?? '';
    if (items.isEmpty || currentRemote.isEmpty) return;

    final filesToDownload = items.where((i) => !i.isDir).toList();
    final dirCount = items.length - filesToDownload.length;

    if (filesToDownload.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.folderDownloadUnsupported),
        ),
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                filesToDownload.length == 1
                    ? l10n.downloadingSingleItem(filesToDownload.first.name)
                    : l10n.downloadingMultipleItems(filesToDownload.length),
              ),
            ),
          ],
        ),
        duration: const Duration(seconds: 2),
      ),
    );

    final paths = filesToDownload
        .map((i) => resolveRemoteItemPath(i.path, state.currentPath))
        .toList();

    try {
      final jobs = await ref.read(transferProvider.notifier).downloadFiles(
            srcRemote: currentRemote,
            srcPaths: paths,
            items: filesToDownload,
          );
      if (!mounted) return;
      ref.read(widget.provider.notifier).clearSelection();

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            dirCount > 0
                ? l10n.filesAddedToDownloadQueueWithSkipped(jobs.length, dirCount)
                : l10n.filesAddedToDownloadQueue(jobs.length),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.errorStartingDownload(e.toString()))),
        );
      }
    }
  }

  Future<void> _confirmAndDeleteItems(
    FileExplorerState state,
    List<CloudItem> items, {
    required bool clearSelectionAfter,
  }) async {
    final l10n = context.l10n;
    if (items.isEmpty) return;

    final confirmDelete = ref.read(settingsProvider).confirmDelete;
    bool shouldDelete = true;

    if (confirmDelete) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            items.length == 1
                ? (items.first.isDir
                    ? l10n.deleteSingleFolderTitle
                    : l10n.deleteSingleFileTitle)
                : l10n.deleteItemsConfirmTitle(items.length),
          ),
          content: Text(
            items.length == 1
                ? l10n.deleteSingleItemPrompt(items.first.name)
                : l10n.deleteItemsConfirmPrompt(items.length),
          ),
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

    if (shouldDelete && mounted) {
      final srcRemote = state.currentRemote ?? '';
      final srcPath = state.currentPath;
      try {
        if (clearSelectionAfter) {
          await ref.read(widget.provider.notifier).deleteSelected();
        } else if (items.length == 1) {
          await ref.read(widget.provider.notifier).deleteItem(items.first);
        } else {
          await ref.read(widget.provider.notifier).deleteItems(items);
        }
        if (mounted &&
            widget.oppositeProvider != null &&
            srcRemote.isNotEmpty) {
          final opp = ref.read(widget.oppositeProvider!);
          if (opp.currentRemote == srcRemote) {
            final oppPath = opp.currentPath;
            final shouldRefreshOpp = oppPath == srcPath ||
                items.any((it) {
                  if (!it.isDir) return false;
                  final deletedPath = resolveRemoteItemPath(it.path, srcPath);
                  return oppPath == deletedPath ||
                      oppPath.startsWith('$deletedPath/');
                });
            if (shouldRefreshOpp) {
              await ref.read(widget.oppositeProvider!.notifier).refresh();
            }
          }
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                items.length == 1
                    ? l10n.itemDeletedSuccess
                    : l10n.itemsDeletedSuccess(items.length),
              ),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.errorDeleting(e.toString()))),
          );
        }
      }
    }
  }

  void _handleBatchDelete(FileExplorerState state) {
    unawaited(
      _confirmAndDeleteItems(
        state,
        state.selectedItems,
        clearSelectionAfter: true,
      ),
    );
  }

  String _sortModeLabel(FileSortMode mode, AppLocalizations l10n) {
    switch (mode) {
      case FileSortMode.nameAsc:
        return l10n.sortNameAsc;
      case FileSortMode.nameDesc:
        return l10n.sortNameDesc;
      case FileSortMode.sizeDesc:
        return l10n.sortSizeDesc;
      case FileSortMode.sizeAsc:
        return l10n.sortSizeAsc;
      case FileSortMode.dateDesc:
        return l10n.sortDateDesc;
      case FileSortMode.dateAsc:
        return l10n.sortDateAsc;
    }
  }

  Widget _buildUploadButton(FileExplorerState state) {
    final l10n = context.l10n;
    return IconButton(
      icon: const Icon(Icons.upload_rounded, size: 20),
      tooltip: l10n.uploadFromDevice,
      visualDensity: widget.isDualPane ? VisualDensity.compact : null,
      onPressed: state.currentRemote == null
          ? null
          : () => _showUploadTypeDialog(state),
    );
  }

  Future<void> _showUploadTypeDialog(FileExplorerState state) async {
    final l10n = context.l10n;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.upload_rounded),
            const SizedBox(width: 10),
            Expanded(child: Text(l10n.uploadFromDevice)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.uploadChooseTypePrompt),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: Text(l10n.uploadFile),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: Theme.of(ctx).colorScheme.outlineVariant,
                ),
              ),
              onTap: () => Navigator.of(ctx).pop('files'),
            ),
            const SizedBox(height: 10),
            ListTile(
              leading: const Icon(Icons.drive_folder_upload_outlined),
              title: Text(l10n.uploadFolder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: Theme.of(ctx).colorScheme.outlineVariant,
                ),
              ),
              onTap: () => Navigator.of(ctx).pop('folder'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );

    if (choice != null && mounted) {
      await _handleUploadChoice(choice, state);
    }
  }

  Future<void> _handleUploadChoice(String choice, FileExplorerState state) async {
    final l10n = context.l10n;
    if (choice == 'files') {
      try {
        final jobs = await ref
            .read(transferProvider.notifier)
            .pickAndUploadFiles(
              dstRemote: state.currentRemote!,
              dstPath: state.currentPath,
              dialogTitle: l10n.selectFilesToUpload,
            );
        if (mounted && jobs.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.filesAddedToUploadQueue(jobs.length)),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.errorUploading(e.toString()))),
          );
        }
      }
    } else if (choice == 'folder') {
      try {
        final jobs = await ref
            .read(transferProvider.notifier)
            .pickAndUploadFolder(
              dstRemote: state.currentRemote!,
              dstPath: state.currentPath,
              dialogTitle: l10n.selectFolderToUpload,
            );
        if (mounted && jobs.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.folderAddedToUploadQueue(jobs.length)),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.errorFolderUploading(e.toString())),
            ),
          );
        }
      }
    }
  }

  void _handleDroppedData(PaneDragData data, {String? targetFolderPath}) async {
    final l10n = context.l10n;
    final targetState = ref.read(widget.provider);
    final targetRemote = targetState.currentRemote;
    if (targetRemote == null || targetRemote.isEmpty) return;

    final targetPath = targetFolderPath ?? targetState.currentPath;

    // Check if dropping onto the exact same folder
    if (data.sourceRemote == targetRemote && data.sourcePath == targetPath) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.filesAlreadyInDirectory),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final count = data.items.length;
    final actionLabel = data.isMove ? l10n.moveAction : l10n.copyAction;

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          l10n.dragDropInProgress(actionLabel, count, data.sourceRemote, targetRemote),
        ),
        duration: const Duration(seconds: 2),
      ),
    );

    try {
      await ref.read(data.sourceProvider.notifier).transferItemsDirectly(
            items: data.items,
            dstRemote: targetRemote,
            dstPath: targetPath,
            isMove: data.isMove,
          );
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.errorDragDrop(e.toString()))),
        );
      }
    }
  }

  Widget _buildDragFeedback(PaneDragData data) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FileTypeIcon(
              fileName: data.primaryName,
              isDir: data.items.isNotEmpty && data.items.first.isDir,
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(
                data.primaryName,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (data.count > 1) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '+${data.count - 1}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(widget.provider);
    final remotesState = ref.watch(cloudAccountsProvider);
    final mountsState = ref.watch(deviceMountsProvider);
    final longPressAction =
        ref.watch(settingsProvider.select((s) => s.longPressAction));
    final oppositeState = widget.oppositeProvider != null
        ? ref.watch(widget.oppositeProvider!)
        : null;
    final hasOppositeRemote = oppositeState?.currentRemote != null &&
        oppositeState!.currentRemote!.trim().isNotEmpty &&
        !oppositeState.isSpecialSection;
    final isSharedMode = state.isSharedMode;
    final isTrashMode = state.isTrashMode;
    final isSpecialSection = state.isSpecialSection;
    final baseRemoteName = state.baseRemoteName;
    final currentRemoteObj = remotesState.remotes
        .where((r) => r.name == baseRemoteName)
        .firstOrNull;
    final availableSections = DriveSection.availableForRemote(currentRemoteObj);
    final hasActiveTransfers = ref.watch(
      transferProvider.select((s) => s.activeCount > 0),
    );
    final currentMountObj = isSpecialSection
        ? null
        : mountsState.findByRemoteName(state.currentRemote);
    final isCurrentCrypt =
        !isSpecialSection && (currentRemoteObj?.isCrypt ?? false);
    final isLocalBacked = !isSpecialSection &&
        _isLocalBackedRemote(
          currentRemoteObj,
          state.currentRemote,
          remotesState.remotes,
          mountsState.mounts,
        );
    final hasStorageAccess = ref.watch(storageAccessProvider);

    ref.listen<bool>(
      storageAccessProvider,
      (previous, next) {
        if (previous == false && next == true && isLocalBacked) {
          ref.read(widget.provider.notifier).refresh();
        }
      },
    );

    ref.listen<bool>(
      widget.provider.select((s) => s.isSearching),
      (previous, next) {
        if (!next) {
          if (_searchController.text.isNotEmpty) {
            _searchController.clear();
          }
          if (_isGlobalSearch) {
            setState(() => _isGlobalSearch = false);
            unawaited(ref.read(searchProvider.notifier).clearSearch());
          }
        }
      },
    );

    final pendingGlobalOpen = widget.provider == fileExplorerProvider &&
        ref.watch(searchProvider.select((s) => s.pendingGlobalSearchOpen));

    if (pendingGlobalOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(searchProvider.notifier).consumeOpenRequest();
        final currentQuery = ref.read(searchProvider).query;
        _searchController.text = currentQuery;
        setState(() => _isGlobalSearch = true);
        ref.read(widget.provider.notifier).setSearching(true);
      });
    }

    // Auto-select remote or mount if none selected yet (defer while global search is active)
    final hasAnyDiskOrRemote =
        remotesState.remotes.isNotEmpty || mountsState.mounts.isNotEmpty;
    if (state.currentRemote == null &&
        hasAnyDiskOrRemote &&
        !pendingGlobalOpen &&
        !_isGlobalSearch &&
        !state.isSearching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (ref.read(widget.provider).currentRemote != null) return;
        // If secondary pane, try picking a remote different from primary if available
        if (widget.oppositeProvider != null) {
          final oppRemoteRaw = ref.read(widget.oppositeProvider!).currentRemote;
          final oppRemote = oppRemoteRaw == null
              ? null
              : TrashRemoteKey.baseRemote(
                  SharedRemoteKey.baseRemote(oppRemoteRaw),
                );
          final alternative = remotesState.remotes
              .where((r) => r.name != oppRemote)
              .firstOrNull;
          if (alternative != null) {
            ref.read(widget.provider.notifier).openRemote(alternative.name);
            return;
          }
          final altMount = mountsState.mounts
              .where((m) => m.remoteName != oppRemote)
              .firstOrNull;
          if (altMount != null) {
            ref.read(widget.provider.notifier).openRemote(altMount.remoteName);
            return;
          }
        }
        final firstTarget = remotesState.remotes.isNotEmpty
            ? remotesState.remotes.first.name
            : mountsState.mounts.first.remoteName;
        ref.read(widget.provider.notifier).openRemote(firstTarget);
      });
    }

    final displayItems = state.displayItems;
    final isSelectionMode = state.isSelectionMode;
    final allSelected = state.selectedCount == displayItems.length &&
        displayItems.isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final ultraCompact = constraints.maxWidth < 260;
        final buttonExtent = widget.isDualPane ? 40.0 : kMinInteractiveDimension;
        final expandedActionCount =
            (widget.isDualPane ? 6 : 7) + (widget.showDualPaneToggle ? 1 : 0);
        final compactActions = ultraCompact ||
            expandedActionCount * buttonExtent > constraints.maxWidth * 0.5;
        final hasMultipleSections = availableSections.length > 1;
        final isMobileViewport = constraints.maxWidth <= 768;
        final useMobileFloatingSwitcher =
            !widget.isDualPane && isMobileViewport;
        final showFloatingPill = hasMultipleSections &&
            useMobileFloatingSwitcher &&
            !state.isSearching &&
            !state.isSelectionMode;
        final showInlineSwitcher =
            hasMultipleSections && !useMobileFloatingSwitcher;
        final inlineDensity = constraints.maxWidth >= 480
            ? DriveSectionInlineDensity.full
            : (constraints.maxWidth >= 280
                ? DriveSectionInlineDensity.activeLabelOnly
                : DriveSectionInlineDensity.iconsOnly);
        final bottomContentPadding = showFloatingPill
            ? (hasActiveTransfers ? 148.0 : 80.0)
            : 0.0;

        final header = isSelectionMode
            ? AppBar(
                titleSpacing: widget.isDualPane ? 8.0 : null,
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: l10n.closeSelection,
                  visualDensity: widget.isDualPane ? VisualDensity.compact : null,
                  onPressed: () {
                    ref.read(widget.provider.notifier).clearSelection();
                  },
                ),
                title: Text(
                  l10n.itemsSelectedCount(state.selectedCount),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  overflow: TextOverflow.ellipsis,
                ),
                actions: [
                  IconButton(
                    icon: Icon(allSelected ? Icons.deselect : Icons.select_all, size: 20),
                    tooltip: allSelected ? l10n.deselectAll : l10n.selectAll,
                    visualDensity: widget.isDualPane ? VisualDensity.compact : null,
                    onPressed: () {
                      if (allSelected) {
                        ref.read(widget.provider.notifier).clearSelection();
                      } else {
                        ref.read(widget.provider.notifier).selectAll();
                      }
                    },
                  ),
                  if (hasOppositeRemote) ...[
                    IconButton(
                      icon: const Icon(Icons.drive_file_move_rtl_outlined, size: 20),
                      tooltip: l10n.copyToRemote(oppositeState.currentRemote ?? ''),
                      visualDensity: widget.isDualPane ? VisualDensity.compact : null,
                      onPressed: () => _handleBatchTransferToOpposite(isMove: false),
                    ),
                    IconButton(
                      icon: const Icon(Icons.drive_file_move_outlined, size: 20),
                      tooltip: l10n.moveToRemote(oppositeState.currentRemote ?? ''),
                      visualDensity: widget.isDualPane ? VisualDensity.compact : null,
                      onPressed: () => _handleBatchTransferToOpposite(isMove: true),
                    ),
                  ],
                  if (widget.isDualPane) ...[
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert, size: 20),
                      tooltip: l10n.moreActions,
                      padding: EdgeInsets.zero,
                      onSelected: (action) {
                        switch (action) {
                          case 'download':
                            _handleBatchDownload(state);
                          case 'copy':
                            _handleBatchCopy(state);
                          case 'cut':
                            _handleBatchCut(state);
                          case 'delete':
                            _handleBatchDelete(state);
                        }
                      },
                      itemBuilder: (ctx) => [
                        PopupMenuItem(
                          value: 'download',
                          child: Row(
                            children: [
                              const Icon(Icons.download_outlined, size: 20),
                              const SizedBox(width: 8),
                              Text(l10n.downloadSelected),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'copy',
                          child: Row(
                            children: [
                              const Icon(Icons.copy_rounded, size: 20),
                              const SizedBox(width: 8),
                              Text(l10n.copyToClipboard),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'cut',
                          child: Row(
                            children: [
                              const Icon(Icons.cut_rounded, size: 20),
                              const SizedBox(width: 8),
                              Text(l10n.cutToClipboard),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                              const SizedBox(width: 8),
                              Text(
                                l10n.deleteSelected,
                                style: const TextStyle(color: Colors.red),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    IconButton(
                      icon: const Icon(Icons.download_outlined, size: 20),
                      tooltip: l10n.downloadSelected,
                      onPressed: () => _handleBatchDownload(state),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 20),
                      tooltip: l10n.copySelected,
                      onPressed: () => _handleBatchCopy(state),
                    ),
                    IconButton(
                      icon: const Icon(Icons.cut_rounded, size: 20),
                      tooltip: l10n.cutSelected,
                      onPressed: () => _handleBatchCut(state),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                      tooltip: l10n.deleteSelected,
                      onPressed: () => _handleBatchDelete(state),
                    ),
                  ],
                ],
              )
            : AppBar(
                automaticallyImplyLeading: false,
                titleSpacing: widget.isDualPane ? 8.0 : null,
                title: state.isSearching
                    ? TextField(
                        key: const ValueKey('explorer_search_field'),
                        controller: _searchController,
                        autofocus: true,
                        textInputAction: _isGlobalSearch
                            ? TextInputAction.search
                            : TextInputAction.done,
                        decoration: InputDecoration(
                          hintText: _isGlobalSearch
                              ? l10n.globalSearchHint
                              : l10n.searchFilesHint,
                          border: InputBorder.none,
                        ),
                        onChanged: (val) {
                          if (_isGlobalSearch) {
                            ref.read(searchProvider.notifier).setQuery(val);
                          } else {
                            ref
                                .read(widget.provider.notifier)
                                .setSearchQuery(val);
                          }
                        },
                        onSubmitted: (val) {
                          if (_isGlobalSearch) {
                            unawaited(
                              ref
                                  .read(searchProvider.notifier)
                                  .startSearch(queryOverride: val),
                            );
                          }
                        },
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.paneTitle != null && !ultraCompact) ...[
                            Text(
                              '${widget.paneTitle}: ',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.outline,
                              ),
                            ),
                          ],
                          Flexible(
                            child: PopupMenuButton<String>(
                              key: const ValueKey('disk_chooser_button'),
                              tooltip: l10n.selectCloud,
                              enabled: remotesState.remotes.isNotEmpty ||
                                  mountsState.mounts.isNotEmpty,
                              initialValue: baseRemoteName,
                              onSelected: (val) {
                                if (val == baseRemoteName) return;
                                ref.read(widget.provider.notifier).openRemote(val);
                              },
                              itemBuilder: (ctx) {
                                final entries = <PopupMenuEntry<String>>[];
                                if (remotesState.remotes.isNotEmpty) {
                                  if (mountsState.mounts.isNotEmpty) {
                                    entries.add(
                                      PopupMenuItem<String>(
                                        enabled: false,
                                        height: 28,
                                        child: Text(
                                          l10n.cloudAccountsSection,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Theme.of(ctx).colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  for (final r in remotesState.remotes) {
                                    final isSelected = r.name == baseRemoteName;
                                    entries.add(
                                      PopupMenuItem<String>(
                                        value: r.name,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              isSelected
                                                  ? Icons.check
                                                  : (r.isCrypt
                                                      ? Icons.lock_rounded
                                                      : Icons.cloud_outlined),
                                              size: 18,
                                              color: isSelected
                                                  ? Theme.of(ctx).colorScheme.primary
                                                  : (r.isCrypt
                                                      ? const Color(0xFF00BFA5)
                                                      : null),
                                            ),
                                            const SizedBox(width: 8),
                                            Flexible(
                                              child: Text(
                                                r.name,
                                                style: TextStyle(
                                                  fontWeight: isSelected
                                                      ? FontWeight.bold
                                                      : FontWeight.normal,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }
                                }
                                if (mountsState.mounts.isNotEmpty) {
                                  if (entries.isNotEmpty) {
                                    entries.add(const PopupMenuDivider());
                                  }
                                  entries.add(
                                    PopupMenuItem<String>(
                                      enabled: false,
                                      height: 28,
                                      child: Text(
                                        l10n.deviceDisksSection,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Theme.of(ctx).colorScheme.primary,
                                        ),
                                      ),
                                    ),
                                  );
                                  for (final m in mountsState.mounts) {
                                    final isSelected = m.remoteName == baseRemoteName;
                                    entries.add(
                                      PopupMenuItem<String>(
                                        value: m.remoteName,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              isSelected
                                                  ? Icons.check
                                                  : AppTheme.getMountIcon(
                                                      m.kind,
                                                      context: ctx,
                                                    ),
                                              size: 18,
                                              color: isSelected
                                                  ? Theme.of(ctx).colorScheme.primary
                                                  : AppTheme.getMountColor(m.kind),
                                            ),
                                            const SizedBox(width: 8),
                                            Flexible(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    m.label,
                                                    style: TextStyle(
                                                      fontWeight: isSelected
                                                          ? FontWeight.bold
                                                          : FontWeight.normal,
                                                    ),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                  Text(
                                                    m.mountPath,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: Theme.of(ctx)
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }
                                }
                                return entries;
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (isCurrentCrypt) ...[
                                      const Icon(
                                        Icons.lock_rounded,
                                        size: 14,
                                        color: Color(0xFF00BFA5),
                                      ),
                                      const SizedBox(width: 4),
                                    ] else if (currentMountObj != null) ...[
                                      Icon(
                                        AppTheme.getMountIcon(
                                          currentMountObj.kind,
                                          context: context,
                                        ),
                                        size: 15,
                                        color: AppTheme.getMountColor(currentMountObj.kind),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Flexible(
                                      child: Text(
                                        currentMountObj?.label ??
                                            baseRemoteName ??
                                            l10n.selectCloud,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    const Icon(Icons.keyboard_arrow_down, size: 20),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (isCurrentCrypt && !ultraCompact) ...[
                            const SizedBox(width: 6),
                            Tooltip(
                              message: l10n.e2eActiveTooltip,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF00BFA5)
                                      .withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFF00BFA5)
                                        .withValues(alpha: 0.4),
                                  ),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.lock,
                                      size: 12,
                                      color: Color(0xFF00BFA5),
                                    ),
                                    SizedBox(width: 3),
                                    Text(
                                      'AES-256',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF00BFA5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                actions: [
                  if (state.isSearching && _isGlobalSearch)
                    IconButton(
                      key: const ValueKey('global_search_submit_button'),
                      icon: const Icon(Icons.search, size: 20),
                      tooltip: l10n.searchAction,
                      visualDensity: widget.isDualPane ? VisualDensity.compact : null,
                      onPressed: () {
                        unawaited(
                          ref.read(searchProvider.notifier).startSearch(
                                queryOverride: _searchController.text,
                              ),
                        );
                      },
                    ),
                  IconButton(
                    icon: Icon(
                      state.isSearching ? Icons.close : Icons.search,
                      size: 20,
                    ),
                    tooltip: state.isSearching ? l10n.closeSearch : l10n.search,
                    visualDensity: widget.isDualPane ? VisualDensity.compact : null,
                    onPressed: () {
                      if (state.isSearching) {
                        _closeSearchMode();
                      } else {
                        ref.read(widget.provider.notifier).setSearching(true);
                      }
                    },
                  ),
                  if (!state.isSearching) ...[
                    if (compactActions) ...[
                      if (!isSpecialSection && !ultraCompact)
                        _buildUploadButton(state),
                      PopupMenuButton<String>(
                        key: const ValueKey('explorer_overflow_menu'),
                        icon: const Icon(Icons.more_vert, size: 20),
                        tooltip: l10n.moreOptions,
                        padding: EdgeInsets.zero,
                        onSelected: (value) {
                          if (value == 'refresh') {
                            unawaited(ref.read(widget.provider.notifier).refresh());
                          } else if (value == 'upload') {
                            _showUploadTypeDialog(state);
                          } else if (value == 'toggle_view') {
                            final next = state.viewMode == FileViewMode.list
                                ? FileViewMode.grid
                                : FileViewMode.list;
                            ref.read(widget.provider.notifier).setViewMode(next);
                          } else if (value == 'select') {
                            ref
                                .read(widget.provider.notifier)
                                .enterSelectionMode();
                          } else if (value == 'new_folder') {
                            _showNewFolderDialog();
                          } else if (value.startsWith('sort_')) {
                            final sortName = value.substring(5);
                            final mode = FileSortMode.values
                                .firstWhere((e) => e.name == sortName);
                            ref.read(widget.provider.notifier).setSortMode(mode);
                          } else if (value == 'toggle_dual') {
                            ref
                                .read(dualPaneActiveProvider.notifier)
                                .toggle(currentEffective: widget.isDualPane);
                          }
                        },
                        itemBuilder: (ctx) => [
                          if (!isSpecialSection && ultraCompact)
                            PopupMenuItem(
                              value: 'upload',
                              enabled: state.currentRemote != null,
                              child: Row(
                                children: [
                                  const Icon(Icons.upload_rounded, size: 20),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      l10n.uploadFromDevice,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          PopupMenuItem(
                            value: 'refresh',
                            enabled: state.currentRemote != null,
                            child: Row(
                              children: [
                                const Icon(Icons.refresh, size: 20),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    l10n.refreshCurrentFolder,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!isSpecialSection)
                            PopupMenuItem(
                              value: 'select',
                              enabled: displayItems.isNotEmpty,
                              child: Row(
                                children: [
                                  const Icon(Icons.checklist_rounded, size: 20),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      l10n.multiSelection,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          PopupMenuItem(
                            value: 'toggle_view',
                            child: Row(
                              children: [
                                Icon(
                                  state.viewMode == FileViewMode.list
                                      ? Icons.grid_view_outlined
                                      : Icons.view_list_outlined,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    state.viewMode == FileViewMode.list
                                        ? l10n.viewGrid
                                        : l10n.viewList,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!isSpecialSection)
                            PopupMenuItem(
                              value: 'new_folder',
                              enabled: state.currentRemote != null,
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.create_new_folder_outlined,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      l10n.newFolder,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (widget.showDualPaneToggle)
                            PopupMenuItem(
                              value: 'toggle_dual',
                              child: Row(
                                children: [
                                  Icon(
                                    widget.isDualPane
                                        ? Icons.splitscreen
                                        : Icons.view_sidebar_outlined,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      widget.isDualPane
                                          ? l10n.disableDualPaneTooltip
                                          : l10n.enableDualPaneTooltip,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const PopupMenuDivider(),
                          ...FileSortMode.values.map((mode) {
                            return PopupMenuItem(
                              value: 'sort_${mode.name}',
                              child: Row(
                                children: [
                                  Icon(
                                    state.sortMode == mode
                                        ? Icons.check
                                        : Icons.sort,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      _sortModeLabel(mode, l10n),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ] else ...[
                      if (!widget.isDualPane || isSpecialSection)
                        IconButton(
                          icon: const Icon(Icons.refresh, size: 20),
                          tooltip: l10n.refreshCurrentFolder,
                          onPressed: state.currentRemote == null
                              ? null
                              : () => ref.read(widget.provider.notifier).refresh(),
                        ),
                      if (!isSpecialSection)
                        IconButton(
                          icon: const Icon(Icons.checklist_rounded, size: 20),
                          tooltip: l10n.multiSelection,
                          onPressed: displayItems.isEmpty
                              ? null
                              : () {
                                  ref
                                      .read(widget.provider.notifier)
                                      .enterSelectionMode();
                                },
                        ),
                      PopupMenuButton<FileSortMode>(
                        icon: const Icon(Icons.sort, size: 20),
                        tooltip: l10n.sortByTooltip,
                        initialValue: state.sortMode,
                        onSelected: (mode) {
                          ref.read(widget.provider.notifier).setSortMode(mode);
                        },
                        itemBuilder: (ctx) => FileSortMode.values.map((mode) {
                          return PopupMenuItem(
                            value: mode,
                            child: Text(_sortModeLabel(mode, l10n)),
                          );
                        }).toList(),
                      ),
                      IconButton(
                        icon: Icon(
                          state.viewMode == FileViewMode.list
                              ? Icons.grid_view_outlined
                              : Icons.view_list_outlined,
                          size: 20,
                        ),
                        tooltip: state.viewMode == FileViewMode.list
                            ? l10n.viewGrid
                            : l10n.viewList,
                        onPressed: () {
                          final next = state.viewMode == FileViewMode.list
                              ? FileViewMode.grid
                              : FileViewMode.list;
                          ref.read(widget.provider.notifier).setViewMode(next);
                        },
                      ),
                      if (!isSpecialSection) ...[
                        _buildUploadButton(state),
                        IconButton(
                          icon: const Icon(Icons.create_new_folder_outlined, size: 20),
                          tooltip: l10n.newFolder,
                          onPressed:
                              state.currentRemote == null ? null : _showNewFolderDialog,
                        ),
                      ],
                      if (widget.showDualPaneToggle)
                        IconButton(
                          icon: Icon(
                            widget.isDualPane
                                ? Icons.splitscreen
                                : Icons.view_sidebar_outlined,
                            size: 20,
                          ),
                          tooltip: widget.isDualPane
                              ? l10n.disableDualPaneTooltip
                              : l10n.enableDualPaneTooltip,
                          visualDensity:
                              widget.isDualPane ? VisualDensity.compact : null,
                          onPressed: () {
                            ref
                                .read(dualPaneActiveProvider.notifier)
                                .toggle(currentEffective: widget.isDualPane);
                          },
                        ),
                    ],
                  ],
                ],
              );

        return Scaffold(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(kToolbarHeight),
            child: header,
          ),
          body: DragTarget<PaneDragData>(
            onWillAcceptWithDetails: (details) {
              // Accept drops from any other pane or remote (except into Shared or Trash)
              return state.currentRemote != null && !isSpecialSection;
            },
            onAcceptWithDetails: (details) {
              _handleDroppedData(details.data);
            },
            builder: (context, candidateData, rejectedData) {
              final isHovered = candidateData.isNotEmpty;

              return Stack(
                children: [
                  Column(
                    children: [
                      if (state.isSearching)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surfaceContainerLow,
                            border: Border(
                              bottom: BorderSide(
                                color: Theme.of(context)
                                    .dividerColor
                                    .withValues(alpha: 0.12),
                              ),
                            ),
                          ),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              ChoiceChip(
                                key: const ValueKey('search_scope_current_folder'),
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.folder_outlined, size: 16),
                                label: Text(l10n.currentFolderScope),
                                selected: !_isGlobalSearch,
                                onSelected: (_) => _toggleSearchScope(false),
                              ),
                              ChoiceChip(
                                key: const ValueKey('search_scope_global'),
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.travel_explore_rounded, size: 16),
                                label: Text(l10n.globalSearch),
                                selected: _isGlobalSearch,
                                onSelected: (_) => _toggleSearchScope(true),
                              ),
                            ],
                          ),
                        ),
                      if (state.isSearching && _isGlobalSearch)
                        Expanded(
                          child: GlobalSearchView(
                            targetProvider: widget.provider,
                            onCloseSearch: () {
                              _searchController.clear();
                              setState(() => _isGlobalSearch = false);
                              ref.read(widget.provider.notifier).setSearching(false);
                              unawaited(
                                ref.read(searchProvider.notifier).clearSearch(),
                              );
                            },
                          ),
                        )
                      else ...[
                        BreadcrumbsBar(
                          provider: widget.provider,
                          availableSections: availableSections,
                          showInlineSectionSwitcher: showInlineSwitcher,
                          inlineDensity: inlineDensity,
                        ),
                        if (isSharedMode &&
                            state.sharedWarning != null &&
                            !state.sharedWarningDismissed)
                          _buildSharedWarningBanner(
                            context,
                            state.sharedWarning!,
                          ),
                        if (isTrashMode &&
                            !state.trashWarningDismissed &&
                            (state.trashWarning != null ||
                                (currentRemoteObj?.type.toLowerCase() ==
                                        'dropbox' &&
                                    state.trashItems.isNotEmpty)))
                          _buildTrashWarningBanner(
                            context,
                            state.trashWarning ?? l10n.trashDropboxRetentionNote,
                          ),
                        if (isTrashMode && state.trashItems.isNotEmpty)
                          _buildTrashActionBar(context, state),
                        if (isLocalBacked && !hasStorageAccess)
                          _buildStoragePermissionBanner(context, ref, l10n),
                        if (!isSpecialSection)
                          _buildClipboardBanner(context, ref, state),
                        if ((state.isLoading || state.isRefreshing) &&
                            (isSharedMode
                                ? state.sharedItems.isNotEmpty
                                : isTrashMode
                                    ? state.trashItems.isNotEmpty
                                    : state.items.isNotEmpty))
                          const LinearProgressIndicator(minHeight: 3),
                        Expanded(
                          child: _buildContent(
                            context,
                            state,
                            longPressAction,
                            bottomPadding: bottomContentPadding,
                            compactRow: ultraCompact,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (showFloatingPill)
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      left: 16,
                      right: 16,
                      bottom: hasActiveTransfers ? 84 : 14,
                      child: Center(
                        child: DriveSectionSwitcher(
                          sections: availableSections,
                          activeSection: state.activeSection,
                          style: DriveSectionSwitcherStyle.floatingPill,
                          onSelected: (section) {
                            unawaited(
                              ref
                                  .read(widget.provider.notifier)
                                  .switchSection(section),
                            );
                          },
                        ),
                      ),
                    ),
                  if (isHovered)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.12),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 3,
                          ),
                        ),
                        child: Center(
                          child: Card(
                            elevation: 6,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 12),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.file_download_outlined,
                                    color: Theme.of(context).colorScheme.primary,
                                    size: 28,
                                  ),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      l10n.dropToCopyTo(
                                        state.currentRemote ?? l10n.destinationFallback,
                                      ),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  bool _isLocalBackedRemote(
    CloudRemote? remoteObj,
    String? remoteName,
    List<CloudRemote> allRemotes,
    List<DeviceMount> mounts,
  ) {
    if (DeviceMount.isDeviceMountRemoteName(remoteName) ||
        mounts.any((m) => m.remoteName == remoteName)) {
      return true;
    }
    if (remoteObj != null) {
      if (remoteObj.type.toLowerCase() == 'local') return true;
      if (remoteObj.isCrypt && remoteObj.remote != null) {
        final targetName = remoteObj.remote!.split(':').first.trim();
        if (targetName.isEmpty || targetName.startsWith('/')) return true;
        final targetObj =
            allRemotes.where((r) => r.name == targetName).firstOrNull;
        if (targetObj != null && targetObj.type.toLowerCase() == 'local') {
          return true;
        }
      }
    }
    return remoteName != null && remoteName.trim().toLowerCase() == 'local';
  }

  Widget _buildStoragePermissionBanner(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) {
    return MaterialBanner(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      backgroundColor: Colors.amber.withValues(alpha: 0.14),
      leading: const Icon(
        Icons.folder_off_outlined,
        color: Colors.amber,
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.androidStoragePermissionTitle,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            l10n.androidStoragePermissionDesc,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
      actions: [
        FilledButton.icon(
          icon: const Icon(Icons.security, size: 16),
          label: Text(l10n.grantPermission),
          onPressed: () async {
            final granted = await ref
                .read(storageAccessProvider.notifier)
                .requestAccess();
            if (granted && context.mounted) {
              await ref.read(widget.provider.notifier).refresh();
            }
          },
        ),
      ],
    );
  }

  Widget _buildClipboardBanner(
    BuildContext context,
    WidgetRef ref,
    FileExplorerState state,
  ) {
    final l10n = context.l10n;
    final clipboard = ref.watch(clipboardProvider);
    if (!clipboard.hasItem) return const SizedBox.shrink();

    final actionText = clipboard.localizedActionLabel(l10n);
    final label = clipboard.items.length == 1
        ? l10n.clipboardBannerSingle(
            actionText,
            clipboard.item!.name,
            clipboard.sourceRemote!,
          )
        : l10n.clipboardBannerMultiple(
            actionText,
            clipboard.items.length,
            clipboard.sourceRemote!,
          );

    final primaryColor = Theme.of(context).colorScheme.primary;
    return MaterialBanner(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      backgroundColor: primaryColor.withValues(alpha: 0.12),
      leading: Icon(
        clipboard.isCut ? Icons.cut_rounded : Icons.copy_rounded,
        color: primaryColor,
      ),
      content: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
      ),
      actions: [
        TextButton(
          onPressed: () => ref.read(clipboardProvider.notifier).clear(),
          child: Text(l10n.cancel),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.paste_rounded, size: 16),
          label: Text(l10n.pasteHere),
          onPressed: state.currentRemote == null
              ? null
              : () async {
                  final jobs = await ref
                      .read(clipboardProvider.notifier)
                      .pasteTo(
                        targetRemote: state.currentRemote!,
                        targetPath: state.currentPath,
                      );
                  if (context.mounted && jobs.isNotEmpty) {
                    final msg = jobs.length == 1
                        ? l10n.transferStartedSingle(jobs.first.fileName)
                        : l10n.transfersStartedCount(jobs.length);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(msg)),
                    );
                  }
                },
        ),
      ],
    );
  }

  Widget _buildSharedWarningBanner(BuildContext context, String warning) {
    final l10n = context.l10n;
    return MaterialBanner(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      backgroundColor: Colors.amber.withValues(alpha: 0.14),
      leading: const Icon(Icons.info_outline, color: Colors.amber),
      content: Text(
        warning,
        style: const TextStyle(fontSize: 12),
      ),
      actions: [
        TextButton(
          onPressed: () {
            ref.read(widget.provider.notifier).dismissSharedWarning();
          },
          child: Text(l10n.close),
        ),
      ],
    );
  }

  Widget _buildTrashWarningBanner(BuildContext context, String warning) {
    final l10n = context.l10n;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.14),
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).dividerColor.withValues(alpha: 0.12),
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: Colors.amber, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              warning,
              style: const TextStyle(fontSize: 12),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: l10n.close,
            icon: const Icon(Icons.close, size: 16),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            padding: EdgeInsets.zero,
            onPressed: () {
              ref.read(widget.provider.notifier).dismissTrashWarning();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTrashActionBar(BuildContext context, FileExplorerState state) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final count = state.displayTrashItems.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).dividerColor.withValues(alpha: 0.12),
          ),
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(
            l10n.trashItemsCount(count),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
          if (state.trashSupportsEmpty)
            TextButton.icon(
              key: const ValueKey('trash_empty_button'),
              style: TextButton.styleFrom(
                foregroundColor: cs.error,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              ),
              icon: const Icon(Icons.delete_forever_outlined, size: 17),
              label: Text(
                l10n.trashEmptyButton,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              onPressed: () => _handleEmptyTrash(state),
            ),
        ],
      ),
    );
  }

  Future<void> _handleRestoreTrashItem(TrashItem item) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(widget.provider.notifier).restoreTrashItem(item);
      final base = item.remote.isNotEmpty
          ? item.remote
          : (ref.read(widget.provider).baseRemoteName ?? '');
      if (base.isNotEmpty) {
        unawaited(
          ref.read(cloudAccountsProvider.notifier).refreshQuotasForRemotes({base}),
        );
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.trashRestoredSuccess(item.name))),
        );
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.trashRestoreFailed(item.name, e.toString())),
          ),
        );
    }
  }

  Future<void> _handleDeleteTrashItemPermanently(TrashItem item) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.trashDeleteConfirmTitle),
        content: Text(l10n.trashDeleteConfirmPrompt(item.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.deletePermanently),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(widget.provider.notifier).deleteTrashItemPermanently(item);
      final base = item.remote.isNotEmpty
          ? item.remote
          : (ref.read(widget.provider).baseRemoteName ?? '');
      if (base.isNotEmpty) {
        unawaited(
          ref.read(cloudAccountsProvider.notifier).refreshQuotasForRemotes({base}),
        );
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.trashDeletedPermanentlySuccess(item.name)),
          ),
        );
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.errorDeleting(e.toString()))),
        );
    }
  }

  Future<void> _handleEmptyTrash(FileExplorerState state) async {
    final l10n = context.l10n;
    final baseRemote = state.baseRemoteName ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.trashEmptyConfirmTitle),
        content: Text(l10n.trashEmptyConfirmPrompt(baseRemote)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.trashEmptyButton),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(widget.provider.notifier).emptyTrash();
      if (baseRemote.isNotEmpty) {
        unawaited(
          ref
              .read(cloudAccountsProvider.notifier)
              .refreshQuotasForRemotes({baseRemote}),
        );
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.trashEmptiedSuccess)),
        );
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.errorDeleting(e.toString()))),
        );
    }
  }

  Widget _buildTrashItemMenu(BuildContext context, TrashItem item) {
    final l10n = context.l10n;
    if (!item.canRestore && !item.canDeletePermanently) {
      return const SizedBox.shrink();
    }
    return PopupMenuButton<String>(
      key: ValueKey('trash_item_menu_${item.id}'),
      icon: const Icon(Icons.more_vert, size: 20),
      tooltip: l10n.moreOptions,
      onSelected: (action) {
        if (action == 'restore') {
          unawaited(_handleRestoreTrashItem(item));
        } else if (action == 'delete_permanently') {
          unawaited(_handleDeleteTrashItemPermanently(item));
        }
      },
      itemBuilder: (ctx) => [
        if (item.canRestore)
          PopupMenuItem(
            value: 'restore',
            child: Row(
              children: [
                const Icon(Icons.restore_from_trash_rounded, size: 20),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.restoreFromTrash,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        if (item.canDeletePermanently)
          PopupMenuItem(
            value: 'delete_permanently',
            child: Row(
              children: [
                const Icon(
                  Icons.delete_forever_outlined,
                  size: 20,
                  color: Colors.red,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.deletePermanently,
                    style: const TextStyle(color: Colors.red),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildTrashContent(
    BuildContext context,
    FileExplorerState state, {
    double bottomPadding = 0,
    bool compactRow = false,
  }) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final baseRemote = state.trashBaseRemote ?? state.baseRemoteName ?? '';

    if (state.isLoading && state.trashItems.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              l10n.loadingFilesFromRemote(baseRemote),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.readingDirectory,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (state.error != null) {
      final errorType = CloudErrorType.fromError(state.error);
      final isAuth = errorType == CloudErrorType.authExpired;
      final accentColor = isAuth ? Colors.orange : Colors.red;

      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(errorType.icon, size: 32, color: accentColor),
              ),
              const SizedBox(height: 16),
              Text(
                errorType.localizedMessage(l10n),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              ExpandableErrorBox(
                error: state.error.toString(),
                accentColor: accentColor,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => ref.read(widget.provider.notifier).refresh(),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    final items = state.displayTrashItems;
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomPadding),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.delete_outline_rounded,
                size: 56,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 16),
              Text(
                state.searchQuery.isNotEmpty
                    ? l10n.noMatchingResults(state.searchQuery)
                    : l10n.trashEmptyMessage,
                style: TextStyle(
                  fontSize: 15,
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (state.viewMode == FileViewMode.list) {
      return ListView.separated(
        padding: EdgeInsets.only(bottom: bottomPadding),
        itemCount: items.length,
        separatorBuilder: (context, index) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = items[index];
          final subtitleParts = <String>[
            if (item.originalPath != null && item.originalPath!.isNotEmpty)
              item.originalPath!,
            item.isDir ? l10n.folder : _formatBytes(item.size),
            if (item.trashedTime != null || item.modTime != null)
              _formatDate(item.trashedTime ?? item.modTime),
          ];

          return ListTile(
            contentPadding: compactRow
                ? const EdgeInsets.symmetric(horizontal: 8)
                : null,
            horizontalTitleGap: compactRow ? 8 : null,
            leading: FileTypeIcon(
              fileName: item.name,
              isDir: item.isDir,
              size: compactRow ? 28 : 34,
            ),
            title: Text(
              item.name,
              style: TextStyle(
                fontWeight: item.isDir ? FontWeight.bold : FontWeight.normal,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              subtitleParts.join(' • '),
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: compactRow
                ? _buildTrashItemMenu(context, item)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (item.canRestore)
                        IconButton(
                          key: ValueKey('trash_restore_${item.id}'),
                          icon: const Icon(
                            Icons.restore_from_trash_rounded,
                            size: 20,
                          ),
                          tooltip: l10n.restoreFromTrash,
                          onPressed: () => _handleRestoreTrashItem(item),
                        ),
                      _buildTrashItemMenu(context, item),
                    ],
                  ),
          );
        },
      );
    }

    return GridView.builder(
      padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + bottomPadding),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.92,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return Card(
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(12.0),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FileTypeIcon(
                        fileName: item.name,
                        isDir: item.isDir,
                        size: 40,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        item.name,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              item.isDir ? FontWeight.bold : FontWeight.normal,
                        ),
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.isDir ? l10n.folder : _formatBytes(item.size),
                        style: TextStyle(
                          fontSize: 10,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 2,
                right: 2,
                child: _buildTrashItemMenu(context, item),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildContent(
    BuildContext context,
    FileExplorerState state,
    LongPressAction longPressAction, {
    double bottomPadding = 0,
    bool compactRow = false,
  }) {
    if (state.isSharedMode) {
      return _buildSharedContent(
        context,
        state,
        bottomPadding: bottomPadding,
        compactRow: compactRow,
      );
    }
    if (state.isTrashMode) {
      return _buildTrashContent(
        context,
        state,
        bottomPadding: bottomPadding,
        compactRow: compactRow,
      );
    }
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;

    if (state.currentRemote == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.cloud_off,
              size: 56,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.noCloudSelectedTitle,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.noCloudSelectedSubtitle,
              style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
            ),
          ],
        ),
      );
    }

    if (state.isLoading && state.items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              state.currentPath.isEmpty
                  ? l10n.loadingFilesFromRemote(state.currentRemote!)
                  : l10n.loadingFolder(p.basename(state.currentPath)),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.readingDirectory,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (state.error != null) {
      final errorType = CloudErrorType.fromError(state.error);
      final isAuth = errorType == CloudErrorType.authExpired;
      final accentColor = isAuth ? Colors.orange : Colors.red;

      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  errorType.icon,
                  size: 32,
                  color: accentColor,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                errorType.localizedMessage(l10n),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              ExpandableErrorBox(
                error: state.error.toString(),
                accentColor: accentColor,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () =>
                    ref.read(widget.provider.notifier).refresh(),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    final items = state.displayItems;
    final selectedItems =
        state.isSelectionMode ? state.selectedItems : const <CloudItem>[];

    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.folder_open_outlined,
              size: 56,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 16),
            Text(
              state.searchQuery.isNotEmpty
                  ? l10n.noMatchingResults(state.searchQuery)
                  : l10n.emptyFolder,
              style: TextStyle(fontSize: 15, color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    if (state.viewMode == FileViewMode.list) {
      return ListView.separated(
        padding: EdgeInsets.only(bottom: bottomPadding),
        itemCount: items.length,
        separatorBuilder: (context, index) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = items[index];
          final isSelected = state.selectedPaths.contains(item.path);

          final dragItems = isSelected && selectedItems.isNotEmpty
              ? selectedItems
              : [item];

          final dragData = PaneDragData(
            sourceRemote: state.currentRemote!,
            sourcePath: state.currentPath,
            items: dragItems,
            sourceProvider: widget.provider,
            isMove: longPressAction == LongPressAction.move,
          );

          final itemTile = FileContextMenuRegion(
            item: item,
            provider: widget.provider,
            oppositeProvider: widget.oppositeProvider,
            child: ListTile(
              contentPadding: compactRow
                  ? const EdgeInsets.symmetric(horizontal: 8)
                  : null,
              horizontalTitleGap: compactRow ? 8 : null,
              selected: isSelected,
              selectedTileColor:
                  colorScheme.primaryContainer.withValues(alpha: 0.35),
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.isSelectionMode) ...[
                    Checkbox(
                      value: isSelected,
                      onChanged: (_) {
                        ref
                            .read(widget.provider.notifier)
                            .toggleSelection(item.path);
                      },
                    ),
                    const SizedBox(width: 4),
                  ],
                  FileThumbnail(
                    remote: state.currentRemote ?? '',
                    currentPath: state.currentPath,
                    item: item,
                  ),
                ],
              ),
              title: Text(
                item.name,
                style: TextStyle(
                  fontWeight:
                      item.isDir ? FontWeight.bold : FontWeight.normal,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${item.isDir ? l10n.folder : _formatBytes(item.size)} • ${_formatDate(item.modTime)}',
                style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
              ),
              trailing: state.isSelectionMode
                  ? null
                  : _buildItemMenu(context, ref, item, state),
              onTap: () {
                if (state.isSelectionMode) {
                  ref
                      .read(widget.provider.notifier)
                      .toggleSelection(item.path);
                } else if (item.isDir) {
                  ref.read(widget.provider.notifier).navigateTo(item.path);
                } else {
                  _openItemOrQuickPeek(context, item, state, items);
                }
              },
            ),
          );

          final draggableItem = AdaptiveDraggable<PaneDragData>(
            data: dragData,
            touchDragEnabled: longPressAction == LongPressAction.move,
            feedback: _buildDragFeedback(dragData),
            childWhenDragging: Opacity(
              opacity: 0.4,
              child: itemTile,
            ),
            child: itemTile,
          );

          // If the item is a directory, wrap it with hover prefetch + DragTarget to allow dropping files into it
          if (item.isDir) {
            return _FolderHoverPrefetchRegion(
              folderKey: '${state.currentRemote}:${item.path}',
              onHoverIntent: () {
                ref
                    .read(widget.provider.notifier)
                    .prefetchFolderOnHover(item.path);
              },
              child: DragTarget<PaneDragData>(
                onWillAcceptWithDetails: (details) {
                  return details.data.sourceRemote != state.currentRemote ||
                      !details.data.items.any((i) => i.path == item.path);
                },
                onAcceptWithDetails: (details) {
                  _handleDroppedData(details.data, targetFolderPath: item.path);
                },
                builder: (context, candidateData, rejectedData) {
                  final isFolderHovered = candidateData.isNotEmpty;
                  return Material(
                    color: isFolderHovered
                        ? colorScheme.primary.withValues(alpha: 0.15)
                        : Colors.transparent,
                    child: draggableItem,
                  );
                },
              ),
            );
          }

          return draggableItem;
        },
      );
    }

    // Grid View
    final thumbnailMode = ref.watch(
      settingsProvider.select((s) => s.thumbnailMode),
    );
    final currentRemoteName = state.currentRemote ?? '';
    final accounts = ref.watch(cloudAccountsProvider).remotes;
    final currentRemoteType = accounts
        .where((r) => r.name == currentRemoteName)
        .firstOrNull
        ?.type
        .toLowerCase();

    return GridView.builder(
      padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + bottomPadding),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.92,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final isSelected = state.selectedPaths.contains(item.path);
        final showThumbnailCard = !item.isDir &&
            thumbnailMode != ThumbnailMode.off &&
            currentRemoteType != 'crypt' &&
            ThumbnailService.classifyFile(item) !=
                ThumbnailFileKind.unsupported;

        final dragItems = isSelected && selectedItems.isNotEmpty
            ? selectedItems
            : [item];

        final dragData = PaneDragData(
          sourceRemote: state.currentRemote!,
          sourcePath: state.currentPath,
          items: dragItems,
          sourceProvider: widget.provider,
          isMove: longPressAction == LongPressAction.move,
        );

        final gridCard = FileContextMenuRegion(
          item: item,
          provider: widget.provider,
          oppositeProvider: widget.oppositeProvider,
          child: Card(
            clipBehavior: Clip.antiAlias,
            color: isSelected
                ? colorScheme.primaryContainer.withValues(alpha: 0.35)
                : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: isSelected
                  ? BorderSide(color: colorScheme.primary, width: 2)
                  : BorderSide.none,
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                if (state.isSelectionMode) {
                  ref
                      .read(widget.provider.notifier)
                      .toggleSelection(item.path);
                } else if (item.isDir) {
                  ref.read(widget.provider.notifier).navigateTo(item.path);
                } else {
                  _openItemOrQuickPeek(context, item, state, items);
                }
              },
              child: Stack(
                children: [
                  if (showThumbnailCard)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: ColoredBox(
                            color: colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.35),
                            child: FileThumbnail(
                              remote: currentRemoteName,
                              currentPath: state.currentPath,
                              remoteType: currentRemoteType,
                              item: item,
                              style: FileThumbnailStyle.grid,
                              fallbackIconSize: 42,
                              borderRadius: 12,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.name,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.normal,
                                ),
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _formatBytes(item.size),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FileTypeIcon(
                              fileName: item.name,
                              isDir: item.isDir,
                              size: 42,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              item.name,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: item.isDir
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item.isDir
                                  ? l10n.folder
                                  : _formatBytes(item.size),
                              style: TextStyle(
                                fontSize: 10,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (state.isSelectionMode)
                    Positioned(
                      top: 4,
                      left: 4,
                      child: showThumbnailCard
                          ? DecoratedBox(
                              decoration: BoxDecoration(
                                color:
                                    colorScheme.surface.withValues(alpha: 0.82),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Checkbox(
                                value: isSelected,
                                onChanged: (_) {
                                  ref
                                      .read(widget.provider.notifier)
                                      .toggleSelection(item.path);
                                },
                              ),
                            )
                          : Checkbox(
                              value: isSelected,
                              onChanged: (_) {
                                ref
                                    .read(widget.provider.notifier)
                                    .toggleSelection(item.path);
                              },
                            ),
                    ),
                  if (!state.isSelectionMode)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: showThumbnailCard
                          ? DecoratedBox(
                              decoration: BoxDecoration(
                                color:
                                    colorScheme.surface.withValues(alpha: 0.78),
                                shape: BoxShape.circle,
                              ),
                              child: _buildItemMenu(context, ref, item, state),
                            )
                          : _buildItemMenu(context, ref, item, state),
                    ),
                ],
              ),
            ),
          ),
        );

        final draggableGrid = AdaptiveDraggable<PaneDragData>(
          data: dragData,
          touchDragEnabled: longPressAction == LongPressAction.move,
          feedback: _buildDragFeedback(dragData),
          childWhenDragging: Opacity(opacity: 0.4, child: gridCard),
          child: gridCard,
        );

        if (item.isDir) {
          return _FolderHoverPrefetchRegion(
            folderKey: '${state.currentRemote}:${item.path}',
            onHoverIntent: () {
              ref
                  .read(widget.provider.notifier)
                  .prefetchFolderOnHover(item.path);
            },
            child: DragTarget<PaneDragData>(
              onWillAcceptWithDetails: (details) {
                return details.data.sourceRemote != state.currentRemote ||
                    !details.data.items.any((i) => i.path == item.path);
              },
              onAcceptWithDetails: (details) {
                _handleDroppedData(details.data, targetFolderPath: item.path);
              },
              builder: (context, candidateData, rejectedData) {
                final isFolderHovered = candidateData.isNotEmpty;
                if (!isFolderHovered) {
                  return draggableGrid;
                }
                return DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: draggableGrid,
                );
              },
            ),
          );
        }

        return draggableGrid;
      },
    );
  }

  Widget _buildItemMenu(
    BuildContext context,
    WidgetRef ref,
    CloudItem item,
    FileExplorerState state,
  ) {
    final l10n = context.l10n;
    final currentRemote = state.currentRemote ?? '';
    final isPinned = currentRemote.isNotEmpty &&
        ref.read(favoritesProvider.notifier).isPinned(
              currentRemote,
              item.path,
              currentPath: state.currentPath,
            );
    final oppositeState = widget.oppositeProvider != null
        ? ref.read(widget.oppositeProvider!)
        : null;
    final hasOppositeRemote = oppositeState?.currentRemote != null &&
        oppositeState!.currentRemote!.trim().isNotEmpty &&
        !oppositeState.isSharedMode;
    final opener = ref.read(fileOpenerServiceProvider);
    final settings = ref.read(settingsProvider);
    final isLocal = opener.isLocalRemote(currentRemote);
    final currentRemoteType = opener.resolveRemoteType(currentRemote);
    final isWebAppEligible = !item.isDir &&
        (isLocal
            ? opener.isLocalWebAppCandidate(
                remote: currentRemote,
                item: item,
                currentPath: state.currentPath,
              )
            : FileOpenerService.isNativeWebAppEligible(
                remoteType: currentRemoteType,
                item: item,
              ));
    final openWebByDefault = isLocal
        ? settings.openLocalInNativeWebApps
        : settings.openInNativeWebApps;

    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, size: 18),
      tooltip: l10n.optionsForItem(item.name),
      onSelected: (action) =>
          _handleItemAction(context, ref, item, state, action),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'select',
          child: ListTile(
            leading: const Icon(Icons.check_circle_outline),
            title: Text(l10n.select),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        if (!item.isDir) ...[
          if (isWebAppEligible && openWebByDefault) ...[
            PopupMenuItem(
              value: 'open_web',
              child: ListTile(
                leading: const Icon(Icons.open_in_browser_rounded),
                title: Text(l10n.openInWebApp),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: 'open_local',
              child: ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: Text(
                  isLocal ? l10n.openWithSystemApp : l10n.downloadAndOpenLocally,
                ),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ] else ...[
            PopupMenuItem(
              value: 'open_with',
              child: ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: Text(l10n.openWithSystemApp),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            if (isWebAppEligible)
              PopupMenuItem(
                value: 'open_web',
                child: ListTile(
                  leading: const Icon(Icons.open_in_browser_rounded),
                  title: Text(l10n.openInWebApp),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
          ],
          PopupMenuItem(
            value: 'download',
            child: ListTile(
              leading: const Icon(Icons.download_outlined),
              title: Text(l10n.downloadToLocal),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
        if (currentRemote.isNotEmpty)
          PopupMenuItem(
            value: 'toggle_favorite',
            child: ListTile(
              leading: Icon(
                isPinned ? Icons.push_pin : Icons.push_pin_outlined,
              ),
              title: Text(isPinned ? l10n.unpinFromHome : l10n.pinToHome),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        PopupMenuItem(
          value: 'share_link',
          child: ListTile(
            leading: const Icon(Icons.share_outlined),
            title: Text(l10n.createShareLink),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        if (hasOppositeRemote) ...[
          PopupMenuItem(
            value: 'copy_to_opposite',
            child: ListTile(
              leading: const Icon(Icons.drive_file_move_rtl_outlined),
              title: Text(l10n.copyToRemote(oppositeState.currentRemote!)),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
          PopupMenuItem(
            value: 'move_to_opposite',
            child: ListTile(
              leading: const Icon(Icons.drive_file_move_outlined),
              title: Text(l10n.moveToRemote(oppositeState.currentRemote!)),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
        PopupMenuItem(
          value: 'copy',
          child: ListTile(
            leading: const Icon(Icons.copy_rounded),
            title: Text(l10n.copy),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'cut',
          child: ListTile(
            leading: const Icon(Icons.cut_rounded),
            title: Text(l10n.cut),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'rename',
          child: ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: Text(l10n.rename),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'copy_path',
          child: ListTile(
            leading: const Icon(Icons.content_copy_outlined),
            title: Text(l10n.copyPath),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'info',
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(l10n.info),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.red),
            title: Text(l10n.delete, style: const TextStyle(color: Colors.red)),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  void _handleItemAction(
    BuildContext context,
    WidgetRef ref,
    CloudItem item,
    FileExplorerState state,
    String action,
  ) async {
    final l10n = context.l10n;
    final currentRemote = state.currentRemote ?? '';
    final oppositeState = widget.oppositeProvider != null
        ? ref.read(widget.oppositeProvider!)
        : null;

    switch (action) {
      case 'select':
        ref.read(widget.provider.notifier).toggleSelection(item.path);
      case 'open_with':
        await FileOpenerService.openCloudItemWithProgressDialog(
          context: context,
          opener: ref.read(fileOpenerServiceProvider),
          item: item,
          remote: state.currentRemote,
          currentPath: state.currentPath,
        );
      case 'open_local':
        await FileOpenerService.openCloudItemWithProgressDialog(
          context: context,
          opener: ref.read(fileOpenerServiceProvider),
          item: item,
          remote: state.currentRemote,
          currentPath: state.currentPath,
          forceLocal: true,
        );
      case 'open_web':
        await ref.read(fileOpenerServiceProvider).openInWebApp(
              context: context,
              remote: currentRemote,
              item: item,
              currentPath: state.currentPath,
              showErrorSnackbar: true,
            );
      case 'download':
        _handleBatchDownload(state.copyWith(selectedPaths: {item.path}));
      case 'toggle_favorite':
        final pinned = await ref.read(favoritesProvider.notifier).toggleFavorite(
              remote: currentRemote,
              item: item,
              currentPath: state.currentPath,
            );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                pinned
                    ? l10n.pinnedToHomeFeedback(item.name)
                    : l10n.unpinnedFromHomeFeedback(item.name),
              ),
            ),
          );
        }
      case 'share_link':
        final fullSrcPath = resolveRemoteItemPath(item.path, state.currentPath);
        final messenger = ScaffoldMessenger.of(context);
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n.generatingShareLink(item.name)),
            duration: const Duration(seconds: 2),
          ),
        );
        try {
          final link = await ref
              .read(rcloneServiceProvider)
              .createPublicLink(remote: currentRemote, filePath: fullSrcPath);
          if (context.mounted && link.isNotEmpty) {
            await ShareLinkDialog.show(context, item: item, link: link);
          }
        } catch (e) {
          if (context.mounted) {
            messenger.showSnackBar(
              SnackBar(content: Text(l10n.errorPublicLink(e.toString()))),
            );
          }
        }
      case 'copy_to_opposite':
        if (oppositeState?.currentRemote != null) {
          final messenger = ScaffoldMessenger.of(context);
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                l10n.transferBatchStarted(
                  l10n.copyAction,
                  1,
                  oppositeState!.currentRemote!,
                ),
              ),
              duration: const Duration(seconds: 2),
            ),
          );
          await ref.read(widget.provider.notifier).transferItemsDirectly(
                items: [item],
                dstRemote: oppositeState.currentRemote!,
                dstPath: oppositeState.currentPath,
              );
        }
      case 'move_to_opposite':
        if (oppositeState?.currentRemote != null) {
          final messenger = ScaffoldMessenger.of(context);
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                l10n.transferBatchStarted(
                  l10n.moveAction,
                  1,
                  oppositeState!.currentRemote!,
                ),
              ),
              duration: const Duration(seconds: 2),
            ),
          );
          await ref.read(widget.provider.notifier).transferItemsDirectly(
                items: [item],
                dstRemote: oppositeState.currentRemote!,
                dstPath: oppositeState.currentPath,
                isMove: true,
              );
        }
      case 'copy':
        ref.read(clipboardProvider.notifier).copy(item, currentRemote);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.itemCopiedToClipboard(item.name))),
        );
      case 'cut':
        ref.read(clipboardProvider.notifier).cut(item, currentRemote);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.itemCutToClipboard(item.name))),
        );
      case 'rename':
        final renamed = await showDialog<String>(
          context: context,
          builder: (ctx) => _TextPromptDialog(
            title: item.isDir ? l10n.renameFolderTitle : l10n.renameFileTitle,
            labelText: l10n.newNameLabel,
            confirmLabel: l10n.rename,
            initialText: item.name,
          ),
        );
        if (!mounted || renamed == null) return;
        final trimmed = renamed.trim();
        if (trimmed.isNotEmpty && trimmed != item.name) {
          try {
            await ref.read(widget.provider.notifier).renameItem(item, trimmed);
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(l10n.errorRenaming(e.toString()))),
              );
            }
          }
        }
      case 'copy_path':
        await Clipboard.setData(ClipboardData(text: item.path));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.pathCopiedToClipboard)),
          );
        }
      case 'info':
        _showItemInfoDialog(context, item);
      case 'delete':
        unawaited(
          _confirmAndDeleteItems(
            state,
            [item],
            clearSelectionAfter: false,
          ),
        );
    }
  }

  Widget _buildSharedContent(
    BuildContext context,
    FileExplorerState state, {
    double bottomPadding = 0,
    bool compactRow = false,
  }) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final baseRemote = state.sharedBaseRemote ?? '';
    final sharedTitle = l10n.sharedRemoteTitle(baseRemote);

    if (state.isLoading && state.sharedItems.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              state.sharedBreadcrumbs.isEmpty
                  ? l10n.loadingFilesFromRemote(sharedTitle)
                  : l10n.loadingFolder(state.sharedBreadcrumbs.last.label),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.readingDirectory,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (state.error != null) {
      final errorType = CloudErrorType.fromError(state.error);
      final isAuth = errorType == CloudErrorType.authExpired;
      final accentColor = isAuth ? Colors.orange : Colors.red;

      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(errorType.icon, size: 32, color: accentColor),
              ),
              const SizedBox(height: 16),
              Text(
                errorType.localizedMessage(l10n),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              ExpandableErrorBox(
                error: state.error.toString(),
                accentColor: accentColor,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () =>
                    ref.read(widget.provider.notifier).refresh(),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    final items = state.displaySharedItems;
    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.people_outline,
              size: 56,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 16),
            Text(
              state.searchQuery.isNotEmpty
                  ? l10n.noMatchingResults(state.searchQuery)
                  : l10n.sharedEmptyFolder,
              style: TextStyle(
                fontSize: 15,
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    final virtualRemote = state.currentRemote ?? SharedRemoteKey.forRemote(baseRemote);
    final accounts = ref.watch(cloudAccountsProvider).remotes;
    final baseRemoteType = accounts
        .where((r) => r.name == baseRemote)
        .firstOrNull
        ?.type
        .toLowerCase();

    void handleTap(SharedItem item) {
      if (item.isDir) {
        final hasDropboxSharedLink = item.remoteDriveId
                ?.trim()
                .toLowerCase()
                .startsWith('https://') ??
            false;
        if (item.remoteType == 'dropbox' &&
            !item.isMounted &&
            !hasDropboxSharedLink &&
            item.webUrl != null) {
          final uri = Uri.tryParse(item.webUrl!);
          if (uri != null) {
            unawaited(UrlUtils.openWebUrl(uri));
            return;
          }
        }
        unawaited(ref.read(widget.provider.notifier).openSharedFolder(item));
      } else {
        _openSharedItemOrQuickPeek(context, item, items, baseRemoteType);
      }
    }

    if (state.viewMode == FileViewMode.list) {
      return ListView.separated(
        padding: EdgeInsets.only(bottom: bottomPadding),
        itemCount: items.length,
        separatorBuilder: (context, index) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = items[index];
          final cloudView = item.toCloudItem();
          final subtitleParts = <String>[
            if (compactRow)
              item.canWrite ? l10n.sharedEditorBadge : l10n.sharedViewerBadge,
            if (item.sharedBy != null && item.sharedBy!.isNotEmpty)
              l10n.sharedByUser(item.sharedBy!),
            item.isDir ? l10n.folder : _formatBytes(item.size),
            _formatDate(item.modTime ?? item.sharedTime),
          ];

          return GestureDetector(
            onSecondaryTapDown: (details) {
              _showSharedContextMenu(context, item, details.globalPosition);
            },
            child: ListTile(
              contentPadding: compactRow
                  ? const EdgeInsets.symmetric(horizontal: 8)
                  : null,
              horizontalTitleGap: compactRow ? 8 : null,
              leading: FileThumbnail(
                remote: virtualRemote,
                remoteType: item.remoteType.isNotEmpty
                    ? item.remoteType
                    : baseRemoteType,
                item: cloudView,
              ),
              title: compactRow
                  ? Text(
                      item.name,
                      style: TextStyle(
                        fontWeight:
                            item.isDir ? FontWeight.bold : FontWeight.normal,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            style: TextStyle(
                              fontWeight: item.isDir
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _buildSharedRoleChip(context, item.canWrite),
                      ],
                    ),
              subtitle: Text(
                subtitleParts.join(' • '),
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _buildSharedItemMenu(context, item),
              onTap: () => handleTap(item),
            ),
          );
        },
      );
    }

    final thumbnailMode = ref.watch(
      settingsProvider.select((s) => s.thumbnailMode),
    );

    return GridView.builder(
      padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + bottomPadding),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.90,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final cloudView = item.toCloudItem();
        final resolvedType =
            item.remoteType.isNotEmpty ? item.remoteType : baseRemoteType;
        final showThumbnailCard = !item.isDir &&
            thumbnailMode != ThumbnailMode.off &&
            ThumbnailService.classifyFile(cloudView) !=
                ThumbnailFileKind.unsupported;

        return GestureDetector(
          onSecondaryTapDown: (details) {
            _showSharedContextMenu(context, item, details.globalPosition);
          },
          child: Card(
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => handleTap(item),
              child: Stack(
                children: [
                  if (showThumbnailCard)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: ColoredBox(
                            color: colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.35),
                            child: FileThumbnail(
                              remote: virtualRemote,
                              remoteType: resolvedType,
                              item: cloudView,
                              style: FileThumbnailStyle.grid,
                              fallbackIconSize: 42,
                              borderRadius: 12,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.name,
                                style: const TextStyle(fontSize: 12),
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.sharedBy ?? _formatBytes(item.size),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FileTypeIcon(
                              fileName: item.name,
                              isDir: item.isDir,
                              size: 42,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              item.name,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: item.isDir
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item.sharedBy ??
                                  (item.isDir
                                      ? l10n.folder
                                      : _formatBytes(item.size)),
                              style: TextStyle(
                                fontSize: 10,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: showThumbnailCard
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              color:
                                  colorScheme.surface.withValues(alpha: 0.78),
                              shape: BoxShape.circle,
                            ),
                            child: _buildSharedItemMenu(context, item),
                          )
                        : _buildSharedItemMenu(context, item),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openItemOrQuickPeek(
    BuildContext context,
    CloudItem item,
    FileExplorerState state,
    List<CloudItem> visibleItems,
  ) {
    final opener = ref.read(fileOpenerServiceProvider);
    final currentRemote = state.currentRemote ?? '';
    final settings = ref.read(settingsProvider);
    final remoteType = opener.resolveRemoteType(currentRemote);
    final mediaType = FileOpenerService.classifyQuickPeekMedia(
      item,
      remoteType: remoteType,
    );

    if (mediaType != null &&
        currentRemote.isNotEmpty &&
        settings.quickPeekEnabledTypes.contains(mediaType)) {
      final isLocal = opener.isLocalRemote(currentRemote);
      final displaySource = ref
              .read(deviceMountsProvider)
              .findByRemoteName(currentRemote)
              ?.label ??
          currentRemote;
      final oppositeState = widget.oppositeProvider != null
          ? ref.read(widget.oppositeProvider!)
          : null;
      final hasWritableOpposite = oppositeState?.currentRemote != null &&
          oppositeState!.currentRemote!.trim().isNotEmpty &&
          !oppositeState.isSharedMode;

      final Future<void> Function(QuickPeekEntry)? copyOppositeCb =
          hasWritableOpposite
          ? (entry) async {
              await ref
                  .read(widget.provider.notifier)
                  .transferItemsDirectly(
                    items: [entry.item],
                    dstRemote: oppositeState.currentRemote!,
                    dstPath: oppositeState.currentPath,
                  );
            }
          : null;

      // Unified Google Photos-style Photo + Video carousel for the current folder only
      final folderMedia = visibleItems.where((candidate) {
        final t = FileOpenerService.classifyQuickPeekMedia(
          candidate,
          remoteType: remoteType,
        );
        return (t == QuickPeekMediaType.photos ||
                t == QuickPeekMediaType.videos) &&
            settings.quickPeekEnabledTypes.contains(t);
      }).toList(growable: false);

      final initialIndex = folderMedia.indexWhere((c) => c.path == item.path);
      if (folderMedia.isNotEmpty && initialIndex >= 0) {
        final entries = folderMedia
            .map(
              (candidate) => PhotoQuickPeekEntry.fromCloudItem(
                item: candidate,
                remote: currentRemote,
                currentPath: state.currentPath,
                remoteType: remoteType,
                displaySourceName: displaySource,
                isLocal: isLocal,
              ),
            )
            .toList(growable: false);

        unawaited(
          PhotoQuickPeekScreen.open(
            context,
            entries: entries,
            initialIndex: initialIndex,
            enableCopyToClipboard: true,
            oppositeRemoteName:
                hasWritableOpposite ? oppositeState.currentRemote : null,
            onCopyToOppositePane: copyOppositeCb,
            onRenameEntry: (entry, newName) async {
              await ref
                  .read(widget.provider.notifier)
                  .renameItem(entry.item, newName);
              return ref
                  .read(widget.provider)
                  .items
                  .where((i) => i.name == newName)
                  .firstOrNull;
            },
            onDeleteEntry: (entry) async {
              await ref.read(widget.provider.notifier).deleteItem(entry.item);
            },
          ),
        );
        return;
      }
    }

    unawaited(
      FileOpenerService.openCloudItemWithProgressDialog(
        context: context,
        opener: opener,
        item: item,
        remote: state.currentRemote,
        currentPath: state.currentPath,
      ),
    );
  }

  void _openSharedItemOrQuickPeek(
    BuildContext context,
    SharedItem item,
    List<SharedItem> visibleItems,
    String? baseRemoteType,
  ) {
    final opener = ref.read(fileOpenerServiceProvider);
    final settings = ref.read(settingsProvider);

    SharedItem normalizeType(SharedItem raw) {
      if (raw.remoteType.isNotEmpty || (baseRemoteType ?? '').isEmpty) {
        return raw;
      }
      return SharedItem(
        remote: raw.remote,
        remoteType: baseRemoteType!,
        id: raw.id,
        remoteDriveId: raw.remoteDriveId,
        name: raw.name,
        path: raw.path,
        isDir: raw.isDir,
        size: raw.size,
        modTime: raw.modTime,
        sharedTime: raw.sharedTime,
        mimeType: raw.mimeType,
        sharedBy: raw.sharedBy,
        sharedByEmail: raw.sharedByEmail,
        webUrl: raw.webUrl,
        canWrite: raw.canWrite,
        isMounted: raw.isMounted,
        isGoogleNativeDoc: raw.isGoogleNativeDoc,
        resourceKey: raw.resourceKey,
      );
    }

    final normalizedTarget = normalizeType(item);
    final mediaType =
        FileOpenerService.classifyQuickPeekSharedMedia(normalizedTarget);
    if (mediaType != null &&
        settings.quickPeekEnabledTypes.contains(mediaType)) {
      final folderMedia = visibleItems.map(normalizeType).where((candidate) {
        final t = FileOpenerService.classifyQuickPeekSharedMedia(candidate);
        return (t == QuickPeekMediaType.photos ||
                t == QuickPeekMediaType.videos) &&
            settings.quickPeekEnabledTypes.contains(t);
      }).toList(growable: false);
      final initialIndex = folderMedia.indexWhere(
        (c) =>
            (c.id.isNotEmpty && c.id == normalizedTarget.id) ||
            c.effectiveStoragePath == normalizedTarget.effectiveStoragePath,
      );
      if (folderMedia.isNotEmpty && initialIndex >= 0) {
        final entries = folderMedia
            .map(
              (media) => PhotoQuickPeekEntry.fromSharedItem(
                sharedItem: media,
              ),
            )
            .toList(growable: false);
        unawaited(
          PhotoQuickPeekScreen.open(
            context,
            entries: entries,
            initialIndex: initialIndex,
          ),
        );
        return;
      }
    }

    unawaited(
      FileOpenerService.openSharedItemWithProgressDialog(
        context: context,
        opener: opener,
        item: normalizedTarget,
      ),
    );
  }

  Widget _buildSharedRoleChip(BuildContext context, bool canWrite) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final color = canWrite ? colorScheme.primary : colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        canWrite ? l10n.sharedEditorBadge : l10n.sharedViewerBadge,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  List<PopupMenuEntry<String>> _buildSharedMenuItems(
    BuildContext context,
    SharedItem item,
  ) {
    final l10n = context.l10n;
    final isPinned = ref.read(favoritesProvider.notifier).isSharedPinned(item);
    final openInNativeWebApps = ref.read(settingsProvider).openInNativeWebApps;
    final opener = ref.read(fileOpenerServiceProvider);
    final resolvedType = item.remoteType.isNotEmpty
        ? item.remoteType
        : opener.resolveRemoteType(item.remote);
    final isWebAppEligible = !item.isDir &&
        FileOpenerService.isNativeWebAppEligible(
          remoteType: resolvedType,
          item: item.toCloudItem(),
        );
    final oppositeState = widget.oppositeProvider != null
        ? ref.read(widget.oppositeProvider!)
        : null;
    final hasWritableOpposite = oppositeState?.currentRemote != null &&
        oppositeState!.currentRemote!.trim().isNotEmpty &&
        !oppositeState.isSharedMode;

    return [
      if (!item.isDir) ...[
        if (isWebAppEligible && openInNativeWebApps) ...[
          PopupMenuItem(
            value: 'open_web',
            child: ListTile(
              leading: const Icon(Icons.open_in_browser_rounded),
              title: Text(l10n.openInWebApp),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
          if (item.supportsDirectDownload)
            PopupMenuItem(
              value: 'open_local',
              child: ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: Text(l10n.downloadAndOpenLocally),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
        ] else ...[
          if (item.supportsDirectDownload)
            PopupMenuItem(
              value: 'open_local',
              child: ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: Text(l10n.openWithSystemApp),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          if (isWebAppEligible)
            PopupMenuItem(
              value: 'open_web',
              child: ListTile(
                leading: const Icon(Icons.open_in_browser_rounded),
                title: Text(l10n.openInWebApp),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
        ],
        if (item.supportsDirectDownload) ...[
          PopupMenuItem(
            value: 'download',
            child: ListTile(
              leading: const Icon(Icons.download_outlined),
              title: Text(l10n.downloadToLocal),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
          PopupMenuItem(
            value: 'copy_to_cloud',
            child: ListTile(
              leading: const Icon(Icons.cloud_upload_outlined),
              title: Text(l10n.copyToMyCloud),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
          if (hasWritableOpposite)
            PopupMenuItem(
              value: 'copy_to_opposite',
              child: ListTile(
                leading: const Icon(Icons.drive_file_move_rtl_outlined),
                title: Text(l10n.copyToRemote(oppositeState.currentRemote!)),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
        ],
      ],
      PopupMenuItem(
        value: 'toggle_favorite',
        child: ListTile(
          leading: Icon(
            isPinned ? Icons.push_pin : Icons.push_pin_outlined,
          ),
          title: Text(isPinned ? l10n.unpinFromHome : l10n.pinToHome),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      if (item.webUrl != null && item.webUrl!.isNotEmpty)
        PopupMenuItem(
          value: 'open_browser',
          child: ListTile(
            leading: const Icon(Icons.public_rounded),
            title: Text(l10n.openInBrowser),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      PopupMenuItem(
        value: 'info',
        child: ListTile(
          leading: const Icon(Icons.info_outline),
          title: Text(l10n.info),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    ];
  }

  Widget _buildSharedItemMenu(BuildContext context, SharedItem item) {
    final l10n = context.l10n;
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, size: 18),
      tooltip: l10n.optionsForItem(item.name),
      onSelected: (action) => _handleSharedItemAction(context, item, action),
      itemBuilder: (ctx) => _buildSharedMenuItems(ctx, item),
    );
  }

  void _showSharedContextMenu(
    BuildContext context,
    SharedItem item,
    Offset globalPosition,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: _buildSharedMenuItems(context, item),
    );
    if (action != null && context.mounted) {
      await _handleSharedItemAction(context, item, action);
    }
  }

  Future<void> _handleSharedItemAction(
    BuildContext context,
    SharedItem item,
    String action,
  ) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case 'open_web':
        await ref.read(fileOpenerServiceProvider).openInWebApp(
              context: context,
              remote: item.virtualRemote,
              item: item.toCloudItem(),
              directWebUrl: item.webUrl,
              showErrorSnackbar: true,
            );
      case 'open_local':
        await FileOpenerService.openSharedItemWithProgressDialog(
          context: context,
          opener: ref.read(fileOpenerServiceProvider),
          item: item,
          forceLocal: true,
        );
      case 'open_browser':
        final uri = item.webUrl != null ? Uri.tryParse(item.webUrl!) : null;
        if (uri != null) {
          await UrlUtils.openWebUrl(uri);
        }
      case 'download':
        try {
          final job = await ref
              .read(transferProvider.notifier)
              .downloadSharedItem(item);
          if (context.mounted) {
            messenger.showSnackBar(
              SnackBar(content: Text(l10n.downloadStartedSavedTo(job.dstPath))),
            );
          }
        } catch (e) {
          if (context.mounted) {
            messenger.showSnackBar(
              SnackBar(content: Text(l10n.errorStartingDownload(e.toString()))),
            );
          }
        }
      case 'copy_to_cloud':
        await SharedCopyToCloudDialog.show(context, ref, item: item);
      case 'copy_to_opposite':
        final opp = widget.oppositeProvider != null
            ? ref.read(widget.oppositeProvider!)
            : null;
        if (opp?.currentRemote != null && !opp!.isSharedMode) {
          try {
            await ref.read(transferProvider.notifier).copySharedItemToCloud(
                  item: item,
                  dstRemote: opp.currentRemote!,
                  dstPath: opp.currentPath,
                );
            if (context.mounted) {
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    l10n.copyToMyCloudStarted(
                      item.effectiveDownloadName,
                      opp.currentRemote!,
                    ),
                  ),
                ),
              );
            }
          } catch (e) {
            if (context.mounted) {
              messenger.showSnackBar(
                SnackBar(content: Text(l10n.errorTransferring(e.toString()))),
              );
            }
          }
        }
      case 'toggle_favorite':
        final pinned = await ref
            .read(favoritesProvider.notifier)
            .toggleSharedFavorite(item);
        if (context.mounted) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                pinned
                    ? l10n.pinnedToHomeFeedback(item.name)
                    : l10n.unpinnedFromHomeFeedback(item.name),
              ),
            ),
          );
        }
      case 'info':
        _showSharedItemInfoDialog(context, item);
    }
  }

  void _showSharedItemInfoDialog(BuildContext context, SharedItem item) {
    final l10n = context.l10n;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(item.isDir ? Icons.folder : Icons.insert_drive_file),
            const SizedBox(width: 8),
            Expanded(child: Text(item.name, overflow: TextOverflow.ellipsis)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item.sharedBy != null && item.sharedBy!.isNotEmpty) ...[
              Text(
                item.sharedByEmail != null && item.sharedByEmail!.isNotEmpty
                    ? '${l10n.sharedByUser(item.sharedBy!)} (${item.sharedByEmail})'
                    : l10n.sharedByUser(item.sharedBy!),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              l10n.itemDetailsType(
                item.isDir ? l10n.folder : (item.mimeType ?? l10n.file),
              ),
            ),
            const SizedBox(height: 8),
            _buildSharedRoleChip(ctx, item.canWrite),
            if (!item.isDir && item.size > 0) ...[
              const SizedBox(height: 8),
              Text(l10n.itemDetailsSize(_formatBytes(item.size))),
            ],
            if (item.modTime != null || item.sharedTime != null) ...[
              const SizedBox(height: 8),
              Text(
                l10n.itemDetailsModified(
                  _formatDate(item.modTime ?? item.sharedTime),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }

  void _showItemInfoDialog(BuildContext context, CloudItem item) {
    final l10n = context.l10n;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(item.isDir ? Icons.folder : Icons.insert_drive_file),
            const SizedBox(width: 8),
            Expanded(child: Text(item.name, overflow: TextOverflow.ellipsis)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.itemDetailsPath(item.path)),
            const SizedBox(height: 8),
            Text(l10n.itemDetailsType(item.isDir ? l10n.folder : (item.mimeType ?? l10n.file))),
            if (!item.isDir) ...[
              const SizedBox(height: 8),
              Text(l10n.itemDetailsSize(_formatBytes(item.size))),
            ],
            if (item.modTime != null) ...[
              const SizedBox(height: 8),
              Text(l10n.itemDetailsModified(_formatDate(item.modTime))),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }
}

/// Debounces desktop pointer hover over a directory tile (~120 ms) before
/// triggering elevated-priority speculative folder prefetching.
class _FolderHoverPrefetchRegion extends StatefulWidget {
  const _FolderHoverPrefetchRegion({
    required this.folderKey,
    required this.onHoverIntent,
    required this.child,
  });

  final String folderKey;
  final VoidCallback onHoverIntent;
  final Widget child;

  @override
  State<_FolderHoverPrefetchRegion> createState() =>
      _FolderHoverPrefetchRegionState();
}

class _FolderHoverPrefetchRegionState
    extends State<_FolderHoverPrefetchRegion> {
  static const Duration _hoverDelay = Duration(milliseconds: 120);
  Timer? _timer;

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer(_hoverDelay, () {
      if (mounted) {
        widget.onHoverIntent();
      }
    });
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void didUpdateWidget(covariant _FolderHoverPrefetchRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.folderKey != widget.folderKey) {
      _cancelTimer();
    }
  }

  @override
  void dispose() {
    _cancelTimer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (event) {
        if (event.buttons == 0) {
          _startTimer();
        }
      },
      onExit: (_) => _cancelTimer(),
      child: widget.child,
    );
  }
}

/// Reusable text-input dialog that owns and properly disposes its
/// [TextEditingController].
class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.labelText,
    required this.confirmLabel,
    this.initialText = '',
  });

  final String title;
  final String labelText;
  final String confirmLabel;
  final String initialText;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: widget.labelText,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
