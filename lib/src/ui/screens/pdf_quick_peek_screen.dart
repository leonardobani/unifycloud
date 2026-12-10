import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/cloud_models.dart';
import '../../models/quick_peek_models.dart';
import '../../providers/clipboard_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transfer_provider.dart';
import '../../services/file_opener_service.dart';
import '../../services/quick_peek_pdf_service.dart';
import '../../services/rclone_service.dart';
import '../../utils/url_utils.dart';
import '../theme/app_theme.dart';
import '../widgets/share_link_dialog.dart';
import '../widgets/shared_copy_to_cloud_dialog.dart';

/// Dedicated multi-page in-app PDF QuickPeek reader.
///
/// Renders crisp pages via native OS backends (Android `PdfRenderer`, Linux
/// `dlopen` Poppler+Cairo or `pdftoppm`/`gs` fallback) with a bounded 6-page RAM
/// LRU cache, smooth vertical scrolling, pinch-to-zoom (`1x–4x`), page-jump pill,
/// collapsible bottom page thumbnail rail, Rotate 90°, Info sheet, and full
/// Crypt E2E vault volatile cleanup.
class PdfQuickPeekScreen extends ConsumerStatefulWidget {
  const PdfQuickPeekScreen({
    super.key,
    required this.entry,
    this.onDeleteEntry,
    this.onRenameEntry,
    this.onOpenContainingFolder,
    this.onCopyToOppositePane,
    this.oppositeRemoteName,
    this.enableCopyToClipboard = false,
  });

  final QuickPeekEntry entry;
  final Future<void> Function(QuickPeekEntry entry)? onDeleteEntry;
  final Future<CloudItem?> Function(QuickPeekEntry entry, String newName)?
      onRenameEntry;
  final VoidCallback? onOpenContainingFolder;
  final Future<void> Function(QuickPeekEntry entry)? onCopyToOppositePane;
  final String? oppositeRemoteName;
  final bool enableCopyToClipboard;

  static Future<void> open(
    BuildContext context, {
    required QuickPeekEntry entry,
    Future<void> Function(QuickPeekEntry entry)? onDeleteEntry,
    Future<CloudItem?> Function(QuickPeekEntry entry, String newName)?
        onRenameEntry,
    VoidCallback? onOpenContainingFolder,
    Future<void> Function(QuickPeekEntry entry)? onCopyToOppositePane,
    String? oppositeRemoteName,
    bool enableCopyToClipboard = false,
  }) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (ctx, anim, _) => PdfQuickPeekScreen(
          entry: entry,
          onDeleteEntry: onDeleteEntry,
          onRenameEntry: onRenameEntry,
          onOpenContainingFolder: onOpenContainingFolder,
          onCopyToOppositePane: onCopyToOppositePane,
          oppositeRemoteName: oppositeRemoteName,
          enableCopyToClipboard: enableCopyToClipboard,
        ),
        transitionsBuilder: (ctx, anim, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
          child: child,
        ),
      ),
    );
  }

  @override
  ConsumerState<PdfQuickPeekScreen> createState() => _PdfQuickPeekScreenState();
}

enum _PdfLoadState { loading, ready, passwordRequired, unavailable, error }

class _PdfQuickPeekScreenState extends ConsumerState<PdfQuickPeekScreen> {
  final ScrollController _scrollController = ScrollController();
  final ScrollController _railController = ScrollController();
  final TransformationController _transformController =
      TransformationController();
  final FocusNode _focusNode = FocusNode();
  final PreviewFetchCancellationToken _cancelToken =
      PreviewFetchCancellationToken();

  late QuickPeekEntry _entry;
  _PdfLoadState _loadState = _PdfLoadState.loading;
  String? _errorMessage;
  File? _localFile;
  QuickPeekPdfSession? _session;

  int _currentPage = 0;
  int _quarterTurns = 0;
  bool _hudVisible = true;
  bool _isZoomed = false;
  bool _isMutating = false;

  @override
  void initState() {
    super.initState();
    _entry = widget.entry;
    _transformController.addListener(_onTransformChanged);
    _scrollController.addListener(_onScrollChanged);
    unawaited(_loadPdf());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    unawaited(_cancelToken.cancel());
    _transformController.removeListener(_onTransformChanged);
    _scrollController.removeListener(_onScrollChanged);
    _transformController.dispose();
    _scrollController.dispose();
    _railController.dispose();
    _focusNode.dispose();
    unawaited(_session?.close());
    if (_entry.isCryptVault) {
      unawaited(ref.read(fileOpenerServiceProvider).clearVaultPreviews());
    }
    super.dispose();
  }

  void _onTransformChanged() {
    final zoomed = _transformController.value.getMaxScaleOnAxis() > 1.02;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _onScrollChanged() {
    final sess = _session;
    if (sess == null || sess.document.pageCount <= 1) return;
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    if (maxScroll <= 0) return;
    final frac = (_scrollController.offset / maxScroll).clamp(0.0, 1.0);
    final approx =
        (frac * (sess.document.pageCount - 1)).round().clamp(0, sess.document.pageCount - 1);
    if (approx != _currentPage && mounted) {
      setState(() => _currentPage = approx);
    }
  }

  Future<void> _loadPdf() async {
    if (mounted) {
      setState(() {
        _loadState = _PdfLoadState.loading;
        _errorMessage = null;
      });
    }
    try {
      final opener = ref.read(fileOpenerServiceProvider);
      final file = await opener.fetchPreviewFile(
        item: _entry.item,
        remote: _entry.remote,
        currentPath: _entry.currentPath,
        sharedItem: _entry.sharedItem,
        cancelToken: _cancelToken,
      );
      if (!mounted || _cancelToken.isCancelled) return;
      if (file == null || !await file.exists()) {
        setState(() {
          _loadState = _PdfLoadState.error;
          _errorMessage = 'Unable to download PDF';
        });
        return;
      }
      _localFile = file;

      final backend = ref.read(quickPeekPdfBackendProvider);
      final doc = await backend.openDocument(file.path);
      if (!mounted) {
        unawaited(backend.closeDocument(doc));
        return;
      }
      final session = QuickPeekPdfSession(backend: backend, document: doc);
      setState(() {
        _session = session;
        _currentPage = 0;
        _loadState = _PdfLoadState.ready;
      });
    } on QuickPeekPdfPasswordRequiredException {
      if (mounted) {
        setState(() => _loadState = _PdfLoadState.passwordRequired);
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code == 'UNAVAILABLE') {
        setState(() => _loadState = _PdfLoadState.unavailable);
      } else {
        setState(() {
          _loadState = _PdfLoadState.error;
          _errorMessage = e.message ?? e.code;
        });
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() => _loadState = _PdfLoadState.unavailable);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadState = _PdfLoadState.error;
          _errorMessage = e.toString();
        });
      }
    }
  }

  void _jumpToPage(int pageIndex) {
    final sess = _session;
    if (sess == null || sess.document.pageCount <= 0) return;
    final clamped = pageIndex.clamp(0, sess.document.pageCount - 1);
    setState(() => _currentPage = clamped);
    if (_scrollController.hasClients && sess.document.pageCount > 1) {
      final maxScroll = _scrollController.position.maxScrollExtent;
      final target = (clamped / (sess.document.pageCount - 1)) * maxScroll;
      unawaited(
        _scrollController.animateTo(
          target.clamp(0.0, maxScroll),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  Future<void> _showJumpToPageDialog() async {
    final sess = _session;
    if (sess == null || sess.document.pageCount <= 1) return;
    final l10n = context.l10n;
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => _PdfJumpToPageDialog(
        initialPage: _currentPage + 1,
        pageCount: sess.document.pageCount,
        title: l10n.quickPeekPdfJumpTitle,
        hintText: l10n.quickPeekPdfJumpHint(sess.document.pageCount),
        cancelLabel: l10n.cancel,
        confirmLabel: l10n.open,
      ),
    );
    if (selected != null && mounted) {
      _jumpToPage(selected - 1);
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR) {
      setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyI) {
      _showInfoSheet();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyG) {
      unawaited(_showJumpToPageDialog());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.arrowRight) {
      _jumpToPage(_currentPage + 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.arrowLeft) {
      _jumpToPage(_currentPage - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _jumpToPage(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end && _session != null) {
      _jumpToPage(_session!.document.pageCount - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      _transformController.value = Matrix4.identity();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete && _entry.canDelete) {
      unawaited(_handleDelete());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _showSnack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(16, 0, 16, _hudVisible ? 136.0 : 20.0),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _handleOpenInSystemApp() async {
    final opener = ref.read(fileOpenerServiceProvider);
    if (_localFile != null && await _localFile!.exists()) {
      if (!mounted) return;
      await opener.openLocalFileWithSystemApp(
        context: context,
        file: _localFile!,
        item: _entry.item,
      );
      return;
    }
    if (!mounted) return;
    if (_entry.sharedItem != null) {
      await FileOpenerService.openSharedItemWithProgressDialog(
        context: context,
        opener: opener,
        item: _entry.sharedItem!,
        forceLocal: true,
      );
    } else {
      await FileOpenerService.openCloudItemWithProgressDialog(
        context: context,
        opener: opener,
        item: _entry.item,
        remote: _entry.remote,
        currentPath: _entry.currentPath,
        forceLocal: true,
      );
    }
  }

  Future<void> _handleTogglePin() async {
    final l10n = context.l10n;
    final notifier = ref.read(favoritesProvider.notifier);
    final pinned = _entry.sharedItem != null
        ? await notifier.toggleSharedFavorite(_entry.sharedItem!)
        : await notifier.toggleFavorite(
            remote: _entry.remote,
            item: _entry.item,
            currentPath: _entry.currentPath,
          );
    _showSnack(
      pinned
          ? l10n.pinnedToHomeFeedback(_entry.item.name)
          : l10n.unpinnedFromHomeFeedback(_entry.item.name),
    );
  }

  Future<void> _handleDownload() async {
    if (!_entry.canDownload) return;
    final l10n = context.l10n;
    try {
      final transfers = ref.read(transferProvider.notifier);
      final job = _entry.sharedItem != null
          ? await transfers.downloadSharedItem(_entry.sharedItem!)
          : await transfers.downloadFile(
              srcRemote: _entry.remote,
              srcPath: _entry.canonicalPath,
            );
      _showSnack(l10n.downloadStartedSavedTo(job.dstPath));
    } catch (e) {
      _showSnack(l10n.errorStartingDownload(e.toString()));
    }
  }

  Future<void> _handleShare() async {
    if (!_entry.canShareLink) return;
    final l10n = context.l10n;
    if (_entry.isShared) {
      if (_entry.webUrl != null && _entry.webUrl!.isNotEmpty) {
        await ShareLinkDialog.show(context, item: _entry.item, link: _entry.webUrl!);
      }
      return;
    }
    _showSnack(l10n.generatingShareLink(_entry.item.name));
    try {
      final link = await ref.read(rcloneServiceProvider).createPublicLink(
            remote: _entry.remote,
            filePath: _entry.canonicalPath,
          );
      if (mounted && link.isNotEmpty) {
        await ShareLinkDialog.show(context, item: _entry.item, link: link);
      }
    } catch (e) {
      _showSnack(l10n.errorPublicLink(e.toString()));
    }
  }

  Future<void> _handleDelete() async {
    if (!_entry.canDelete || _isMutating) return;
    final l10n = context.l10n;
    if (ref.read(settingsProvider).confirmDelete) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.deleteSingleFileTitle),
          content: Text(l10n.deleteSingleItemPrompt(_entry.item.name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const ValueKey('quick_peek_pdf_confirm_delete'),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.delete),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _isMutating = true);
    try {
      if (widget.onDeleteEntry != null) {
        await widget.onDeleteEntry!(_entry);
      } else {
        await ref.read(rcloneServiceProvider).deleteFile(
              remote: _entry.remote,
              filePath: _entry.canonicalPath,
            );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _showSnack(l10n.errorDeleting(e.toString()));
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  void _showInfoSheet() {
    final l10n = context.l10n;
    final pageCount = _session?.document.pageCount;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 520),
        builder: (ctx) {
          final theme = Theme.of(ctx);
          final cs = theme.colorScheme;
          final providerColor =
              AppTheme.getProviderColor(_entry.remoteType ?? '');
          return Padding(
            key: const ValueKey('quick_peek_pdf_info_sheet'),
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _entry.item.name,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: providerColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _entry.displaySourceName ?? _entry.remote,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: providerColor,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.folder_outlined, color: cs.onSurfaceVariant),
                  title: Text(l10n.quickPeekPathLabel),
                  subtitle: Text(_entry.canonicalPath),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    tooltip: l10n.quickPeekCopyPath,
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: _entry.canonicalPath),
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      _showSnack(l10n.quickPeekPathCopied);
                    },
                  ),
                ),
                if (pageCount != null && pageCount > 0)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.menu_book_outlined, color: cs.onSurfaceVariant),
                    title: Text(l10n.quickPeekPdfPagesLabel),
                    subtitle: Text('$pageCount'),
                  ),
                if (_entry.item.size > 0)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.data_usage_rounded, color: cs.onSurfaceVariant),
                    title: Text(l10n.quickPeekSizeLabel),
                    subtitle: Text(StorageQuota.formatBytes(_entry.item.size)),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    ref.watch(favoritesProvider);
    final favNotifier = ref.read(favoritesProvider.notifier);
    final isPinned = _entry.sharedItem != null
        ? favNotifier.isSharedPinned(_entry.sharedItem!)
        : favNotifier.isPinned(
            _entry.remote,
            _entry.item.path,
            currentPath: _entry.currentPath,
          );
    final pageCount = _session?.document.pageCount ?? 0;
    final showRail =
        _loadState == _PdfLoadState.ready && pageCount >= 2 && _hudVisible && !_isZoomed;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: const Color(0xFF121212),
        body: Stack(
          children: [
            Positioned.fill(
              child: _buildBody(context),
            ),

            // Top HUD bar
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedOpacity(
                opacity: _hudVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !_hudVisible,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.85),
                          Colors.black.withValues(alpha: 0.4),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              key: const ValueKey('quick_peek_pdf_close'),
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                color: Colors.white,
                              ),
                              tooltip: l10n.close,
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _entry.item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    pageCount > 0
                                        ? '${l10n.quickPeekPdfPageIndicator(_currentPage + 1, pageCount)} • ${_entry.displaySourceName ?? _entry.remote}'
                                        : (_entry.displaySourceName ??
                                            _entry.remote),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (pageCount >= 2)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Material(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(16),
                                  child: InkWell(
                                    key: const ValueKey(
                                      'quick_peek_pdf_page_pill',
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: _showJumpToPageDialog,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      child: Text(
                                        '${_currentPage + 1} / $pageCount',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            IconButton(
                              key: const ValueKey(
                                'quick_peek_pdf_rotate_button',
                              ),
                              icon: const Icon(
                                Icons.rotate_right_rounded,
                                color: Colors.white,
                              ),
                              tooltip: l10n.quickPeekRotateTooltip,
                              onPressed: () => setState(
                                () => _quarterTurns = (_quarterTurns + 1) % 4,
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('quick_peek_pdf_info_button'),
                              icon: const Icon(
                                Icons.info_outline,
                                color: Colors.white,
                              ),
                              onPressed: _showInfoSheet,
                            ),
                            PopupMenuButton<String>(
                              key: const ValueKey('quick_peek_pdf_overflow'),
                              icon: const Icon(
                                Icons.more_vert,
                                color: Colors.white,
                              ),
                              onSelected: (val) async {
                                switch (val) {
                                  case 'open_system':
                                    await _handleOpenInSystemApp();
                                  case 'open_folder':
                                    Navigator.of(context).pop();
                                    widget.onOpenContainingFolder?.call();
                                  case 'copy_clipboard':
                                    ref
                                        .read(clipboardProvider.notifier)
                                        .copy(_entry.item, _entry.remote);
                                    _showSnack(
                                      l10n.itemCopiedToClipboard(
                                        _entry.item.name,
                                      ),
                                    );
                                  case 'copy_opposite':
                                    await widget.onCopyToOppositePane
                                        ?.call(_entry);
                                  case 'open_browser':
                                    final u = _entry.webUrl;
                                    if (u != null) {
                                      final uri = Uri.tryParse(u);
                                      if (uri != null &&
                                          UrlUtils.isValidWebUrl(uri)) {
                                        await UrlUtils.openWebUrl(uri);
                                      }
                                    }
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'open_system',
                                  child: ListTile(
                                    leading: const Icon(Icons.open_in_new_rounded),
                                    title: Text(l10n.openWithSystemApp),
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                                if (widget.onOpenContainingFolder != null)
                                  PopupMenuItem(
                                    value: 'open_folder',
                                    child: ListTile(
                                      leading: const Icon(
                                        Icons.folder_open_rounded,
                                      ),
                                      title: Text(
                                        l10n.quickPeekOpenContainingFolder,
                                      ),
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                  ),
                                if (widget.enableCopyToClipboard &&
                                    !_entry.isShared)
                                  PopupMenuItem(
                                    value: 'copy_clipboard',
                                    child: ListTile(
                                      leading: const Icon(Icons.copy_rounded),
                                      title: Text(l10n.quickPeekCopyToClipboard),
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                  ),
                                if (widget.onCopyToOppositePane != null &&
                                    widget.oppositeRemoteName != null &&
                                    !_entry.isShared)
                                  PopupMenuItem(
                                    value: 'copy_opposite',
                                    child: ListTile(
                                      leading: const Icon(
                                        Icons.drive_file_move_rtl_outlined,
                                      ),
                                      title: Text(
                                        l10n.copyToRemote(
                                          widget.oppositeRemoteName!,
                                        ),
                                      ),
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                  ),
                                if (_entry.webUrl != null &&
                                    _entry.webUrl!.isNotEmpty)
                                  PopupMenuItem(
                                    value: 'open_browser',
                                    child: ListTile(
                                      leading: const Icon(
                                        Icons.open_in_browser_rounded,
                                      ),
                                      title: Text(l10n.openInBrowser),
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Bottom HUD: Page thumbnail rail + context-aware action bar
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedOpacity(
                opacity: _hudVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !_hudVisible,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.86),
                          Colors.black.withValues(alpha: 0.48),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showRail) _buildPageRail(pageCount),
                          _buildBottomBar(context, isPinned),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final l10n = context.l10n;
    switch (_loadState) {
      case _PdfLoadState.loading:
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _hudVisible = !_hudVisible),
          child: const Center(
            child: CircularProgressIndicator(color: Colors.white),
          ),
        );
      case _PdfLoadState.passwordRequired:
        return _buildFallbackCard(
          key: const ValueKey('quick_peek_pdf_password_card'),
          icon: Icons.lock_outline_rounded,
          title: l10n.quickPeekPdfPasswordTitle,
          description: l10n.quickPeekPdfPasswordDesc,
        );
      case _PdfLoadState.unavailable:
        return _buildFallbackCard(
          key: const ValueKey('quick_peek_pdf_unavailable_card'),
          icon: Icons.picture_as_pdf_outlined,
          title: l10n.quickPeekPdfUnavailableTitle,
          description: l10n.quickPeekUnsupportedDesc,
        );
      case _PdfLoadState.error:
        return _buildFallbackCard(
          key: const ValueKey('quick_peek_pdf_error_card'),
          icon: Icons.error_outline_rounded,
          title: l10n.quickPeekPdfUnavailableTitle,
          description: _errorMessage ?? l10n.quickPeekUnsupportedDesc,
          showRetry: true,
        );
      case _PdfLoadState.ready:
        final sess = _session!;
        return GestureDetector(
          onTap: () => setState(() => _hudVisible = !_hudVisible),
          onDoubleTap: () {
            if (_isZoomed) {
              _transformController.value = Matrix4.identity();
            } else {
              _transformController.value = Matrix4.identity()
                ..scaleByDouble(2.0, 2.0, 1.0, 1.0);
            }
          },
          child: InteractiveViewer(
            transformationController: _transformController,
            minScale: 1.0,
            maxScale: 4.0,
            child: ListView.builder(
              key: const ValueKey('quick_peek_pdf_page_list'),
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(12, 88, 12, 152),
              itemCount: sess.document.pageCount,
              itemBuilder: (ctx, index) {
                final sz = index < sess.document.pageSizes.length
                    ? sess.document.pageSizes[index]
                    : (width: 612.0, height: 792.0);
                final aspect = math.max(0.25, sz.width / math.max(1.0, sz.height));
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 880),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AnimatedRotation(
                        turns: _quarterTurns * 0.25,
                        duration: const Duration(milliseconds: 200),
                        child: _PdfPageTile(
                          session: sess,
                          pageIndex: index,
                          aspectRatio: aspect,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
    }
  }

  Widget _buildFallbackCard({
    required Key key,
    required IconData icon,
    required String title,
    required String description,
    bool showRetry = false,
  }) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        key: key,
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 56, color: Colors.white70),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                description,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  if (showRetry)
                    FilledButton.tonalIcon(
                      onPressed: _loadPdf,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(l10n.retry),
                    ),
                  FilledButton.icon(
                    onPressed: _handleOpenInSystemApp,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(l10n.openWithSystemApp),
                  ),
                  if (_entry.canDownload)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white38),
                      ),
                      onPressed: _handleDownload,
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: Text(l10n.download),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPageRail(int pageCount) {
    return SizedBox(
      key: const ValueKey('quick_peek_pdf_rail'),
      height: 52,
      child: ListView.builder(
        controller: _railController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        itemCount: pageCount,
        itemBuilder: (ctx, index) {
          final isSelected = index == _currentPage;
          return GestureDetector(
            key: ValueKey('quick_peek_pdf_rail_item_$index'),
            onTap: () => _jumpToPage(index),
            child: Container(
              width: 38,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: isSelected ? Colors.white : Colors.white12,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isSelected ? Colors.white : Colors.white30,
                  width: isSelected ? 2 : 1,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  color: isSelected ? Colors.black : Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context, bool isPinned) {
    final l10n = context.l10n;
    final buttons = <Widget>[
      _PdfActionBtn(
        key: const ValueKey('quick_peek_pdf_pin_button'),
        icon: isPinned ? Icons.push_pin : Icons.push_pin_outlined,
        label: isPinned ? l10n.unpinFromHome : l10n.pinToHome,
        highlighted: isPinned,
        onPressed: _handleTogglePin,
      ),
      if (_entry.canDownload)
        _PdfActionBtn(
          key: const ValueKey('quick_peek_pdf_download_button'),
          icon: Icons.download_outlined,
          label: l10n.download,
          onPressed: _handleDownload,
        ),
      if (_entry.isShared && _entry.canDownload && _entry.sharedItem != null)
        _PdfActionBtn(
          key: const ValueKey('quick_peek_pdf_copy_cloud_button'),
          icon: Icons.cloud_upload_outlined,
          label: l10n.copyToMyCloud,
          onPressed: () => SharedCopyToCloudDialog.show(
            context,
            ref,
            item: _entry.sharedItem!,
          ),
        ),
      if (_entry.canShareLink && (!_entry.isShared || _entry.webUrl != null))
        _PdfActionBtn(
          key: const ValueKey('quick_peek_pdf_share_button'),
          icon: Icons.share_outlined,
          label: l10n.createShareLink,
          onPressed: _handleShare,
        ),
      if (!_entry.isShared)
        _PdfActionBtn(
          key: const ValueKey('quick_peek_pdf_open_button'),
          icon: Icons.open_in_new_rounded,
          label: l10n.open,
          onPressed: _handleOpenInSystemApp,
        ),
      if (_entry.canDelete)
        _PdfActionBtn(
          key: const ValueKey('quick_peek_pdf_delete_button'),
          icon: Icons.delete_outline_rounded,
          label: l10n.delete,
          destructive: true,
          onPressed: _isMutating ? null : _handleDelete,
        ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: buttons.map((b) => Expanded(child: b)).toList(),
          ),
        ),
      ),
    );
  }
}

class _PdfPageTile extends StatefulWidget {
  const _PdfPageTile({
    required this.session,
    required this.pageIndex,
    required this.aspectRatio,
  });

  final QuickPeekPdfSession session;
  final int pageIndex;
  final double aspectRatio;

  @override
  State<_PdfPageTile> createState() => _PdfPageTileState();
}

class _PdfPageTileState extends State<_PdfPageTile> {
  Uint8List? _bytes;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _PdfPageTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageIndex != widget.pageIndex ||
        oldWidget.session != widget.session) {
      _bytes = null;
      _failed = false;
      _load();
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    if (_failed && mounted) {
      setState(() => _failed = false);
    }
    try {
      final rendered = await widget.session.renderPage(
        widget.pageIndex,
        targetWidthPx: 1152,
      );
      if (!mounted) return;
      if (rendered != null && rendered.isNotEmpty) {
        setState(() {
          _bytes = rendered;
          _failed = false;
        });
      } else {
        setState(() => _failed = true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _failed = true);
      }
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: widget.aspectRatio,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: _bytes != null
            ? Image.memory(
                _bytes!,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              )
            : _failed
                ? Center(
                    key: ValueKey('quick_peek_pdf_page_error_${widget.pageIndex}'),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.broken_image_outlined,
                          size: 32,
                          color: Colors.black45,
                        ),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: Text(context.l10n.retry),
                        ),
                      ],
                    ),
                  )
                : const Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
      ),
    );
  }
}

class _PdfActionBtn extends StatelessWidget {
  const _PdfActionBtn({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.highlighted = false,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool highlighted;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final fg = destructive
        ? Colors.redAccent.shade100
        : highlighted
            ? Theme.of(context).colorScheme.primaryContainer
            : Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: fg),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

class _PdfJumpToPageDialog extends StatefulWidget {
  final int initialPage;
  final int pageCount;
  final String title;
  final String hintText;
  final String cancelLabel;
  final String confirmLabel;

  const _PdfJumpToPageDialog({
    required this.initialPage,
    required this.pageCount,
    required this.title,
    required this.hintText,
    required this.cancelLabel,
    required this.confirmLabel,
  });

  @override
  State<_PdfJumpToPageDialog> createState() => _PdfJumpToPageDialogState();
}

class _PdfJumpToPageDialogState extends State<_PdfJumpToPageDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: '${widget.initialPage}');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('quick_peek_pdf_jump_input'),
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          hintText: widget.hintText,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (v) {
          final parsed = int.tryParse(v.trim());
          Navigator.of(context).pop(parsed);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          key: const ValueKey('quick_peek_pdf_jump_confirm'),
          onPressed: () {
            final parsed = int.tryParse(_ctrl.text.trim());
            Navigator.of(context).pop(parsed);
          },
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
