import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../l10n/l10n_extension.dart';
import '../../models/cloud_models.dart';
import '../../models/quick_peek_models.dart';
import '../../models/settings_models.dart';
import '../../providers/clipboard_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transfer_provider.dart';
import '../../services/file_opener_service.dart';
import '../../services/quick_peek_loader.dart';
import '../../services/quick_peek_video_service.dart';
import '../../services/rclone_service.dart';
import '../../services/thumbnail_service.dart';
import '../../utils/url_utils.dart';
import '../theme/app_theme.dart';
import '../widgets/file_thumbnail.dart';
import '../widgets/share_link_dialog.dart';
import '../widgets/shared_copy_to_cloud_dialog.dart';

/// Google Photos-style full-screen in-app photo viewer for UnifyCloud.
///
/// Supports pinch-to-zoom (`1x–5x`), animated double-tap zoom (`1x <-> 2.5x`),
/// swipe-down-to-dismiss, single-tap HUD toggle, 90° view rotation, bottom
/// filmstrip scrubber (for multi-photo folders), desktop keyboard & hover controls,
/// live photo info sheet, and context-aware safe actions across Normal Clouds,
/// Local Disks, Shared with Me, Resolved Cloud Links, and Crypt E2E Vaults.
class PhotoQuickPeekScreen extends ConsumerStatefulWidget {
  const PhotoQuickPeekScreen({
    super.key,
    required this.entries,
    this.initialIndex = 0,
    this.onDeleteEntry,
    this.onRenameEntry,
    this.onOpenContainingFolder,
    this.onCopyToOppositePane,
    this.oppositeRemoteName,
    this.enableCopyToClipboard = false,
    this.loaderOverride,
  });

  final List<PhotoQuickPeekEntry> entries;
  final int initialIndex;
  final Future<void> Function(PhotoQuickPeekEntry entry)? onDeleteEntry;
  final Future<CloudItem?> Function(
    PhotoQuickPeekEntry entry,
    String newName,
  )? onRenameEntry;
  final VoidCallback? onOpenContainingFolder;
  final Future<void> Function(PhotoQuickPeekEntry entry)? onCopyToOppositePane;
  final String? oppositeRemoteName;
  final bool enableCopyToClipboard;
  final QuickPeekLoader? loaderOverride;

  /// Pushes [PhotoQuickPeekScreen] as an immersive translucent dark route so
  /// swipe-down-to-dismiss smoothly fades back to the underlying screen.
  static Future<void> open(
    BuildContext context, {
    required List<PhotoQuickPeekEntry> entries,
    int initialIndex = 0,
    Future<void> Function(PhotoQuickPeekEntry entry)? onDeleteEntry,
    Future<CloudItem?> Function(
      PhotoQuickPeekEntry entry,
      String newName,
    )? onRenameEntry,
    VoidCallback? onOpenContainingFolder,
    Future<void> Function(PhotoQuickPeekEntry entry)? onCopyToOppositePane,
    String? oppositeRemoteName,
    bool enableCopyToClipboard = false,
    QuickPeekLoader? loaderOverride,
  }) {
    if (entries.isEmpty) return Future<void>.value();
    final safeIndex = initialIndex.clamp(0, entries.length - 1);
    return Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (ctx, animation, secondaryAnimation) =>
            PhotoQuickPeekScreen(
          entries: entries,
          initialIndex: safeIndex,
          onDeleteEntry: onDeleteEntry,
          onRenameEntry: onRenameEntry,
          onOpenContainingFolder: onOpenContainingFolder,
          onCopyToOppositePane: onCopyToOppositePane,
          oppositeRemoteName: oppositeRemoteName,
          enableCopyToClipboard: enableCopyToClipboard,
          loaderOverride: loaderOverride,
        ),
        transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: child,
          );
        },
      ),
    );
  }

  @override
  ConsumerState<PhotoQuickPeekScreen> createState() =>
      _PhotoQuickPeekScreenState();
}

class _PhotoQuickPeekScreenState extends ConsumerState<PhotoQuickPeekScreen> {
  static const double _filmstripItemWidth = 54.0;
  static const double _dismissThresholdPx = 110.0;
  static const double _dismissVelocityPxPerSec = 650.0;

  late final QuickPeekLoader _loader;
  late final bool _ownsLoader;
  late final List<PhotoQuickPeekEntry> _entries;
  late final PageController _pageController;
  final ScrollController _filmstripController = ScrollController();
  final FocusNode _keyboardFocusNode = FocusNode();

  final Map<String, PhotoQuickPeekLoadResult> _results = {};
  final Set<String> _upgradingKeys = {};
  final Set<String> _inFlightKeys = {};
  final Map<String, Size> _decodedDimensions = {};
  final Map<String, int> _quarterTurns = {};
  final Map<String, GlobalKey<_InteractivePhotoPageState>> _pageKeys = {};
  final Map<String, GlobalKey<_QuickPeekVideoPageState>> _videoPageKeys = {};
  final Map<String, QuickPeekVideoState> _videoStates = {};

  late int _currentIndex;
  bool _hudVisible = true;
  bool _isZoomed = false;
  bool _isMouseHovering = false;
  double _dismissDragOffset = 0.0;
  bool _isMutating = false;

  PhotoQuickPeekEntry get _currentEntry => _entries[_currentIndex];

  bool get _isMobilePlatform =>
      !Platform.environment.containsKey('FLUTTER_TEST') &&
      (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    _entries = List<PhotoQuickPeekEntry>.from(widget.entries);
    _currentIndex = widget.initialIndex.clamp(0, math.max(0, _entries.length - 1));
    _pageController = PageController(initialPage: _currentIndex);

    if (widget.loaderOverride != null) {
      _loader = widget.loaderOverride!;
      _ownsLoader = false;
    } else {
      final qualityMode = ref.read(settingsProvider).quickPeekQualityMode;
      _loader = QuickPeekLoader(
        rcloneService: ref.read(rcloneServiceProvider),
        fileOpenerService: ref.read(fileOpenerServiceProvider),
        thumbnailService: ref.read(thumbnailServiceProvider),
        qualityMode: qualityMode,
      );
      _ownsLoader = true;
    }

    if (_entries.isNotEmpty) {
      _primeEntrySync(_entries[_currentIndex]);
      unawaited(_ensureLoaded(_entries[_currentIndex]));
      unawaited(_loader.prefetchAdjacent(_entries, _currentIndex));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollFilmstripToIndex(_currentIndex, animate: false);
        _keyboardFocusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    if (_isMobilePlatform) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    _pageController.dispose();
    _filmstripController.dispose();
    _keyboardFocusNode.dispose();
    if (_ownsLoader) {
      unawaited(_loader.dispose());
    }
    super.dispose();
  }

  GlobalKey<_InteractivePhotoPageState> _pageKeyFor(PhotoQuickPeekEntry entry) {
    return _pageKeys.putIfAbsent(
      entry.stableKey,
      GlobalKey<_InteractivePhotoPageState>.new,
    );
  }

  GlobalKey<_QuickPeekVideoPageState> _videoPageKeyFor(
    PhotoQuickPeekEntry entry,
  ) {
    return _videoPageKeys.putIfAbsent(
      entry.stableKey,
      GlobalKey<_QuickPeekVideoPageState>.new,
    );
  }

  void _primeEntrySync(PhotoQuickPeekEntry entry) {
    if (entry.isVideo) return;
    final key = entry.stableKey;
    if (_results.containsKey(key)) return;
    final initial = _loader.getInitialDisplaySync(entry);
    if (initial != null) {
      _results[key] = initial;
    } else {
      _results[key] = const PhotoQuickPeekLoadResult.loading();
    }
  }

  Future<void> _ensureLoaded(
    PhotoQuickPeekEntry entry, {
    bool forceOriginal = false,
  }) async {
    if (entry.isVideo) return;
    final key = entry.stableKey;
    final existing = _results[key];

    if (existing != null && existing.isFullOriginal && !forceOriginal) {
      return;
    }
    if (!forceOriginal &&
        existing != null &&
        existing.isHdPreview &&
        (_loader.qualityMode == QuickPeekQualityMode.hdPreview ||
            !FileOpenerService.isFlutterDecodableImage(entry.item))) {
      return;
    }
    if (forceOriginal && _upgradingKeys.contains(key)) return;
    if (!forceOriginal && _inFlightKeys.contains(key)) return;

    if (forceOriginal) {
      if (mounted) {
        setState(() => _upgradingKeys.add(key));
      } else {
        _upgradingKeys.add(key);
      }
    } else {
      _inFlightKeys.add(key);
      if (!_results.containsKey(key)) {
        _primeEntrySync(entry);
      } else if (_results[key]?.stage == PhotoQuickPeekStage.error && mounted) {
        setState(() => _results[key] = const PhotoQuickPeekLoadResult.loading());
      }
    }

    try {
      final loaded = await _loader.loadEntry(
        entry,
        forceOriginal: forceOriginal,
      );
      if (!mounted || loaded == null) return;
      setState(() {
        _results[key] = loaded;
      });
    } finally {
      _inFlightKeys.remove(key);
      if (mounted) {
        if (_upgradingKeys.remove(key)) {
          setState(() {});
        }
      } else {
        _upgradingKeys.remove(key);
      }
    }
  }

  void _onPageChanged(int newIndex) {
    if (newIndex < 0 || newIndex >= _entries.length) return;
    final previousEntry =
        (_currentIndex >= 0 && _currentIndex < _entries.length)
            ? _entries[_currentIndex]
            : null;
    if (previousEntry != null && previousEntry.stableKey != _entries[newIndex].stableKey) {
      if (previousEntry.isVideo) {
        _videoPageKeys[previousEntry.stableKey]?.currentState?.pauseAndRelease();
      } else {
        _loader.cancelLoad(previousEntry);
        _pageKeys[previousEntry.stableKey]?.currentState?.resetZoom(animate: false);
      }
    }

    setState(() {
      _currentIndex = newIndex;
      _isZoomed = false;
      _dismissDragOffset = 0.0;
    });

    final current = _entries[newIndex];
    _primeEntrySync(current);
    unawaited(_ensureLoaded(current));
    unawaited(_loader.prefetchAdjacent(_entries, newIndex));
    _scrollFilmstripToIndex(newIndex, animate: true);
  }

  void _scrollFilmstripToIndex(int index, {required bool animate}) {
    if (!_filmstripController.hasClients || _entries.length < 2) return;
    final position = _filmstripController.position;
    final viewportWidth = position.viewportDimension;
    final targetOffset =
        (index * _filmstripItemWidth) - (viewportWidth / 2) + (_filmstripItemWidth / 2);
    final clamped = targetOffset.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (animate) {
      unawaited(
        _filmstripController.animateTo(
          clamped,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    } else {
      _filmstripController.jumpTo(clamped);
    }
  }

  void _goToPage(int targetIndex) {
    if (targetIndex < 0 ||
        targetIndex >= _entries.length ||
        targetIndex == _currentIndex) {
      return;
    }
    if ((targetIndex - _currentIndex).abs() > 8) {
      _pageController.jumpToPage(targetIndex);
    } else {
      unawaited(
        _pageController.animateToPage(
          targetIndex,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _toggleHud() {
    setState(() {
      _hudVisible = !_hudVisible;
    });
    if (_isMobilePlatform) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          _hudVisible ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
        ),
      );
    }
  }

  void _rotateCurrentPhoto() {
    final key = _currentEntry.stableKey;
    setState(() {
      _quarterTurns[key] = ((_quarterTurns[key] ?? 0) + 1) % 4;
    });
  }

  void _handleZoomScaleChanged(PhotoQuickPeekEntry entry, double scale) {
    if (entry.stableKey != _currentEntry.stableKey) return;
    final nowZoomed = scale > 1.02;
    if (nowZoomed != _isZoomed) {
      setState(() => _isZoomed = nowZoomed);
    }
    if (scale > 1.8) {
      final result = _results[entry.stableKey];
      if (result != null && result.isHdPreview && result.canUpgradeToOriginal) {
        unawaited(_ensureLoaded(entry, forceOriginal: true));
      }
    }
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details) {
    if (_isZoomed) return;
    final next = _dismissDragOffset + details.delta.dy;
    setState(() {
      _dismissDragOffset = math.max(0.0, next);
    });
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    if (_isZoomed) return;
    final velocity = details.primaryVelocity ?? 0.0;
    if (_dismissDragOffset >= _dismissThresholdPx ||
        velocity >= _dismissVelocityPxPerSec) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _dismissDragOffset = 0.0);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA) {
      if (_currentIndex > 0) {
        _goToPage(_currentIndex - 1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.keyD) {
      if (_currentIndex < _entries.length - 1) {
        _goToPage(_currentIndex + 1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR && !_currentEntry.isVideo) {
      _rotateCurrentPhoto();
      return KeyEventResult.handled;
    }
    if (_currentEntry.isVideo) {
      final vState = _videoPageKeys[_currentEntry.stableKey]?.currentState;
      if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.keyK) {
        unawaited(vState?.togglePlayPause());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyJ) {
        unawaited(vState?.skipBy(const Duration(seconds: -10)));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyL) {
        unawaited(vState?.skipBy(const Duration(seconds: 10)));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyM) {
        unawaited(vState?.toggleMute());
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.keyI) {
      _showPhotoInfoSheet();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.equal || key == LogicalKeyboardKey.numpadAdd) {
      _pageKeys[_currentEntry.stableKey]?.currentState?.zoomBy(1.35);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _pageKeys[_currentEntry.stableKey]?.currentState?.zoomBy(1 / 1.35);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      _pageKeys[_currentEntry.stableKey]?.currentState?.resetZoom();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete && _currentEntry.canDelete) {
      unawaited(_handleDeleteCurrent());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _showSnack(String message) {
    if (!mounted) return;
    final bottomInset = _hudVisible
        ? (_entries.length >= 2 && !_isZoomed ? 136.0 : 76.0)
        : 20.0;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(16, 0, 16, bottomInset),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _handleTogglePin() async {
    final l10n = context.l10n;
    final entry = _currentEntry;
    final favoritesNotifier = ref.read(favoritesProvider.notifier);
    final bool nowPinned;
    if (entry.sharedItem != null) {
      nowPinned = await favoritesNotifier.toggleSharedFavorite(entry.sharedItem!);
    } else {
      nowPinned = await favoritesNotifier.toggleFavorite(
        remote: entry.remote,
        item: entry.item,
        currentPath: entry.currentPath,
      );
    }
    _showSnack(
      nowPinned
          ? l10n.pinnedToHomeFeedback(entry.item.name)
          : l10n.unpinnedFromHomeFeedback(entry.item.name),
    );
  }

  Future<void> _handleDownloadCurrent() async {
    final l10n = context.l10n;
    final entry = _currentEntry;
    if (!entry.canDownload) return;
    try {
      final transferNotifier = ref.read(transferProvider.notifier);
      final job = entry.sharedItem != null
          ? await transferNotifier.downloadSharedItem(entry.sharedItem!)
          : await transferNotifier.downloadFile(
              srcRemote: entry.remote,
              srcPath: entry.canonicalPath,
            );
      _showSnack(l10n.downloadStartedSavedTo(job.dstPath));
    } catch (e) {
      _showSnack(l10n.errorStartingDownload(e.toString()));
    }
  }

  Future<void> _handleCopyToMyCloud() async {
    final shared = _currentEntry.sharedItem;
    if (shared == null) return;
    await SharedCopyToCloudDialog.show(context, ref, item: shared);
  }

  Future<void> _handleShareCurrent() async {
    final l10n = context.l10n;
    final entry = _currentEntry;
    if (!entry.canShareLink) return;

    if (entry.isShared) {
      final url = entry.webUrl;
      if (url != null && url.isNotEmpty) {
        await ShareLinkDialog.show(context, item: entry.item, link: url);
      }
      return;
    }

    _showSnack(l10n.generatingShareLink(entry.item.name));
    try {
      final link = await ref.read(rcloneServiceProvider).createPublicLink(
            remote: entry.remote,
            filePath: entry.canonicalPath,
          );
      if (mounted && link.isNotEmpty) {
        await ShareLinkDialog.show(context, item: entry.item, link: link);
      }
    } catch (e) {
      _showSnack(l10n.errorPublicLink(e.toString()));
    }
  }

  Future<void> _handleOpenInSystemApp() async {
    final entry = _currentEntry;
    final opener = ref.read(fileOpenerServiceProvider);
    final loaded = _results[entry.stableKey];

    // If the full original is already on local disk / cache, open in 0 ms.
    if (loaded != null &&
        loaded.isFullOriginal &&
        loaded.localFile != null &&
        await loaded.localFile!.exists()) {
      if (!mounted) return;
      await opener.openLocalFileWithSystemApp(
        context: context,
        file: loaded.localFile!,
        item: entry.item,
      );
      return;
    }

    if (!mounted) return;
    if (entry.sharedItem != null) {
      await FileOpenerService.openSharedItemWithProgressDialog(
        context: context,
        opener: opener,
        item: entry.sharedItem!,
        forceLocal: true,
      );
    } else {
      await FileOpenerService.openCloudItemWithProgressDialog(
        context: context,
        opener: opener,
        item: entry.item,
        remote: entry.remote,
        currentPath: entry.currentPath,
        forceLocal: true,
      );
    }
  }

  Future<void> _handleOpenInBrowser() async {
    final url = _currentEntry.webUrl;
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri != null && UrlUtils.isValidWebUrl(uri)) {
      await UrlUtils.openWebUrl(uri);
    }
  }

  Future<void> _handleRenameCurrent() async {
    final l10n = context.l10n;
    final entry = _currentEntry;
    if (!entry.canRename || widget.onRenameEntry == null || _isMutating) return;

    final controller = TextEditingController(text: entry.item.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.renameFileTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: l10n.newNameLabel,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: Text(l10n.rename),
          ),
        ],
      ),
    );
    controller.dispose();

    final trimmed = newName?.trim() ?? '';
    if (!mounted || trimmed.isEmpty || trimmed == entry.item.name) return;

    setState(() => _isMutating = true);
    try {
      final updatedItem = await widget.onRenameEntry!(entry, trimmed);
      if (!mounted) return;
      final effectiveItem = updatedItem ??
          CloudItem(
            name: trimmed,
            path: _replacePathBasename(entry.item.path, trimmed),
            isDir: false,
            size: entry.item.size,
            modTime: entry.item.modTime,
            mimeType: entry.item.mimeType,
            id: entry.item.id,
            remote: entry.item.remote,
            remoteDriveId: entry.item.remoteDriveId,
            webUrl: entry.item.webUrl,
          );
      final oldKey = entry.stableKey;
      final oldResult = _results.remove(oldKey);
      final oldDims = _decodedDimensions.remove(oldKey);
      final oldTurns = _quarterTurns.remove(oldKey);
      final updatedEntry = entry.copyWithItem(effectiveItem);
      setState(() {
        _entries[_currentIndex] = updatedEntry;
        if (oldResult != null) {
          _results[updatedEntry.stableKey] = oldResult;
        }
        if (oldDims != null) {
          _decodedDimensions[updatedEntry.stableKey] = oldDims;
        }
        if (oldTurns != null) {
          _quarterTurns[updatedEntry.stableKey] = oldTurns;
        }
      });
    } catch (e) {
      _showSnack(l10n.errorRenaming(e.toString()));
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  String _replacePathBasename(String originalPath, String newName) {
    final clean = originalPath.trim();
    final idx = clean.lastIndexOf('/');
    if (idx < 0) return newName;
    return '${clean.substring(0, idx + 1)}$newName';
  }

  Future<void> _handleDeleteCurrent() async {
    final l10n = context.l10n;
    final entry = _currentEntry;
    if (!entry.canDelete || _isMutating) return;

    final confirmDelete = ref.read(settingsProvider).confirmDelete;
    if (confirmDelete) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.deleteSingleFileTitle),
          content: Text(l10n.deleteSingleItemPrompt(entry.item.name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const ValueKey('quick_peek_confirm_delete_button'),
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
      // Release any active video player and Go range stream BEFORE deleting so
      // local file handles and upstream streams are closed cleanly first.
      if (entry.isVideo) {
        _videoPageKeys[entry.stableKey]?.currentState?.pauseAndRelease();
      }
      if (widget.onDeleteEntry != null) {
        await widget.onDeleteEntry!(entry);
      } else {
        await ref.read(rcloneServiceProvider).deleteFile(
              remote: entry.remote,
              filePath: entry.canonicalPath,
            );
      }
      if (!mounted) return;

      _loader.evictEntry(entry);
      _results.remove(entry.stableKey);
      _decodedDimensions.remove(entry.stableKey);
      _quarterTurns.remove(entry.stableKey);
      _pageKeys.remove(entry.stableKey);
      _videoPageKeys.remove(entry.stableKey);
      _videoStates.remove(entry.stableKey);

      final removedIndex = _currentIndex;
      _entries.removeAt(removedIndex);

      if (_entries.isEmpty) {
        Navigator.of(context).pop();
        return;
      }

      _showSnack(l10n.itemDeletedSuccess);

      final nextIndex = removedIndex.clamp(0, _entries.length - 1);
      setState(() {
        _currentIndex = nextIndex;
        _isZoomed = false;
      });
      if (_pageController.hasClients) {
        _pageController.jumpToPage(nextIndex);
      }
      final nextEntry = _entries[nextIndex];
      _primeEntrySync(nextEntry);
      unawaited(_ensureLoaded(nextEntry));
      unawaited(_loader.prefetchAdjacent(_entries, nextIndex));
    } catch (e) {
      _showSnack(l10n.errorDeleting(e.toString()));
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  void _showPhotoInfoSheet() {
    final l10n = context.l10n;
    final entry = _currentEntry;
    final result = _results[entry.stableKey];
    final dims = _decodedDimensions[entry.stableKey];
    final modDate = entry.item.modTime ?? entry.sharedItem?.sharedTime;
    final formattedDate = modDate != null
        ? '${modDate.year}-${modDate.month.toString().padLeft(2, '0')}-${modDate.day.toString().padLeft(2, '0')} '
            '${modDate.hour.toString().padLeft(2, '0')}:${modDate.minute.toString().padLeft(2, '0')}'
        : null;

    final extLabel = p.extension(entry.item.name).replaceFirst('.', '').toUpperCase();
    final formatLabel = (entry.item.mimeType != null &&
            entry.item.mimeType!.trim().isNotEmpty)
        ? entry.item.mimeType!.trim()
        : (extLabel.isNotEmpty ? extLabel : null);

    final qualityText = result == null
        ? null
        : result.isFullOriginal
            ? l10n.quickPeekOriginalBadge
            : result.isHdPreview
                ? l10n.quickPeekPreviewBadge
                : null;

    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 520),
        builder: (ctx) {
          final theme = Theme.of(ctx);
          final colorScheme = theme.colorScheme;
          final providerColor = AppTheme.getProviderColor(entry.remoteType ?? '');

          Widget buildRow({
            required IconData icon,
            required String label,
            required String value,
            Widget? trailing,
          }) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        SelectableText(
                          value,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            );
          }

          return SingleChildScrollView(
            key: const ValueKey('quick_peek_info_sheet'),
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.quickPeekInfoTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  entry.item.name,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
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
                        entry.displaySourceName ?? entry.remote,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: providerColor,
                        ),
                      ),
                    ),
                    if (entry.isShared)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          (entry.sharedItem?.canWrite ?? false)
                              ? l10n.sharedEditorBadge
                              : l10n.sharedViewerBadge,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (entry.isCryptVault)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF00BFA5).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          l10n.quickPeekVaultBadge,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF00BFA5),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 6),
                buildRow(
                  icon: Icons.folder_outlined,
                  label: l10n.quickPeekPathLabel,
                  value: entry.canonicalPath,
                  trailing: IconButton(
                    key: const ValueKey('quick_peek_copy_path_button'),
                    tooltip: l10n.quickPeekCopyPath,
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: entry.canonicalPath),
                      );
                      if (ctx.mounted) {
                        Navigator.of(ctx).pop();
                      }
                      _showSnack(l10n.quickPeekPathCopied);
                    },
                  ),
                ),
                if (entry.isVideo) ...[
                  if ((_videoStates[entry.stableKey]?.duration ?? Duration.zero) >
                      Duration.zero)
                    buildRow(
                      icon: Icons.timer_outlined,
                      label: l10n.quickPeekDurationLabel,
                      value: _formatVideoDuration(
                        _videoStates[entry.stableKey]!.duration,
                      ),
                    ),
                  if ((_videoStates[entry.stableKey]?.width ?? 0) > 0 &&
                      (_videoStates[entry.stableKey]?.height ?? 0) > 0)
                    buildRow(
                      icon: Icons.aspect_ratio_rounded,
                      label: l10n.quickPeekResolutionLabel,
                      value:
                          '${_videoStates[entry.stableKey]!.width} × ${_videoStates[entry.stableKey]!.height} px',
                    ),
                  if (_videoStates[entry.stableKey] != null)
                    buildRow(
                      icon: Icons.play_circle_outline_rounded,
                      label: l10n.quickPeekPlaybackLabel,
                      value: _videoStates[entry.stableKey]!.sourceLabel,
                    ),
                ] else if (dims != null)
                  buildRow(
                    icon: Icons.aspect_ratio_rounded,
                    label: l10n.quickPeekResolutionLabel,
                    value: '${dims.width.round()} × ${dims.height.round()} px',
                  ),
                if (entry.item.size > 0)
                  buildRow(
                    icon: Icons.data_usage_rounded,
                    label: l10n.quickPeekSizeLabel,
                    value: StorageQuota.formatBytes(entry.item.size),
                  ),
                if (formattedDate != null)
                  buildRow(
                    icon: Icons.schedule_rounded,
                    label: l10n.quickPeekModifiedLabel,
                    value: formattedDate,
                  ),
                if (entry.sharedItem?.sharedBy != null &&
                    entry.sharedItem!.sharedBy!.trim().isNotEmpty)
                  buildRow(
                    icon: Icons.person_outline_rounded,
                    label: l10n.quickPeekSharedByLabel,
                    value: entry.sharedItem!.sharedByEmail != null
                        ? '${entry.sharedItem!.sharedBy} (${entry.sharedItem!.sharedByEmail})'
                        : entry.sharedItem!.sharedBy!,
                  ),
                if (formatLabel != null)
                  buildRow(
                    icon: Icons.image_outlined,
                    label: l10n.quickPeekMimeTypeLabel,
                    value: formatLabel,
                  ),
                if (qualityText != null)
                  buildRow(
                    icon: Icons.high_quality_outlined,
                    label: l10n.quickPeekQualityLabel,
                    value: qualityText,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _subtitleFor(PhotoQuickPeekEntry entry) {
    final l10n = context.l10n;
    final rawSource = entry.displaySourceName?.trim().isNotEmpty ?? false
        ? entry.displaySourceName!.trim()
        : entry.remote;
    final sourceLabel =
        entry.isShared && !rawSource.toLowerCase().contains('shared')
            ? l10n.sharedRemoteTitle(rawSource)
            : rawSource;
    if (_entries.length > 1) {
      return '${_currentIndex + 1} / ${_entries.length} • $sourceLabel';
    }
    return sourceLabel;
  }

  @override
  Widget build(BuildContext context) {
    if (_entries.isEmpty) {
      return const SizedBox.shrink();
    }

    final entry = _currentEntry;
    final result = _results[entry.stableKey] ??
        const PhotoQuickPeekLoadResult.loading();
    final isUpgrading = _upgradingKeys.contains(entry.stableKey);

    // Watch favorites so Pin icon updates reactively.
    ref.watch(favoritesProvider);
    final favoritesNotifier = ref.read(favoritesProvider.notifier);
    final isPinned = entry.sharedItem != null
        ? favoritesNotifier.isSharedPinned(entry.sharedItem!)
        : favoritesNotifier.isPinned(
            entry.remote,
            entry.item.path,
            currentPath: entry.currentPath,
          );

    final dragFraction = (_dismissDragOffset / 320.0).clamp(0.0, 1.0);
    final bgOpacity = (1.0 - dragFraction * 0.65).clamp(0.35, 1.0);
    final dragScale = (1.0 - dragFraction * 0.12).clamp(0.88, 1.0);

    final showFilmstrip = _entries.length >= 2 && _hudVisible && !_isZoomed;
    final showDesktopArrows = _entries.length > 1 &&
        !_isZoomed &&
        (_isMouseHovering || MediaQuery.sizeOf(context).width >= 840);

    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: MouseRegion(
        onEnter: (_) => setState(() => _isMouseHovering = true),
        onExit: (_) => setState(() => _isMouseHovering = false),
        child: Scaffold(
          backgroundColor: Colors.black.withValues(alpha: bgOpacity),
          body: Stack(
            children: [
              // Main swipeable photo canvas
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragUpdate:
                      _isZoomed ? null : _handleVerticalDragUpdate,
                  onVerticalDragEnd: _isZoomed ? null : _handleVerticalDragEnd,
                  child: Transform.translate(
                    offset: Offset(0, _dismissDragOffset),
                    child: Transform.scale(
                      scale: dragScale,
                      child: PageView.builder(
                        key: const ValueKey('quick_peek_page_view'),
                        controller: _pageController,
                        physics: _isZoomed
                            ? const NeverScrollableScrollPhysics()
                            : const BouncingScrollPhysics(),
                        itemCount: _entries.length,
                        onPageChanged: _onPageChanged,
                        itemBuilder: (ctx, index) {
                          final pageEntry = _entries[index];
                          if (pageEntry.isVideo) {
                            return _QuickPeekVideoPage(
                              key: _videoPageKeyFor(pageEntry),
                              entry: pageEntry,
                              isActive: index == _currentIndex,
                              hudVisible: _hudVisible,
                              onSingleTap: _toggleHud,
                              onOpenSystemApp: _handleOpenInSystemApp,
                              onDownload: pageEntry.canDownload
                                  ? _handleDownloadCurrent
                                  : null,
                              onStateChanged: (vState) {
                                _videoStates[pageEntry.stableKey] = vState;
                              },
                            );
                          }
                          _primeEntrySync(pageEntry);
                          final pageResult = _results[pageEntry.stableKey] ??
                              const PhotoQuickPeekLoadResult.loading();
                          final turns = _quarterTurns[pageEntry.stableKey] ?? 0;
                          final pageUpgrading =
                              _upgradingKeys.contains(pageEntry.stableKey);

                          return _InteractivePhotoPage(
                            key: _pageKeyFor(pageEntry),
                            entry: pageEntry,
                            result: pageResult,
                            quarterTurns: turns,
                            isUpgradingOriginal: pageUpgrading,
                            onSingleTap: _toggleHud,
                            onScaleChanged: (s) =>
                                _handleZoomScaleChanged(pageEntry, s),
                            onImageDecoded: (size) {
                              if (_decodedDimensions[pageEntry.stableKey] !=
                                  size) {
                                _decodedDimensions[pageEntry.stableKey] = size;
                              }
                            },
                            onRetry: () => _ensureLoaded(pageEntry),
                            onOpenSystemApp: _handleOpenInSystemApp,
                            onDownload: pageEntry.canDownload
                                ? _handleDownloadCurrent
                                : null,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),

              // Desktop hover / wide-screen Previous & Next arrows
              if (showDesktopArrows && _currentIndex > 0)
                Positioned(
                  left: 14,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: AnimatedOpacity(
                      opacity: _hudVisible ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: IgnorePointer(
                        ignoring: !_hudVisible,
                        child: _NavArrowButton(
                          key: const ValueKey('quick_peek_prev_arrow'),
                          icon: Icons.chevron_left_rounded,
                          tooltip: context.l10n.quickPeekPreviousTooltip,
                          onPressed: () => _goToPage(_currentIndex - 1),
                        ),
                      ),
                    ),
                  ),
                ),
              if (showDesktopArrows && _currentIndex < _entries.length - 1)
                Positioned(
                  right: 14,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: AnimatedOpacity(
                      opacity: _hudVisible ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: IgnorePointer(
                        ignoring: !_hudVisible,
                        child: _NavArrowButton(
                          key: const ValueKey('quick_peek_next_arrow'),
                          icon: Icons.chevron_right_rounded,
                          tooltip: context.l10n.quickPeekNextTooltip,
                          onPressed: () => _goToPage(_currentIndex + 1),
                        ),
                      ),
                    ),
                  ),
                ),

              // Top HUD overlay bar
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: AnimatedOpacity(
                  opacity: _hudVisible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: IgnorePointer(
                    ignoring: !_hudVisible,
                    child: _buildTopBar(
                      context,
                      entry: entry,
                      result: result,
                      isUpgrading: isUpgrading,
                    ),
                  ),
                ),
              ),

              // Bottom HUD: Filmstrip scrubber + Context-aware action bar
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
                            Colors.black.withValues(alpha: 0.84),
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
                            if (showFilmstrip) _buildFilmstrip(),
                            _buildBottomActionBar(
                              context,
                              entry: entry,
                              isPinned: isPinned,
                            ),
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
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context, {
    required PhotoQuickPeekEntry entry,
    required PhotoQuickPeekLoadResult result,
    required bool isUpgrading,
  }) {
    final l10n = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.80),
            Colors.black.withValues(alpha: 0.36),
            Colors.transparent,
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: [
              IconButton(
                key: const ValueKey('quick_peek_close_button'),
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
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
                      entry.item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (entry.isCryptVault) ...[
                          const Icon(
                            Icons.lock_rounded,
                            size: 12,
                            color: Color(0xFF00BFA5),
                          ),
                          const SizedBox(width: 4),
                        ] else if (entry.isShared) ...[
                          const Icon(
                            Icons.people_outline_rounded,
                            size: 13,
                            color: Colors.white70,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            _subtitleFor(entry),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!entry.isVideo && result.isHdPreview && result.canUpgradeToOriginal)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      key: const ValueKey('quick_peek_quality_pill'),
                      borderRadius: BorderRadius.circular(16),
                      onTap: isUpgrading
                          ? null
                          : () => _ensureLoaded(entry, forceOriginal: true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isUpgrading)
                              const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            else
                              const Icon(
                                Icons.hd_outlined,
                                size: 15,
                                color: Colors.white,
                              ),
                            const SizedBox(width: 4),
                            Text(
                              l10n.quickPeekPreviewBadge,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (!entry.isVideo)
                IconButton(
                  key: const ValueKey('quick_peek_rotate_button'),
                  icon: const Icon(
                    Icons.rotate_right_rounded,
                    color: Colors.white,
                  ),
                  tooltip: l10n.quickPeekRotateTooltip,
                  onPressed: _rotateCurrentPhoto,
                ),
              IconButton(
                key: const ValueKey('quick_peek_info_button'),
                icon: const Icon(Icons.info_outline, color: Colors.white),
                tooltip: l10n.quickPeekInfoTitle,
                onPressed: _showPhotoInfoSheet,
              ),
              PopupMenuButton<String>(
                key: const ValueKey('quick_peek_overflow_button'),
                icon: const Icon(Icons.more_vert, color: Colors.white),
                tooltip: l10n.moreOptions,
                onSelected: (value) async {
                  switch (value) {
                    case 'load_original':
                      await _ensureLoaded(entry, forceOriginal: true);
                    case 'open_system':
                      await _handleOpenInSystemApp();
                    case 'open_folder':
                      Navigator.of(context).pop();
                      widget.onOpenContainingFolder?.call();
                    case 'copy_clipboard':
                      ref
                          .read(clipboardProvider.notifier)
                          .copy(entry.item, entry.remote);
                      _showSnack(l10n.itemCopiedToClipboard(entry.item.name));
                    case 'copy_opposite':
                      await widget.onCopyToOppositePane?.call(entry);
                    case 'rename':
                      await _handleRenameCurrent();
                    case 'open_browser':
                      await _handleOpenInBrowser();
                  }
                },
                itemBuilder: (ctx) => [
                  if (result.isHdPreview && result.canUpgradeToOriginal)
                    PopupMenuItem(
                      value: 'load_original',
                      child: ListTile(
                        leading: const Icon(Icons.hd_outlined),
                        title: Text(l10n.quickPeekLoadOriginal),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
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
                        leading: const Icon(Icons.folder_open_rounded),
                        title: Text(l10n.quickPeekOpenContainingFolder),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  if (widget.enableCopyToClipboard && !entry.isShared)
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
                      !entry.isShared)
                    PopupMenuItem(
                      value: 'copy_opposite',
                      child: ListTile(
                        leading: const Icon(Icons.drive_file_move_rtl_outlined),
                        title: Text(
                          l10n.copyToRemote(widget.oppositeRemoteName!),
                        ),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  if (entry.canRename && widget.onRenameEntry != null)
                    PopupMenuItem(
                      value: 'rename',
                      child: ListTile(
                        leading: const Icon(Icons.edit_outlined),
                        title: Text(l10n.rename),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  if (entry.webUrl != null && entry.webUrl!.isNotEmpty)
                    PopupMenuItem(
                      value: 'open_browser',
                      child: ListTile(
                        leading: const Icon(Icons.open_in_browser_rounded),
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
    );
  }

  Widget _buildFilmstrip() {
    return SizedBox(
      key: const ValueKey('quick_peek_filmstrip'),
      height: 58,
      child: ListView.builder(
        controller: _filmstripController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        itemCount: _entries.length,
        itemExtent: _filmstripItemWidth,
        itemBuilder: (ctx, index) {
          final itemEntry = _entries[index];
          final isSelected = index == _currentIndex;
          return GestureDetector(
            key: ValueKey('quick_peek_filmstrip_item_$index'),
            onTap: () => _goToPage(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isSelected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.22),
                  width: isSelected ? 2.4 : 1.0,
                ),
                color: Colors.white.withValues(alpha: 0.08),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (itemEntry.isCryptVault)
                    const Center(
                      child: Icon(
                        Icons.lock_rounded,
                        size: 18,
                        color: Color(0xFF00BFA5),
                      ),
                    )
                  else
                    FileThumbnail(
                      remote: itemEntry.remote,
                      remoteType: itemEntry.remoteType,
                      item: itemEntry.item,
                      currentPath: itemEntry.currentPath,
                      compactSize: 46,
                      fallbackIconSize: 22,
                      borderRadius: 6,
                    ),
                  if (itemEntry.isVideo)
                    const Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBottomActionBar(
    BuildContext context, {
    required PhotoQuickPeekEntry entry,
    required bool isPinned,
  }) {
    final l10n = context.l10n;
    final actions = <Widget>[
      _BottomActionButton(
        key: const ValueKey('quick_peek_pin_button'),
        icon: isPinned ? Icons.push_pin : Icons.push_pin_outlined,
        label: isPinned ? l10n.unpinFromHome : l10n.pinToHome,
        highlighted: isPinned,
        onPressed: _handleTogglePin,
      ),
      if (entry.canDownload)
        _BottomActionButton(
          key: const ValueKey('quick_peek_download_button'),
          icon: Icons.download_outlined,
          label: l10n.download,
          onPressed: _handleDownloadCurrent,
        ),
      if (entry.isShared && entry.canDownload)
        _BottomActionButton(
          key: const ValueKey('quick_peek_copy_to_cloud_button'),
          icon: Icons.cloud_upload_outlined,
          label: l10n.copyToMyCloud,
          onPressed: _handleCopyToMyCloud,
        ),
      if (entry.canShareLink && (!entry.isShared || entry.webUrl != null))
        _BottomActionButton(
          key: const ValueKey('quick_peek_share_button'),
          icon: Icons.share_outlined,
          label: l10n.createShareLink,
          onPressed: _handleShareCurrent,
        ),
      if (!entry.isShared)
        _BottomActionButton(
          key: const ValueKey('quick_peek_open_with_button'),
          icon: Icons.open_in_new_rounded,
          label: l10n.open,
          onPressed: _handleOpenInSystemApp,
        ),
      if (entry.canDelete)
        _BottomActionButton(
          key: const ValueKey('quick_peek_delete_button'),
          icon: Icons.delete_outline_rounded,
          label: l10n.delete,
          destructive: true,
          onPressed: _isMutating ? null : _handleDeleteCurrent,
        ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: actions.map((w) => Expanded(child: w)).toList(),
          ),
        ),
      ),
    );
  }
}

class _InteractivePhotoPage extends StatefulWidget {
  const _InteractivePhotoPage({
    super.key,
    required this.entry,
    required this.result,
    required this.quarterTurns,
    required this.isUpgradingOriginal,
    required this.onSingleTap,
    required this.onScaleChanged,
    required this.onImageDecoded,
    required this.onRetry,
    required this.onOpenSystemApp,
    this.onDownload,
  });

  final PhotoQuickPeekEntry entry;
  final PhotoQuickPeekLoadResult result;
  final int quarterTurns;
  final bool isUpgradingOriginal;
  final VoidCallback onSingleTap;
  final ValueChanged<double> onScaleChanged;
  final ValueChanged<Size> onImageDecoded;
  final VoidCallback onRetry;
  final VoidCallback onOpenSystemApp;
  final VoidCallback? onDownload;

  @override
  State<_InteractivePhotoPage> createState() => _InteractivePhotoPageState();
}

class _InteractivePhotoPageState extends State<_InteractivePhotoPage>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformController =
      TransformationController();
  late final AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnimation;

  Offset _doubleTapLocalPosition = Offset.zero;
  ImageStream? _dimensionStream;
  ImageStreamListener? _dimensionListener;
  Object? _lastResolvedProviderKey;

  @override
  void initState() {
    super.initState();
    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        if (_zoomAnimation != null) {
          _transformController.value = _zoomAnimation!.value;
          widget.onScaleChanged(_currentScale);
        }
      });
    _transformController.addListener(_notifyScale);
  }

  @override
  void dispose() {
    _detachDimensionListener();
    _transformController.removeListener(_notifyScale);
    _transformController.dispose();
    _zoomAnimController.dispose();
    super.dispose();
  }

  double get _currentScale => _transformController.value.getMaxScaleOnAxis();

  void _notifyScale() {
    widget.onScaleChanged(_currentScale);
  }

  void _animateToMatrix(Matrix4 target) {
    _zoomAnimation = Matrix4Tween(
      begin: _transformController.value,
      end: target,
    ).animate(
      CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeOutCubic),
    );
    _zoomAnimController.forward(from: 0);
  }

  void resetZoom({bool animate = true}) {
    if (_currentScale <= 1.01) return;
    if (animate) {
      _animateToMatrix(Matrix4.identity());
    } else {
      _zoomAnimController.stop();
      _transformController.value = Matrix4.identity();
    }
  }

  void zoomBy(double factor) {
    final nextScale = (_currentScale * factor).clamp(1.0, 5.0);
    if ((nextScale - 1.0).abs() < 0.02) {
      resetZoom();
      return;
    }
    final renderBox = context.findRenderObject() as RenderBox?;
    final size = renderBox?.size ?? Size.zero;
    final focal = Offset(size.width / 2, size.height / 2);
    final tx = focal.dx - focal.dx * nextScale;
    final ty = focal.dy - focal.dy * nextScale;
    final target = Matrix4.identity()
      ..translateByDouble(tx, ty, 0.0, 1.0)
      ..scaleByDouble(nextScale, nextScale, 1.0, 1.0);
    _animateToMatrix(target);
  }

  void _handleDoubleTap() {
    if (!widget.result.hasImage) return;
    if (_currentScale > 1.2) {
      resetZoom();
      return;
    }
    const targetScale = 2.5;
    final tap = _doubleTapLocalPosition;
    final tx = -tap.dx * (targetScale - 1);
    final ty = -tap.dy * (targetScale - 1);
    final target = Matrix4.identity()
      ..translateByDouble(tx, ty, 0.0, 1.0)
      ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
    _animateToMatrix(target);
  }

  void _detachDimensionListener() {
    if (_dimensionStream != null && _dimensionListener != null) {
      _dimensionStream!.removeListener(_dimensionListener!);
    }
    _dimensionStream = null;
    _dimensionListener = null;
  }

  void _observeDimensions(ImageProvider provider, Object providerKey) {
    if (_lastResolvedProviderKey == providerKey) return;
    _lastResolvedProviderKey = providerKey;
    _detachDimensionListener();

    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        final w = info.image.width.toDouble();
        final h = info.image.height.toDouble();
        if (w > 0 && h > 0) {
          widget.onImageDecoded(Size(w, h));
        }
      },
      onError: (_, _) {},
    );
    _dimensionStream = stream;
    _dimensionListener = listener;
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;

    if (result.stage == PhotoQuickPeekStage.unsupportedFormat) {
      return _buildUnsupportedView(context);
    }
    if (result.stage == PhotoQuickPeekStage.error) {
      return _buildErrorView(context, result.errorMessage);
    }

    ImageProvider? imageProvider;
    Object? providerKey;
    if (result.localFile != null) {
      imageProvider = FileImage(result.localFile!);
      providerKey = 'file::${result.localFile!.path}::${result.stage.name}';
    } else if (result.bytes != null && result.bytes!.isNotEmpty) {
      imageProvider = MemoryImage(result.bytes!);
      providerKey =
          'mem::${widget.entry.stableKey}::${result.stage.name}::${result.bytes!.length}';
    }

    if (imageProvider == null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSingleTap,
        child: const Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      );
    }

    if (result.isFullOriginal || result.isHdPreview) {
      _observeDimensions(imageProvider, providerKey!);
    }

    final showSubtleProgress =
        result.stage == PhotoQuickPeekStage.thumbnailPlaceholder ||
            widget.isUpgradingOriginal;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onSingleTap,
      onDoubleTapDown: (d) => _doubleTapLocalPosition = d.localPosition,
      onDoubleTap: _handleDoubleTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _transformController,
              minScale: 1.0,
              maxScale: 5.0,
              child: Center(
                child: AnimatedRotation(
                  turns: widget.quarterTurns * 0.25,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: Image(
                    key: ValueKey('quick_peek_image_${widget.entry.stableKey}'),
                    image: imageProvider,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (ctx, err, stack) => _buildUnsupportedView(ctx),
                  ),
                ),
              ),
            ),
          ),
          if (showSubtleProgress)
            Positioned(
              bottom: 136,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      if (widget.isUpgradingOriginal) ...[
                        const SizedBox(width: 8),
                        Text(
                          context.l10n.quickPeekLoadingOriginal,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildUnsupportedView(BuildContext context) {
    final l10n = context.l10n;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onSingleTap,
      child: Center(
        child: Padding(
          key: const ValueKey('quick_peek_unsupported_card'),
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.broken_image_outlined,
                  size: 56,
                  color: Colors.white60,
                ),
                const SizedBox(height: 14),
                Text(
                  l10n.quickPeekUnsupportedTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.quickPeekUnsupportedDesc,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: widget.onOpenSystemApp,
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: Text(l10n.openWithSystemApp),
                    ),
                    if (widget.onDownload != null)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                        ),
                        onPressed: widget.onDownload,
                        icon: const Icon(Icons.download_outlined, size: 18),
                        label: Text(l10n.download),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorView(BuildContext context, String? errorMessage) {
    final l10n = context.l10n;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onSingleTap,
      child: Center(
        child: Padding(
          key: const ValueKey('quick_peek_error_card'),
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 52,
                  color: Colors.orangeAccent,
                ),
                const SizedBox(height: 14),
                Text(
                  l10n.quickPeekLoadError,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (errorMessage != null && errorMessage.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    errorMessage,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: widget.onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(l10n.retry),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white38),
                      ),
                      onPressed: widget.onOpenSystemApp,
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: Text(l10n.openWithSystemApp),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomActionButton extends StatelessWidget {
  const _BottomActionButton({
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
    final Color fgColor;
    if (destructive) {
      fgColor = Colors.redAccent.shade100;
    } else if (highlighted) {
      fgColor = Theme.of(context).colorScheme.primaryContainer;
    } else {
      fgColor = Colors.white;
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: fgColor),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: fgColor,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavArrowButton extends StatelessWidget {
  const _NavArrowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.48),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, color: Colors.white, size: 30),
        onPressed: onPressed,
      ),
    );
  }
}

String _formatVideoDuration(Duration d) {
  final totalSeconds = math.max(0, d.inSeconds);
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$mm:$ss';
  return '$mm:$ss';
}

class _QuickPeekVideoPage extends ConsumerStatefulWidget {
  const _QuickPeekVideoPage({
    super.key,
    required this.entry,
    required this.isActive,
    required this.hudVisible,
    required this.onSingleTap,
    required this.onOpenSystemApp,
    this.onDownload,
    this.onStateChanged,
  });

  final PhotoQuickPeekEntry entry;
  final bool isActive;
  final bool hudVisible;
  final VoidCallback onSingleTap;
  final VoidCallback onOpenSystemApp;
  final VoidCallback? onDownload;
  final ValueChanged<QuickPeekVideoState>? onStateChanged;

  @override
  ConsumerState<_QuickPeekVideoPage> createState() =>
      _QuickPeekVideoPageState();
}

class _QuickPeekVideoPageState extends ConsumerState<_QuickPeekVideoPage> {
  static const List<double> _speedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  QuickPeekVideoController? _controller;
  bool _coverFit = false;
  String? _skipOverlayLabel;
  Timer? _skipOverlayTimer;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _startController();
    }
  }

  @override
  void didUpdateWidget(covariant _QuickPeekVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _startController();
    } else if (!widget.isActive && oldWidget.isActive) {
      pauseAndRelease();
    }
  }

  @override
  void dispose() {
    _skipOverlayTimer?.cancel();
    pauseAndRelease();
    super.dispose();
  }

  void _startController() {
    if (_controller != null) return;
    final ctrl = QuickPeekVideoController(
      entry: widget.entry,
      rcloneService: ref.read(rcloneServiceProvider),
      fileOpenerService: ref.read(fileOpenerServiceProvider),
      platform: ref.read(quickPeekVideoPlatformProvider),
    );
    ctrl.addListener(_onControllerChanged);
    _controller = ctrl;
    unawaited(ctrl.initialize());
  }

  void _onControllerChanged() {
    final ctrl = _controller;
    if (ctrl != null) {
      widget.onStateChanged?.call(ctrl.value);
    }
  }

  void pauseAndRelease() {
    final ctrl = _controller;
    if (ctrl == null) return;
    _controller = null;
    ctrl.removeListener(_onControllerChanged);
    ctrl.dispose();
  }

  Future<void> togglePlayPause() async {
    await _controller?.togglePlayPause();
  }

  Future<void> skipBy(Duration delta) async {
    await _controller?.skipBy(delta);
    _skipOverlayTimer?.cancel();
    if (mounted) {
      setState(() {
        _skipOverlayLabel = delta.isNegative ? '-10s' : '+10s';
      });
    }
    _skipOverlayTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) {
        setState(() => _skipOverlayLabel = null);
      }
    });
  }

  Future<void> toggleMute() async {
    await _controller?.toggleMute();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    if (ctrl == null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSingleTap,
        child: const Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      );
    }

    return ValueListenableBuilder<QuickPeekVideoState>(
      valueListenable: ctrl,
      builder: (context, state, _) {
        if (state.status == QuickPeekVideoStatus.unavailable ||
            state.status == QuickPeekVideoStatus.error) {
          return _buildFallbackCard(context, state);
        }

        final durationMs = math.max(1, state.duration.inMilliseconds);
        final posMs = state.position.inMilliseconds.clamp(0, durationMs);
        final bufMs = state.buffered.inMilliseconds.clamp(0, durationMs);

        return Stack(
          alignment: Alignment.center,
          children: [
            // Video Texture Canvas with single-tap HUD toggle & double-tap +/-10s seek
            Positioned.fill(
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onSingleTap,
                    onDoubleTapDown: (details) {
                      final isLeft =
                          details.localPosition.dx < constraints.maxWidth / 2;
                      unawaited(
                        skipBy(
                          Duration(seconds: isLeft ? -10 : 10),
                        ),
                      );
                    },
                    child: Center(
                      child: state.hasTexture
                          ? (_coverFit
                              ? SizedBox.expand(
                                  child: FittedBox(
                                    fit: BoxFit.cover,
                                    clipBehavior: Clip.hardEdge,
                                    child: SizedBox(
                                      width: state.aspectRatio * 100,
                                      height: 100,
                                      child: Texture(
                                        key: ValueKey(
                                          'quick_peek_video_texture_${widget.entry.stableKey}',
                                        ),
                                        textureId: state.textureId!,
                                      ),
                                    ),
                                  ),
                                )
                              : AspectRatio(
                                  aspectRatio: state.aspectRatio,
                                  child: Texture(
                                    key: ValueKey(
                                      'quick_peek_video_texture_${widget.entry.stableKey}',
                                    ),
                                    textureId: state.textureId!,
                                  ),
                                ))
                          : const CircularProgressIndicator(
                              color: Colors.white,
                            ),
                    ),
                  );
                },
              ),
            ),

            if (state.isBuffering && state.hasTexture)
              const IgnorePointer(
                child: CircularProgressIndicator(color: Colors.white),
              ),

            if (_skipOverlayLabel != null)
              IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Text(
                    _skipOverlayLabel!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),

            // Center Play/Pause button when HUD is visible (hidden while buffering)
            AnimatedOpacity(
              opacity: (widget.hudVisible && !state.isBuffering) ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: !widget.hudVisible || state.isBuffering,
                child: Material(
                  color: Colors.black.withValues(alpha: 0.56),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: IconButton(
                    key: const ValueKey('quick_peek_video_play_pause'),
                    iconSize: 44,
                    padding: const EdgeInsets.all(14),
                    color: Colors.white,
                    icon: Icon(
                      state.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    onPressed: togglePlayPause,
                  ),
                ),
              ),
            ),

            // Playback controls bar right above bottom action bar & filmstrip
            Positioned(
              left: 12,
              right: 12,
              bottom: 138,
              child: AnimatedOpacity(
                opacity: widget.hudVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !widget.hudVisible,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.68),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    _formatVideoDuration(state.position),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Expanded(
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 3,
                                        thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 6,
                                        ),
                                        overlayShape:
                                            const RoundSliderOverlayShape(
                                          overlayRadius: 12,
                                        ),
                                      ),
                                      child: Slider(
                                        key: const ValueKey(
                                          'quick_peek_video_slider',
                                        ),
                                        value: posMs.toDouble(),
                                        max: durationMs.toDouble(),
                                        secondaryTrackValue: bufMs.toDouble(),
                                        activeColor: Colors.white,
                                        inactiveColor: Colors.white24,
                                        secondaryActiveColor: Colors.white54,
                                        onChanged: (v) {
                                          unawaited(
                                            ctrl.seekTo(
                                              Duration(milliseconds: v.round()),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _formatVideoDuration(state.duration),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        key: const ValueKey(
                                          'quick_peek_video_mute',
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        tooltip: state.muted
                                            ? context.l10n.quickPeekVideoUnmute
                                            : context.l10n.quickPeekVideoMute,
                                        icon: Icon(
                                          state.muted
                                              ? Icons.volume_off_rounded
                                              : Icons.volume_up_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        onPressed: toggleMute,
                                      ),
                                      IconButton(
                                        key: const ValueKey(
                                          'quick_peek_video_loop',
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        tooltip:
                                            context.l10n.quickPeekVideoLoop,
                                        icon: Icon(
                                          Icons.repeat_rounded,
                                          color: state.looping
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primaryContainer
                                              : Colors.white70,
                                          size: 20,
                                        ),
                                        onPressed: () =>
                                            unawaited(ctrl.toggleLooping()),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      PopupMenuButton<double>(
                                        key: const ValueKey(
                                          'quick_peek_video_speed',
                                        ),
                                        tooltip:
                                            context.l10n.quickPeekVideoSpeed,
                                        onSelected: (spd) => unawaited(
                                          ctrl.setPlaybackSpeed(spd),
                                        ),
                                        itemBuilder: (_) => _speedOptions
                                            .map(
                                              (s) => PopupMenuItem<double>(
                                                value: s,
                                                child: Text('${s}x'),
                                              ),
                                            )
                                            .toList(),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          child: Text(
                                            '${state.speed}x',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          _coverFit
                                              ? Icons.fit_screen_rounded
                                              : Icons.fullscreen_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        onPressed: () => setState(
                                          () => _coverFit = !_coverFit,
                                        ),
                                      ),
                                    ],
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
            ),
          ],
        );
      },
    );
  }

  Widget _buildFallbackCard(BuildContext context, QuickPeekVideoState state) {
    final l10n = context.l10n;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onSingleTap,
      child: Center(
        child: Padding(
          key: const ValueKey('quick_peek_video_fallback_card'),
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.movie_outlined,
                  size: 56,
                  color: Colors.white70,
                ),
                const SizedBox(height: 14),
                Text(
                  l10n.quickPeekVideoUnavailableTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.quickPeekVideoUnavailableDesc,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                if (state.errorMessage != null &&
                    state.errorMessage!.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    state.errorMessage!.trim(),
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    if (state.status == QuickPeekVideoStatus.error)
                      FilledButton.tonalIcon(
                        key: const ValueKey('quick_peek_video_retry'),
                        onPressed: () {
                          final c = _controller;
                          if (c != null) unawaited(c.initialize());
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(l10n.retry),
                      ),
                    FilledButton.icon(
                      onPressed: widget.onOpenSystemApp,
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: Text(l10n.openWithSystemApp),
                    ),
                    if (widget.onDownload != null)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                        ),
                        onPressed: widget.onDownload,
                        icon: const Icon(Icons.download_outlined, size: 18),
                        label: Text(l10n.download),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
