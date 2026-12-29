import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/cloud_models.dart';
import '../../models/settings_models.dart';
import '../../providers/clipboard_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/file_explorer_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transfer_provider.dart';
import '../../services/file_opener_service.dart';
import '../../services/rclone_service.dart';
import '../../utils/file_format_utils.dart';
import 'share_link_dialog.dart';

/// Wraps a file or folder tile with context menu support (Desktop right-click & Mobile long-press).
class FileContextMenuRegion extends ConsumerWidget {

  const FileContextMenuRegion({
    super.key,
    required this.item,
    required this.child,
    this.provider,
    this.oppositeProvider,
  });
  final CloudItem item;
  final Widget child;
  final NotifierProvider<FileExplorerNotifier, FileExplorerState>? provider;
  final NotifierProvider<FileExplorerNotifier, FileExplorerState>? oppositeProvider;

  NotifierProvider<FileExplorerNotifier, FileExplorerState> get _provider =>
      provider ?? fileExplorerProvider;

  String _formatBytes(int bytes) => FileFormatUtils.formatBytes(
        bytes,
        nonPositivePlaceholder: '0 B',
      );

  void _showContextMenu(BuildContext context, WidgetRef ref, Offset globalPosition) async {
    final l10n = context.l10n;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final explorerState = ref.read(_provider);
    final currentRemoteForMenu = explorerState.currentRemote ?? '';
    final isPinned = currentRemoteForMenu.isNotEmpty &&
        ref.read(favoritesProvider.notifier).isPinned(
              currentRemoteForMenu,
              item.path,
              currentPath: explorerState.currentPath,
            );

    final oppositeState = oppositeProvider != null ? ref.read(oppositeProvider!) : null;
    final hasOppositeRemote = oppositeState?.currentRemote != null &&
        oppositeState!.currentRemote!.trim().isNotEmpty &&
        !oppositeState.isSpecialSection;

    final opener = ref.read(fileOpenerServiceProvider);
    final settings = ref.read(settingsProvider);
    var isLocal = false;
    try {
      isLocal = opener.isLocalRemote(currentRemoteForMenu);
    } catch (_) {
      isLocal = false;
    }
    String? currentRemoteType;
    try {
      currentRemoteType = opener.resolveRemoteType(currentRemoteForMenu);
    } catch (_) {
      currentRemoteType = null;
    }
    var isWebAppEligible = false;
    if (!item.isDir) {
      if (isLocal) {
        try {
          isWebAppEligible = opener.isLocalWebAppCandidate(
            remote: currentRemoteForMenu,
            item: item,
            currentPath: explorerState.currentPath,
          );
        } catch (_) {
          isWebAppEligible = false;
        }
      } else {
        isWebAppEligible = FileOpenerService.isNativeWebAppEligible(
          remoteType: currentRemoteType,
          item: item,
        );
      }
    }
    final isLinkOnlyDriveItem = !isLocal &&
        !item.isDir &&
        currentRemoteType == 'drive' &&
        FileOpenerService.isCloudLinkItem(item);
    final openWebByDefault = isLinkOnlyDriveItem ||
        (isLocal
            ? settings.openLocalInNativeWebApps
            : settings.openInNativeWebApps);

    final result = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: [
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
        if (currentRemoteForMenu.isNotEmpty)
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
        const PopupMenuDivider(),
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

    if (!context.mounted || result == null) return;

    final currentRemote = ref.read(_provider).currentRemote ?? '';

    switch (result) {
      case 'select':
        ref.read(_provider.notifier).toggleSelection(item.path);
      case 'open_with':
        await FileOpenerService.openCloudItemWithProgressDialog(
          context: context,
          opener: ref.read(fileOpenerServiceProvider),
          item: item,
          remote: ref.read(_provider).currentRemote,
          currentPath: ref.read(_provider).currentPath,
        );
      case 'open_local':
        await FileOpenerService.openCloudItemWithProgressDialog(
          context: context,
          opener: ref.read(fileOpenerServiceProvider),
          item: item,
          remote: ref.read(_provider).currentRemote,
          currentPath: ref.read(_provider).currentPath,
          forceLocal: true,
        );
      case 'open_web':
        await ref.read(fileOpenerServiceProvider).openInWebApp(
              context: context,
              remote: currentRemote,
              item: item,
              currentPath: ref.read(_provider).currentPath,
              showErrorSnackbar: true,
            );
      case 'copy_to_opposite':
        _handleDirectTransfer(context, ref, isMove: false);
      case 'move_to_opposite':
        _handleDirectTransfer(context, ref, isMove: true);
      case 'download':
        _handleDownload(context, ref, currentRemote);
      case 'toggle_favorite':
        final pinned = await ref.read(favoritesProvider.notifier).toggleFavorite(
              remote: currentRemote,
              item: item,
              currentPath: ref.read(_provider).currentPath,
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
        _handleShareLink(context, ref, currentRemote);
      case 'copy':
        ref.read(clipboardProvider.notifier).copy(
              item,
              currentRemote,
              currentPath: ref.read(_provider).currentPath,
            );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.itemCopiedToClipboard(item.name))),
        );
      case 'cut':
        ref.read(clipboardProvider.notifier).cut(
              item,
              currentRemote,
              currentPath: ref.read(_provider).currentPath,
            );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.itemCutToClipboard(item.name))),
        );
      case 'rename':
        _handleRename(context, ref);
      case 'copy_path':
        await Clipboard.setData(ClipboardData(text: item.path));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.pathCopiedToClipboard)),
          );
        }
      case 'info':
        _showInfoDialog(context);
      case 'delete':
        _handleDelete(context, ref);
    }
  }

  void _handleDirectTransfer(
    BuildContext context,
    WidgetRef ref, {
    required bool isMove,
  }) async {
    if (oppositeProvider == null) return;
    final l10n = context.l10n;
    final srcState = ref.read(_provider);
    final dstState = ref.read(oppositeProvider!);
    final srcRemote = srcState.currentRemote ?? '';
    final dstRemote = dstState.currentRemote ?? '';
    if (srcRemote.isEmpty || dstRemote.isEmpty) return;

    final messenger = ScaffoldMessenger.of(context);
    final actionLabel = isMove ? l10n.moveAction : l10n.copyAction;
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.transferBatchStarted(actionLabel, 1, dstRemote)),
        duration: const Duration(seconds: 2),
      ),
    );

    try {
      await ref.read(_provider.notifier).transferItemsDirectly(
            items: [item],
            dstRemote: dstRemote,
            dstPath: dstState.currentPath,
            isMove: isMove,
          );
      await ref.read(oppositeProvider!.notifier).refresh();
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.errorTransferring(e.toString()))),
      );
    }
  }

  void _handleDownload(BuildContext context, WidgetRef ref, String currentRemote) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final currentPath = ref.read(_provider).currentPath;
    final fullSrcPath = resolveRemoteItemPath(item.path, currentPath);

    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(l10n.downloadingSingleItem(item.name))),
          ],
        ),
        duration: const Duration(seconds: 2),
      ),
    );

    try {
      final job = await ref.read(transferProvider.notifier).downloadFile(
            srcRemote: currentRemote,
            srcPath: fullSrcPath,
            fileId: item.id,
            remoteDriveId: item.remoteDriveId,
            mimeType: item.mimeType,
            webUrl: item.webUrl,
          );
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.downloadStartedSavedTo(job.dstPath)),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.errorStartingDownload(e.toString()))),
      );
    }
  }

  void _handleShareLink(BuildContext context, WidgetRef ref, String currentRemote) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final currentPath = ref.read(_provider).currentPath;
    final fullSrcPath = resolveRemoteItemPath(item.path, currentPath);

    if (currentRemote.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.noCloudSelected)),
      );
      return;
    }

    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(l10n.generatingShareLink(item.name))),
          ],
        ),
        duration: const Duration(seconds: 2),
      ),
    );

    try {
      final link = await ref.read(rcloneServiceProvider).createPublicLink(
            remote: currentRemote,
            filePath: fullSrcPath,
          );

      if (!context.mounted) return;

      if (link.trim().isEmpty) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.noLinkReturnedByProvider)),
        );
        return;
      }

      await ShareLinkDialog.show(context, item: item, link: link);
    } catch (e) {
      if (!context.mounted) return;
      final errorStr = e.toString();
      final msg = errorStr.contains("doesn't support public links") ||
              errorStr.contains('not supported')
          ? l10n.publicLinksNotSupported
          : l10n.errorCreatingShareLink(e.toString());
      messenger.showSnackBar(
        SnackBar(content: Text(msg)),
      );
    }
  }

  void _handleRename(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => _RenameItemDialog(
        title: item.isDir ? l10n.renameFolderTitle : l10n.renameFileTitle,
        initialName: item.name,
      ),
    );

    if (newName != null && newName.isNotEmpty && newName != item.name) {
      try {
        await ref.read(_provider.notifier).renameItem(item, newName);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.errorRenaming(e.toString()))),
          );
        }
      }
    }
  }

  void _handleDelete(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmDelete = ref.read(settingsProvider).confirmDelete;
    var confirmed = !confirmDelete;

    if (confirmDelete) {
      confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(
                item.isDir
                    ? l10n.deleteSingleFolderTitle
                    : l10n.deleteSingleFileTitle,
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
          ) ??
          false;
    }

    if (confirmed) {
      final srcState = ref.read(_provider);
      final srcRemote = srcState.currentRemote ?? '';
      final srcPath = srcState.currentPath;
      try {
        await ref.read(_provider.notifier).deleteItem(item);
        if (oppositeProvider != null && srcRemote.isNotEmpty) {
          final opp = ref.read(oppositeProvider!);
          if (opp.currentRemote == srcRemote) {
            final oppPath = opp.currentPath;
            final deletedPath = resolveRemoteItemPath(item.path, srcPath);
            if (oppPath == srcPath ||
                (item.isDir &&
                    (oppPath == deletedPath ||
                        oppPath.startsWith('$deletedPath/')))) {
              await ref.read(oppositeProvider!.notifier).refresh();
            }
          }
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
  }

  void _showInfoDialog(BuildContext context) {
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
              Text(l10n.itemDetailsSizeWithBytes(_formatBytes(item.size), item.size)),
            ],
            if (item.modTime != null) ...[
              const SizedBox(height: 8),
              Text(l10n.itemDetailsModified(item.modTime!.toLocal().toString().split('.')[0])),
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

  void _handleLongPress(
    BuildContext context,
    WidgetRef ref,
    LongPressAction action,
    Offset globalPosition,
  ) {
    switch (action) {
      case LongPressAction.select:
        ref.read(_provider.notifier).toggleSelection(item.path);
      case LongPressAction.move:
        // Touch drag-and-drop is handled by AdaptiveDraggable when enabled.
        break;
      case LongPressAction.contextMenu:
        _showContextMenu(context, ref, globalPosition);
      case LongPressAction.cut:
        final explorerState = ref.read(_provider);
        final currentRemote = explorerState.currentRemote ?? '';
        if (currentRemote.isEmpty) return;
        ref.read(clipboardProvider.notifier).cut(
              item,
              currentRemote,
              currentPath: explorerState.currentPath,
            );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.itemCutToClipboard(item.name))),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final longPressAction =
        ref.watch(settingsProvider.select((s) => s.longPressAction));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (details) {
        _showContextMenu(context, ref, details.globalPosition);
      },
      onLongPressStart: (details) {
        _handleLongPress(context, ref, longPressAction, details.globalPosition);
      },
      child: child,
    );
  }
}

class _RenameItemDialog extends StatefulWidget {
  const _RenameItemDialog({
    required this.title,
    required this.initialName,
  });

  final String title;
  final String initialName;

  @override
  State<_RenameItemDialog> createState() => _RenameItemDialogState();
}

class _RenameItemDialogState extends State<_RenameItemDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: l10n.newNameLabel,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => Navigator.of(context).pop(_controller.text.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(l10n.rename),
        ),
      ],
    );
  }
}
