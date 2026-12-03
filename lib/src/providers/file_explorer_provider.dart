import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../l10n/l10n_extension.dart';
import '../models/cloud_error.dart';
import '../models/cloud_models.dart';
import '../models/transfer_models.dart';
import '../services/bug_report_service.dart';
import '../services/directory_cache_service.dart';
import '../services/file_opener_service.dart';
import '../services/notification_service.dart';
import '../services/rclone_service.dart';
import 'settings_provider.dart';
import 'transfer_provider.dart';

/// Presentation mode for directory items.
enum FileViewMode { list, grid }

/// Sorting options for directory items.
enum FileSortMode {
  nameAsc,
  nameDesc,
  sizeAsc,
  sizeDesc,
  dateAsc,
  dateDesc,
}

/// A segment in the breadcrumbs navigation trail.
class BreadcrumbItem {

  const BreadcrumbItem({
    required this.label,
    required this.path,
    this.isRoot = false,
  });
  final String label;
  final String path;
  final bool isRoot;
}

/// State of the active file explorer.
class FileExplorerState {

  const FileExplorerState({
    this.currentRemote,
    this.currentPath = '',
    this.items = const [],
    this.isLoading = false,
    this.isRefreshing = false,
    this.error,
    this.viewMode = FileViewMode.list,
    this.sortMode = FileSortMode.nameAsc,
    this.searchQuery = '',
    this.isSearching = false,
    this.showHiddenFiles = false,
    this.selectedPaths = const {},
    this.selectionModeActive = false,
  });
  final String? currentRemote;
  final String currentPath;
  final List<CloudItem> items;
  final bool isLoading;
  final bool isRefreshing;
  final String? error;
  final FileViewMode viewMode;
  final FileSortMode sortMode;
  final String searchQuery;
  final bool isSearching;
  final bool showHiddenFiles;
  final Set<String> selectedPaths;
  final bool selectionModeActive;

  FileExplorerState copyWith({
    String? currentRemote,
    String? currentPath,
    List<CloudItem>? items,
    bool? isLoading,
    bool? isRefreshing,
    String? error,
    FileViewMode? viewMode,
    FileSortMode? sortMode,
    String? searchQuery,
    bool? isSearching,
    bool? showHiddenFiles,
    Set<String>? selectedPaths,
    bool? selectionModeActive,
  }) {
    return FileExplorerState(
      currentRemote: currentRemote ?? this.currentRemote,
      currentPath: currentPath ?? this.currentPath,
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      error: error,
      viewMode: viewMode ?? this.viewMode,
      sortMode: sortMode ?? this.sortMode,
      searchQuery: searchQuery ?? this.searchQuery,
      isSearching: isSearching ?? this.isSearching,
      showHiddenFiles: showHiddenFiles ?? this.showHiddenFiles,
      selectedPaths: selectedPaths ?? this.selectedPaths,
      selectionModeActive: selectionModeActive ?? this.selectionModeActive,
    );
  }

  /// Whether multi-selection mode is currently active.
  bool get isSelectionMode => selectionModeActive || selectedPaths.isNotEmpty;

  /// Number of currently selected items.
  int get selectedCount => selectedPaths.length;

  /// List of [CloudItem]s currently selected.
  List<CloudItem> get selectedItems =>
      items.where((i) => selectedPaths.contains(i.path)).toList();

  static final Expando<List<BreadcrumbItem>> _breadcrumbsCache =
      Expando<List<BreadcrumbItem>>('FileExplorerState.breadcrumbs');
  static final Expando<List<CloudItem>> _displayItemsCache =
      Expando<List<CloudItem>>('FileExplorerState.displayItems');

  /// Calculates the breadcrumbs trail from the current remote and path (memoized per state).
  List<BreadcrumbItem> get breadcrumbs {
    final cached = _breadcrumbsCache[this];
    if (cached != null) return cached;

    final list = <BreadcrumbItem>[
      const BreadcrumbItem(label: 'Home', path: '', isRoot: true),
    ];

    if (currentRemote == null || currentRemote!.isEmpty) {
      final unmod = List<BreadcrumbItem>.unmodifiable(list);
      _breadcrumbsCache[this] = unmod;
      return unmod;
    }

    list.add(BreadcrumbItem(label: currentRemote!, path: ''));

    if (currentPath.isNotEmpty) {
      final segments = currentPath
          .split('/')
          .where((s) => s.trim().isNotEmpty)
          .toList();

      String accumulated = '';
      for (final segment in segments) {
        accumulated = accumulated.isEmpty ? segment : '$accumulated/$segment';
        list.add(BreadcrumbItem(label: segment, path: accumulated));
      }
    }

    final unmod = List<BreadcrumbItem>.unmodifiable(list);
    _breadcrumbsCache[this] = unmod;
    return unmod;
  }

  /// Returns items filtered by hidden preferences, search query and sorted with directories first.
  /// Memoized per state instance and avoids repeated `.toLowerCase()` allocations in sort.
  List<CloudItem> get displayItems {
    final cached = _displayItemsCache[this];
    if (cached != null) return cached;

    final query = searchQuery.trim().toLowerCase();
    final hasQuery = query.isNotEmpty;

    final filtered = <({CloudItem item, String lowerName})>[];
    for (final item in items) {
      if (!showHiddenFiles && item.name.startsWith('.')) continue;
      final lower = item.name.toLowerCase();
      if (hasQuery && !lower.contains(query)) continue;
      filtered.add((item: item, lowerName: lower));
    }

    filtered.sort((a, b) {
      // Always put directories first
      if (a.item.isDir && !b.item.isDir) return -1;
      if (!a.item.isDir && b.item.isDir) return 1;

      switch (sortMode) {
        case FileSortMode.nameAsc:
          return a.lowerName.compareTo(b.lowerName);
        case FileSortMode.nameDesc:
          return b.lowerName.compareTo(a.lowerName);
        case FileSortMode.sizeAsc:
          return a.item.size.compareTo(b.item.size);
        case FileSortMode.sizeDesc:
          return b.item.size.compareTo(a.item.size);
        case FileSortMode.dateAsc:
          if (a.item.modTime == null) return 1;
          if (b.item.modTime == null) return -1;
          return a.item.modTime!.compareTo(b.item.modTime!);
        case FileSortMode.dateDesc:
          if (a.item.modTime == null) return 1;
          if (b.item.modTime == null) return -1;
          return b.item.modTime!.compareTo(a.item.modTime!);
      }
    });

    final result = List<CloudItem>.unmodifiable(filtered.map((e) => e.item));
    _displayItemsCache[this] = result;
    return result;
  }
}

/// State notifier for [FileExplorerState] in Riverpod 3.
class FileExplorerNotifier extends Notifier<FileExplorerState> {
  RcloneService get _rcloneService => ref.read(rcloneServiceProvider);
  DirectoryCacheService get _cache => ref.read(directoryCacheServiceProvider);
  int _navRequestId = 0;

  @override
  FileExplorerState build() {
    ref.listen<bool>(
      settingsProvider.select((s) => s.showHiddenFiles),
      (previous, next) {
        state = state.copyWith(showHiddenFiles: next);
      },
    );
    final initialHidden = ref.read(settingsProvider).showHiddenFiles;
    return FileExplorerState(showHiddenFiles: initialHidden);
  }

  /// Sets the active remote and loads its root (or specified) directory.
  Future<void> openRemote(String remote, {String path = ''}) async {
    final normalizedPath = DirectoryCacheService.normalizePath(path);
    await _loadDirectory(
      remote: remote,
      path: normalizedPath,
      forceRefresh: false,
      resetViewFilters: true,
    );
  }

  /// Navigates to a specific subfolder within the current remote.
  Future<void> navigateTo(String path) async {
    final remote = state.currentRemote;
    if (remote == null) return;
    final normalizedPath = DirectoryCacheService.normalizePath(path);
    await _loadDirectory(
      remote: remote,
      path: normalizedPath,
      forceRefresh: false,
      resetViewFilters: true,
    );
  }

  /// Navigates up one directory level.
  Future<void> navigateUp() async {
    if (state.currentPath.isEmpty) return;
    final parent = p.posix.dirname(state.currentPath);
    final nextPath = (parent == '.' || parent == '/') ? '' : parent;
    await navigateTo(nextPath);
  }

  /// Resets the explorer pane to an empty state (e.g. after Clear All Credentials).
  void reset() {
    _navRequestId++;
    state = FileExplorerState(
      showHiddenFiles: state.showHiddenFiles,
      viewMode: state.viewMode,
      sortMode: state.sortMode,
    );
  }

  static String _validateEntryName(String rawName) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty ||
        trimmed == '.' ||
        trimmed == '..' ||
        trimmed.contains('/') ||
        trimmed.contains(r'\') ||
        trimmed.contains('\x00')) {
      throw ArgumentError('Invalid item name: "$rawName"');
    }
    return trimmed;
  }

  /// Refreshes items in the current remote and path, bypassing the RAM cache.
  Future<void> refresh() async {
    final remote = state.currentRemote;
    if (remote == null) return;
    final normalizedPath = DirectoryCacheService.normalizePath(state.currentPath);
    await _loadDirectory(
      remote: remote,
      path: normalizedPath,
      forceRefresh: true,
      resetViewFilters: false,
    );
  }

  /// Speculatively prefetches a single hovered subfolder at elevated priority.
  void prefetchFolderOnHover(String folderPath) {
    final remote = state.currentRemote;
    if (remote == null || remote.isEmpty) return;
    _cache.prefetchSingleFolder(
      remote: remote,
      path: folderPath,
    );
  }

  bool _isActiveRequest(int requestId, String remote, String path) {
    if (!ref.mounted) return false;
    return requestId == _navRequestId &&
        state.currentRemote == remote &&
        DirectoryCacheService.normalizePath(state.currentPath) == path;
  }

  void _schedulePrefetchFor({
    required String remote,
    required String path,
    required List<CloudItem> items,
  }) {
    if (!ref.mounted) return;
    _cache.scheduleSubfolderPrefetch(
      remote: remote,
      parentPath: path,
      items: items,
      showHiddenFiles: state.showHiddenFiles,
    );
  }

  Future<void> _loadDirectory({
    required String remote,
    required String path,
    required bool forceRefresh,
    required bool resetViewFilters,
  }) async {
    final requestId = ++_navRequestId;
    final lookup = forceRefresh
        ? const DirectoryCacheLookup.miss()
        : _cache.lookup(remote, path);

    // Cache hit (fresh or stale) -> render immediately without blocking spinner.
    if (!forceRefresh && lookup.hasData) {
      final cachedItems = lookup.items!;
      state = state.copyWith(
        currentRemote: remote,
        currentPath: path,
        items: cachedItems,
        isLoading: false,
        isRefreshing: lookup.isStale,
        searchQuery: resetViewFilters ? '' : state.searchQuery,
        isSearching: resetViewFilters ? false : state.isSearching,
        selectedPaths: const {},
        selectionModeActive: false,
      );

      _schedulePrefetchFor(remote: remote, path: path, items: cachedItems);

      if (lookup.isStale) {
        unawaited(
          _revalidateInBackground(
            remote: remote,
            path: path,
            requestId: requestId,
          ),
        );
      }
      return;
    }

    final isSameDirectory = state.currentRemote == remote &&
        DirectoryCacheService.normalizePath(state.currentPath) == path;
    final keepExistingItems =
        forceRefresh && isSameDirectory && state.items.isNotEmpty;

    state = state.copyWith(
      currentRemote: remote,
      currentPath: path,
      items: keepExistingItems ? state.items : const [],
      isLoading: !keepExistingItems,
      isRefreshing: keepExistingItems,
      searchQuery: resetViewFilters ? '' : state.searchQuery,
      isSearching: resetViewFilters ? false : state.isSearching,
      selectedPaths: const {},
      selectionModeActive: false,
    );

    try {
      final items = await _cache.fetchDirectory(
        remote: remote,
        path: path,
        forceRefresh: forceRefresh,
      );
      if (!_isActiveRequest(requestId, remote, path)) return;
      state = state.copyWith(
        items: items,
        isLoading: false,
        isRefreshing: false,
      );
      _schedulePrefetchFor(remote: remote, path: path, items: items);
    } catch (e) {
      if (!_isActiveRequest(requestId, remote, path)) return;
      state = state.copyWith(
        isLoading: false,
        isRefreshing: false,
        error: e.toString(),
      );
    }
  }

  Future<void> _revalidateInBackground({
    required String remote,
    required String path,
    required int requestId,
  }) async {
    try {
      final freshItems = await _cache.fetchDirectory(
        remote: remote,
        path: path,
        forceRefresh: true,
      );
      if (!_isActiveRequest(requestId, remote, path)) return;
      state = state.copyWith(
        items: freshItems,
        isLoading: false,
        isRefreshing: false,
      );
      _schedulePrefetchFor(remote: remote, path: path, items: freshItems);
    } catch (_) {
      // Keep stale cached listing visible quietly if background revalidation fails.
      if (!_isActiveRequest(requestId, remote, path)) return;
      state = state.copyWith(isRefreshing: false);
    }
  }

  /// Changes the layout presentation mode (list or grid).
  void setViewMode(FileViewMode mode) {
    state = state.copyWith(viewMode: mode);
  }

  /// Changes the sorting criterion and direction.
  void setSortMode(FileSortMode mode) {
    state = state.copyWith(sortMode: mode);
  }

  /// Updates live search query for filtering items.
  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  /// Opens or closes the live search bar; closing also clears the search query.
  void setSearching(bool isSearching) {
    state = state.copyWith(
      isSearching: isSearching,
      searchQuery: isSearching ? state.searchQuery : '',
    );
  }

  /// Enters multi-selection mode starting with zero selected items.
  void enterSelectionMode() {
    state = state.copyWith(
      selectionModeActive: true,
      selectedPaths: const {},
    );
  }

  /// Toggles selection state of an item at [path].
  void toggleSelection(String path) {
    final current = Set<String>.from(state.selectedPaths);
    if (current.contains(path)) {
      current.remove(path);
    } else {
      current.add(path);
    }
    state = state.copyWith(selectedPaths: current);
  }

  /// Selects all visible items currently shown in the explorer.
  void selectAll() {
    final allPaths = state.displayItems.map((item) => item.path).toSet();
    state = state.copyWith(
      selectionModeActive: allPaths.isNotEmpty || state.selectionModeActive,
      selectedPaths: allPaths,
    );
  }

  /// Clears the current multi-selection and exits selection mode.
  void clearSelection() {
    if (state.selectedPaths.isEmpty && !state.selectionModeActive) return;
    state = state.copyWith(
      selectionModeActive: false,
      selectedPaths: const {},
    );
  }

  /// Deletes all currently selected items in batch.
  Future<void> deleteSelected() async {
    final remote = state.currentRemote;
    if (remote == null) return;

    final itemsToDelete = state.selectedItems;
    if (itemsToDelete.isEmpty) return;

    state = state.copyWith(isLoading: true);
    try {
      for (final item in itemsToDelete) {
        await _rcloneService.deleteFile(remote: remote, filePath: item.path);
        if (!ref.mounted) return;
        if (item.isDir) {
          _cache.invalidateSubtree(remote, item.path);
        }
      }
      if (!ref.mounted) return;
      _cache.invalidateDirectory(remote, state.currentPath);
      clearSelection();
      await refresh();
    } catch (e, stack) {
      if (ref.mounted) {
        state = state.copyWith(isLoading: false, error: e.toString());
        _notifyExplorerError(
          remote: remote,
          error: e,
          stackTrace: stack,
          isBatchDelete: true,
        );
      }
      rethrow;
    }
  }

  void _notifyExplorerError({
    required String remote,
    required Object error,
    required StackTrace stackTrace,
    required bool isBatchDelete,
  }) {
    try {
      final settings = ref.read(settingsProvider);
      if (!settings.errorNotificationsEnabled) return;
      final notifService = ref.read(appNotificationServiceProvider);
      if (CloudErrorType.fromError(error) == CloudErrorType.authExpired) {
        unawaited(
          notifService.notifyAuthExpired(
            remoteName: remote,
            locale: settings.locale,
          ),
        );
        return;
      }
      if (!BugReportService.isBigError(error)) return;
      final l10n = resolveAppLocalizations(settings.locale);
      unawaited(
        notifService.notifyError(
          title: isBatchDelete
              ? l10n.explorerBatchDeleteErrorTitle
              : l10n.explorerRenameErrorTitle,
          error: error,
          source: 'Explorer',
          stackTrace: stackTrace,
          fallbackPayload: AppNotificationService.homePayload,
          locale: settings.locale,
        ),
      );
    } catch (_) {}
  }

  /// Creates a new directory in the current remote path.
  Future<void> createDirectory(String name) async {
    final remote = state.currentRemote;
    if (remote == null) return;

    final validatedName = _validateEntryName(name);
    final targetPath = state.currentPath.isEmpty
        ? validatedName
        : '${state.currentPath}/$validatedName';

    state = state.copyWith(isLoading: true);
    try {
      await _rcloneService.makeDir(remote: remote, dirPath: targetPath);
      if (!ref.mounted) return;
      _cache.invalidateDirectory(remote, state.currentPath);
      await refresh();
    } catch (e, stack) {
      if (ref.mounted) {
        state = state.copyWith(isLoading: false, error: e.toString());
        _notifyExplorerError(
          remote: remote,
          error: e,
          stackTrace: stack,
          isBatchDelete: false,
        );
      }
      rethrow;
    }
  }

  /// Deletes a file or directory.
  Future<void> deleteItem(CloudItem item) async {
    final remote = state.currentRemote;
    if (remote == null) return;

    state = state.copyWith(isLoading: true);
    try {
      await _rcloneService.deleteFile(remote: remote, filePath: item.path);
      if (!ref.mounted) return;
      _cache.invalidateDirectory(remote, state.currentPath);
      if (item.isDir) {
        _cache.invalidateSubtree(remote, item.path);
      }
      await refresh();
    } catch (e, stack) {
      if (ref.mounted) {
        state = state.copyWith(isLoading: false, error: e.toString());
        _notifyExplorerError(
          remote: remote,
          error: e,
          stackTrace: stack,
          isBatchDelete: false,
        );
      }
      rethrow;
    }
  }

  /// Atomically renames a file or directory using server-side `MoveItem`.
  Future<void> renameItem(CloudItem item, String newName) async {
    final remote = state.currentRemote;
    if (remote == null) return;

    final validatedName = _validateEntryName(newName);
    if (validatedName == item.name) {
      return;
    }

    final normalizedSrc = DirectoryCacheService.normalizePath(item.path);
    final dir = p.posix.dirname(normalizedSrc);
    final targetPath =
        (dir == '.' || dir == '/') ? validatedName : '$dir/$validatedName';

    state = state.copyWith(isLoading: true);
    try {
      await _rcloneService.moveItem(
        remote: remote,
        srcPath: item.path,
        dstPath: targetPath,
        isDir: item.isDir,
      );
      if (!ref.mounted) return;
      _cache.invalidateDirectory(remote, state.currentPath);
      if (item.isDir) {
        _cache.invalidateSubtree(remote, item.path);
        _cache.invalidateSubtree(remote, targetPath);
      }
      await refresh();
    } catch (e, stack) {
      if (ref.mounted) {
        state = state.copyWith(isLoading: false, error: e.toString());
        _notifyExplorerError(
          remote: remote,
          error: e,
          stackTrace: stack,
          isBatchDelete: false,
        );
      }
      rethrow;
    }
  }

  /// Direct transfer (copy or move) of items from this pane to a target remote and path,
  /// completely bypassing the clipboard.
  Future<List<TransferJob>> transferItemsDirectly({
    required List<CloudItem> items,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    final remote = state.currentRemote;
    if (remote == null || items.isEmpty) return [];

    final launchedJobs = <TransferJob>[];
    for (final item in items) {
      final src = resolveRemoteItemPath(item.path, state.currentPath);
      final dst = dstPath.isEmpty ? item.name : '$dstPath/${item.name}';
      final job = await ref.read(transferProvider.notifier).startTransfer(
            srcRemote: remote,
            srcPath: src,
            dstRemote: dstRemote,
            dstPath: dst,
            isMove: isMove,
          );
      if (!ref.mounted) return launchedJobs;
      launchedJobs.add(job);
    }

    _cache.invalidateDirectory(dstRemote, dstPath);
    if (isMove) {
      _cache.invalidateDirectory(remote, state.currentPath);
      for (final item in items) {
        if (item.isDir) {
          final src = resolveRemoteItemPath(item.path, state.currentPath);
          _cache.invalidateSubtree(remote, src);
        }
      }
      clearSelection();
      await refresh();
    }

    return launchedJobs;
  }
}

/// Riverpod provider for the primary [FileExplorerNotifier] (Left / Single pane).
final fileExplorerProvider =
    NotifierProvider<FileExplorerNotifier, FileExplorerState>(
  FileExplorerNotifier.new,
);

/// Riverpod provider for the secondary [FileExplorerNotifier] (Right pane in Dual-Pane view).
final secondaryFileExplorerProvider =
    NotifierProvider<FileExplorerNotifier, FileExplorerState>(
  FileExplorerNotifier.new,
);

/// State notifier managing whether Dual-Pane / Commander mode is active.
class DualPaneActiveNotifier extends Notifier<bool> {
  @override
  bool build() {
    return ref.watch(settingsProvider.select((s) => s.dualPaneEnabled));
  }

  void toggle() {
    state = !state;
  }

  void set(bool value) {
    state = value;
  }
}

final dualPaneActiveProvider =
    NotifierProvider<DualPaneActiveNotifier, bool>(
  DualPaneActiveNotifier.new,
);
