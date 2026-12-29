import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../l10n/l10n_extension.dart';
import '../models/cloud_error.dart';
import '../models/cloud_models.dart';
import '../models/drive_section.dart';
import '../models/settings_models.dart';
import '../models/shared_models.dart';
import '../models/transfer_models.dart';
import '../models/trash_models.dart';
import '../services/bug_report_service.dart';
import '../services/directory_cache_service.dart';
import '../services/file_opener_service.dart';
import '../services/notification_service.dart';
import '../services/rclone_service.dart';
import '../services/secure_config_service.dart';
import 'cloud_accounts_provider.dart';
import 'favorites_provider.dart';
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
    this.sharedItems = const [],
    this.sharedBreadcrumbs = const [],
    this.sharedWarning,
    this.sharedWarningDismissed = false,
    this.trashItems = const [],
    this.trashSupportsEmpty = false,
    this.trashWarning,
    this.trashWarningDismissed = false,
    this.trashWebUrl,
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
  final List<SharedItem> sharedItems;
  final List<SharedBreadcrumb> sharedBreadcrumbs;
  final String? sharedWarning;
  final bool sharedWarningDismissed;
  final List<TrashItem> trashItems;
  final bool trashSupportsEmpty;
  final String? trashWarning;
  final bool trashWarningDismissed;
  final String? trashWebUrl;

  /// Whether this pane is currently browsing a standalone per-cloud "Shared with me" source.
  bool get isSharedMode => SharedRemoteKey.isSharedRemote(currentRemote);

  /// Whether this pane is currently browsing a cloud's Trash / Recycle Bin.
  bool get isTrashMode => TrashRemoteKey.isTrashRemote(currentRemote);

  /// Whether the active section is a special non-writable explorer view (Shared or Trash).
  bool get isSpecialSection => isSharedMode || isTrashMode;

  /// Underlying configured cloud remote name when [isSharedMode] is `true`.
  String? get sharedBaseRemote =>
      isSharedMode ? SharedRemoteKey.baseRemote(currentRemote!) : null;

  /// Underlying configured cloud remote name when [isTrashMode] is `true`.
  String? get trashBaseRemote =>
      isTrashMode ? TrashRemoteKey.baseRemote(currentRemote!) : null;

  /// Underlying real drive/remote name regardless of the active section.
  String? get baseRemoteName {
    if (currentRemote == null) return null;
    if (isSharedMode) return SharedRemoteKey.baseRemote(currentRemote!);
    if (isTrashMode) return TrashRemoteKey.baseRemote(currentRemote!);
    return currentRemote;
  }

  /// Active section inside the current drive (`private`, `shared`, or `trash`).
  DriveSection get activeSection {
    if (isSharedMode) return DriveSection.shared;
    if (isTrashMode) return DriveSection.trash;
    return DriveSection.private;
  }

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
    List<SharedItem>? sharedItems,
    List<SharedBreadcrumb>? sharedBreadcrumbs,
    String? Function()? sharedWarning,
    bool? sharedWarningDismissed,
    List<TrashItem>? trashItems,
    bool? trashSupportsEmpty,
    String? Function()? trashWarning,
    bool? trashWarningDismissed,
    String? Function()? trashWebUrl,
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
      sharedItems: sharedItems ?? this.sharedItems,
      sharedBreadcrumbs: sharedBreadcrumbs ?? this.sharedBreadcrumbs,
      sharedWarning:
          sharedWarning != null ? sharedWarning() : this.sharedWarning,
      sharedWarningDismissed:
          sharedWarningDismissed ?? this.sharedWarningDismissed,
      trashItems: trashItems ?? this.trashItems,
      trashSupportsEmpty: trashSupportsEmpty ?? this.trashSupportsEmpty,
      trashWarning:
          trashWarning != null ? trashWarning() : this.trashWarning,
      trashWarningDismissed:
          trashWarningDismissed ?? this.trashWarningDismissed,
      trashWebUrl: trashWebUrl != null ? trashWebUrl() : this.trashWebUrl,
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
  static final Expando<List<SharedItem>> _displaySharedItemsCache =
      Expando<List<SharedItem>>('FileExplorerState.displaySharedItems');
  static final Expando<List<TrashItem>> _displayTrashItemsCache =
      Expando<List<TrashItem>>('FileExplorerState.displayTrashItems');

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

  /// Returns [sharedItems] filtered by hidden preferences & search query, sorted folders-first.
  List<SharedItem> get displaySharedItems {
    final cached = _displaySharedItemsCache[this];
    if (cached != null) return cached;

    final query = searchQuery.trim().toLowerCase();
    final hasQuery = query.isNotEmpty;

    final filtered = <({SharedItem item, String lowerName})>[];
    for (final item in sharedItems) {
      if (!showHiddenFiles && item.name.startsWith('.')) continue;
      final lower = item.name.toLowerCase();
      if (hasQuery && !lower.contains(query)) continue;
      filtered.add((item: item, lowerName: lower));
    }

    filtered.sort((a, b) {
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
          final aDate = a.item.modTime ?? a.item.sharedTime;
          final bDate = b.item.modTime ?? b.item.sharedTime;
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          return aDate.compareTo(bDate);
        case FileSortMode.dateDesc:
          final aDate = a.item.modTime ?? a.item.sharedTime;
          final bDate = b.item.modTime ?? b.item.sharedTime;
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          return bDate.compareTo(aDate);
      }
    });

    final result = List<SharedItem>.unmodifiable(filtered.map((e) => e.item));
    _displaySharedItemsCache[this] = result;
    return result;
  }

  /// Returns trashed items filtered by local search query and sorted with directories first.
  List<TrashItem> get displayTrashItems {
    final cached = _displayTrashItemsCache[this];
    if (cached != null) return cached;

    final query = searchQuery.trim().toLowerCase();
    final hasQuery = query.isNotEmpty;

    final filtered = <({TrashItem item, String lowerName})>[];
    for (final item in trashItems) {
      final lower = item.name.toLowerCase();
      final origLower = (item.originalPath ?? '').toLowerCase();
      if (hasQuery && !lower.contains(query) && !origLower.contains(query)) {
        continue;
      }
      filtered.add((item: item, lowerName: lower));
    }

    filtered.sort((a, b) {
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
          final aDate = a.item.trashedTime ?? a.item.modTime;
          final bDate = b.item.trashedTime ?? b.item.modTime;
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          return aDate.compareTo(bDate);
        case FileSortMode.dateDesc:
          final aDate = a.item.trashedTime ?? a.item.modTime;
          final bDate = b.item.trashedTime ?? b.item.modTime;
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          return bDate.compareTo(aDate);
      }
    });

    final result = List<TrashItem>.unmodifiable(filtered.map((e) => e.item));
    _displayTrashItemsCache[this] = result;
    return result;
  }
}

class _TrashCacheEntry {
  const _TrashCacheEntry({
    required this.result,
    required this.cachedAt,
  });

  final TrashListResult result;
  final DateTime cachedAt;
}

class _SharedFolderCacheEntry {
  const _SharedFolderCacheEntry({
    required this.result,
    required this.cachedAt,
  });

  final SharedListResult result;
  final DateTime cachedAt;
}

/// State notifier for [FileExplorerState] in Riverpod 3.
class FileExplorerNotifier extends Notifier<FileExplorerState> {
  static const int maxSharedFolderCacheEntries = 50;
  static const Duration sharedFolderCacheTtl = Duration(seconds: 60);

  RcloneService get _rcloneService => ref.read(rcloneServiceProvider);
  DirectoryCacheService get _cache => ref.read(directoryCacheServiceProvider);
  int _navRequestId = 0;
  bool _isBackgroundRefreshing = false;
  bool _pendingBackgroundRefresh = false;
  final LinkedHashMap<String, _SharedFolderCacheEntry> _sharedFolderCache =
      LinkedHashMap<String, _SharedFolderCacheEntry>();
  final LinkedHashMap<String, _TrashCacheEntry> _trashCache =
      LinkedHashMap<String, _TrashCacheEntry>();
  final Map<String, String> _lastPrivatePathByRemote = {};
  final Map<String, List<SharedBreadcrumb>> _lastSharedBreadcrumbsByRemote = {};

  @override
  FileExplorerState build() {
    _sharedFolderCache.clear();
    _trashCache.clear();
    _lastPrivatePathByRemote.clear();
    _lastSharedBreadcrumbsByRemote.clear();
    _isBackgroundRefreshing = false;
    _pendingBackgroundRefresh = false;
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
  /// Supports standalone per-cloud "Shared with me" (`__uc_shared__:<remote>`)
  /// and Trash (`__uc_trash__:<remote>`) virtual remotes.
  Future<void> openRemote(String remote, {String path = ''}) async {
    if (SharedRemoteKey.isSharedRemote(remote)) {
      await _loadSharedDirectory(
        virtualRemote: remote,
        breadcrumbs: const [],
        forceRefresh: false,
        resetViewFilters: true,
      );
      return;
    }
    if (TrashRemoteKey.isTrashRemote(remote)) {
      await _loadTrashDirectory(
        virtualRemote: remote,
        forceRefresh: false,
        resetViewFilters: true,
      );
      return;
    }
    final normalizedPath = DirectoryCacheService.normalizePath(path);
    await _loadDirectory(
      remote: remote,
      path: normalizedPath,
      forceRefresh: false,
      resetViewFilters: true,
    );
  }

  /// Opens a specific [section] of [baseRemote] (e.g. from Home quick actions).
  Future<void> openRemoteSection(
    String baseRemote,
    DriveSection section, {
    String path = '',
  }) async {
    final cleanBase =
        TrashRemoteKey.baseRemote(SharedRemoteKey.baseRemote(baseRemote));
    switch (section) {
      case DriveSection.private:
        await openRemote(cleanBase, path: path);
      case DriveSection.shared:
        await openRemote(SharedRemoteKey.forRemote(cleanBase));
      case DriveSection.trash:
        await openRemote(TrashRemoteKey.forRemote(cleanBase));
    }
  }

  /// Switches the active [DriveSection] within the currently open drive while
  /// remembering the last visited folder in each section for seamless toggling.
  Future<void> switchSection(DriveSection section) async {
    final baseRemote = state.baseRemoteName;
    if (baseRemote == null || baseRemote.isEmpty) return;
    if (section == state.activeSection) return;

    if (state.isSharedMode) {
      _lastSharedBreadcrumbsByRemote[baseRemote] =
          List<SharedBreadcrumb>.unmodifiable(state.sharedBreadcrumbs);
    } else if (!state.isTrashMode) {
      _lastPrivatePathByRemote[baseRemote] = state.currentPath;
    }

    switch (section) {
      case DriveSection.private:
        final restoredPath = _lastPrivatePathByRemote[baseRemote] ?? '';
        await _loadDirectory(
          remote: baseRemote,
          path: DirectoryCacheService.normalizePath(restoredPath),
          forceRefresh: false,
          resetViewFilters: true,
        );
      case DriveSection.shared:
        final restoredCrumbs = _lastSharedBreadcrumbsByRemote[baseRemote] ??
            const <SharedBreadcrumb>[];
        await _loadSharedDirectory(
          virtualRemote: SharedRemoteKey.forRemote(baseRemote),
          breadcrumbs: restoredCrumbs,
          forceRefresh: false,
          resetViewFilters: true,
        );
      case DriveSection.trash:
        await _loadTrashDirectory(
          virtualRemote: TrashRemoteKey.forRemote(baseRemote),
          forceRefresh: false,
          resetViewFilters: true,
        );
    }
  }

  /// Drills into a shared subfolder inside the current shared remote.
  Future<void> openSharedFolder(SharedItem folder) async {
    if (!folder.isDir) return;
    final virtualRemote = state.isSharedMode
        ? state.currentRemote!
        : folder.virtualRemote;
    final nextCrumbs = List<SharedBreadcrumb>.from(
      state.currentRemote == virtualRemote
          ? state.sharedBreadcrumbs
          : const <SharedBreadcrumb>[],
    )..add(
        SharedBreadcrumb(
          label: folder.name,
          folderId: folder.id,
          remoteDriveId: folder.remoteDriveId ?? '',
          folderPath: folder.path,
        ),
      );
    await _loadSharedDirectory(
      virtualRemote: virtualRemote,
      breadcrumbs: nextCrumbs,
      forceRefresh: false,
      resetViewFilters: true,
    );
  }

  /// Opens a shared folder directly from an external entry point (such as a Home
  /// pinned favorite or a Global Search folder hit).
  Future<void> openSharedFolderDirect({
    required String remote,
    String folderId = '',
    String remoteDriveId = '',
    String folderPath = '',
    required String label,
  }) async {
    final virtualRemote = SharedRemoteKey.forRemote(remote);
    final hasSubfolder = folderId.trim().isNotEmpty ||
        remoteDriveId.trim().isNotEmpty ||
        folderPath.trim().isNotEmpty;
    final crumbs = hasSubfolder
        ? <SharedBreadcrumb>[
            SharedBreadcrumb(
              label: label.trim().isNotEmpty ? label.trim() : folderPath,
              folderId: folderId.trim(),
              remoteDriveId: remoteDriveId.trim(),
              folderPath: folderPath.trim(),
            ),
          ]
        : const <SharedBreadcrumb>[];
    await _loadSharedDirectory(
      virtualRemote: virtualRemote,
      breadcrumbs: crumbs,
      forceRefresh: false,
      resetViewFilters: true,
    );
  }

  /// Navigates to a specific shared breadcrumb index (`-1` returns to the shared root).
  Future<void> navigateSharedBreadcrumb(int index) async {
    final remote = state.currentRemote;
    if (remote == null || !state.isSharedMode) return;
    final nextCrumbs = index < 0
        ? const <SharedBreadcrumb>[]
        : state.sharedBreadcrumbs.sublist(
            0,
            (index + 1).clamp(0, state.sharedBreadcrumbs.length),
          );
    await _loadSharedDirectory(
      virtualRemote: remote,
      breadcrumbs: nextCrumbs,
      forceRefresh: false,
      resetViewFilters: true,
    );
  }

  /// Dismisses the current non-fatal shared warning banner for this session.
  void dismissSharedWarning() {
    if (!state.sharedWarningDismissed) {
      state = state.copyWith(sharedWarningDismissed: true);
    }
  }

  /// Dismisses the current non-fatal trash warning banner for this session.
  void dismissTrashWarning() {
    if (!state.trashWarningDismissed) {
      state = state.copyWith(trashWarningDismissed: true);
    }
  }

  /// Navigates to a specific subfolder within the current remote.
  Future<void> navigateTo(String path) async {
    final remote = state.currentRemote;
    if (remote == null) return;
    if (state.isSharedMode) {
      if (path.isEmpty) {
        await navigateSharedBreadcrumb(-1);
      }
      return;
    }
    if (state.isTrashMode) {
      return;
    }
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
    if (state.isSharedMode) {
      if (state.sharedBreadcrumbs.isEmpty) return;
      await navigateSharedBreadcrumb(state.sharedBreadcrumbs.length - 2);
      return;
    }
    if (state.isTrashMode) return;
    if (state.currentPath.isEmpty) return;
    final parent = p.posix.dirname(state.currentPath);
    final nextPath = (parent == '.' || parent == '/') ? '' : parent;
    await navigateTo(nextPath);
  }

  /// Invalidates cached shared folder listings for [baseRemote] (e.g. when an
  /// account is reconfigured or removed).
  void invalidateSharedRemote(String baseRemote) {
    final cleanBase = SharedRemoteKey.baseRemote(baseRemote);
    final virtualPrefix = '${SharedRemoteKey.forRemote(cleanBase)}::';
    _sharedFolderCache.removeWhere((k, _) => k.startsWith(virtualPrefix));
    _lastSharedBreadcrumbsByRemote.remove(cleanBase);
  }

  /// Invalidates cached Trash listing for [baseRemote].
  void invalidateTrashRemote(String baseRemote) {
    final cleanBase =
        TrashRemoteKey.baseRemote(SharedRemoteKey.baseRemote(baseRemote));
    _trashCache.remove(TrashRemoteKey.forRemote(cleanBase));
  }

  TrashListResult? _getFreshTrashCache(String virtualRemote) {
    final entry = _trashCache.remove(virtualRemote);
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > sharedFolderCacheTtl) {
      return null;
    }
    _trashCache[virtualRemote] = entry;
    return entry.result;
  }

  void _putTrashCache(String virtualRemote, TrashListResult result) {
    _trashCache.remove(virtualRemote);
    _trashCache[virtualRemote] = _TrashCacheEntry(
      result: result,
      cachedAt: DateTime.now(),
    );
    while (_trashCache.length > maxSharedFolderCacheEntries) {
      _trashCache.remove(_trashCache.keys.first);
    }
  }

  SharedListResult? _getFreshSharedCache(String cacheKey) {
    final entry = _sharedFolderCache.remove(cacheKey);
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > sharedFolderCacheTtl) {
      return null;
    }
    // Re-insert at tail to keep LRU ordering accurate.
    _sharedFolderCache[cacheKey] = entry;
    return entry.result;
  }

  void _putSharedCache(String cacheKey, SharedListResult result) {
    _sharedFolderCache.remove(cacheKey);
    _sharedFolderCache[cacheKey] = _SharedFolderCacheEntry(
      result: result,
      cachedAt: DateTime.now(),
    );
    while (_sharedFolderCache.length > maxSharedFolderCacheEntries) {
      _sharedFolderCache.remove(_sharedFolderCache.keys.first);
    }
  }

  /// Resets the explorer pane to an empty state (e.g. after Clear All Credentials).
  void reset() {
    _navRequestId++;
    _isBackgroundRefreshing = false;
    _pendingBackgroundRefresh = false;
    _sharedFolderCache.clear();
    _trashCache.clear();
    _lastPrivatePathByRemote.clear();
    _lastSharedBreadcrumbsByRemote.clear();
    state = FileExplorerState(
      showHiddenFiles: state.showHiddenFiles,
      viewMode: state.viewMode,
      sortMode: state.sortMode,
    );
  }

  /// Resets this pane if it is currently displaying [baseRemote] (Private, Shared, or Trash).
  void resetIfViewingRemote(String baseRemote) {
    final cleanBase =
        TrashRemoteKey.baseRemote(SharedRemoteKey.baseRemote(baseRemote));
    if (cleanBase.isEmpty) return;
    _lastPrivatePathByRemote.remove(cleanBase);
    _lastSharedBreadcrumbsByRemote.remove(cleanBase);
    if (state.baseRemoteName == cleanBase) {
      _navRequestId++;
      _isBackgroundRefreshing = false;
      _pendingBackgroundRefresh = false;
      state = FileExplorerState(
        showHiddenFiles: state.showHiddenFiles,
        viewMode: state.viewMode,
        sortMode: state.sortMode,
      );
    }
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

  /// Returns `true` when this pane is currently displaying [remote] at [dirPath]
  /// (or an ancestor/descendant directory when enabled), so completed transfers
  /// and sync jobs only refresh relevant open panes.
  bool isViewingAffectedTarget({
    required String remote,
    required String dirPath,
    bool matchAncestors = true,
    bool matchDescendants = false,
  }) {
    final currentRemote = state.currentRemote?.trim() ?? '';
    final targetRemote = remote.trim();
    if (currentRemote.isEmpty ||
        targetRemote.isEmpty ||
        currentRemote != targetRemote) {
      return false;
    }

    if (state.isSharedMode || state.isTrashMode) {
      return true;
    }

    final panePath = DirectoryCacheService.normalizePath(state.currentPath);
    final cleanTarget = DirectoryCacheService.normalizePath(dirPath);
    if (panePath == cleanTarget) return true;
    if (matchAncestors) {
      if (panePath.isEmpty || cleanTarget.startsWith('$panePath/')) {
        return true;
      }
    }
    if (matchDescendants) {
      if (cleanTarget.isEmpty || panePath.startsWith('$cleanTarget/')) {
        return true;
      }
    }
    return false;
  }

  /// Non-disruptively refreshes the currently viewed folder after a background
  /// transfer or sync completes:
  /// - Keeps existing items visible (no full-screen loading spinner flash).
  /// - Preserves active multi-selection (pruning only paths that disappeared)
  ///   and active search filters.
  /// - Coalesces overlapping requests with a single follow-up refresh so the
  ///   final post-transfer state is never missed.
  /// - Fails quietly on transient network errors without wiping the listing.
  Future<void> refreshInBackground() async {
    final remote = state.currentRemote;
    if (remote == null || remote.trim().isEmpty || !ref.mounted) return;

    if (_isBackgroundRefreshing) {
      _pendingBackgroundRefresh = true;
      return;
    }

    _isBackgroundRefreshing = true;
    try {
      if (state.isSharedMode) {
        final breadcrumbs = List<SharedBreadcrumb>.from(state.sharedBreadcrumbs);
        final activeCrumb = breadcrumbs.isNotEmpty ? breadcrumbs.last : null;
        final cacheKey = '$remote::${activeCrumb?.cacheKey ?? 'ROOT'}';
        final displayPath = breadcrumbs.map((b) => b.label).join('/');
        final requestId = ++_navRequestId;
        _sharedFolderCache.remove(cacheKey);

        state = state.copyWith(isLoading: false, isRefreshing: true);
        try {
          final result = await _rcloneService.listSharedWithMe(
            remote: SharedRemoteKey.baseRemote(remote),
            folderId: activeCrumb?.folderId ?? '',
            remoteDriveId: activeCrumb?.remoteDriveId ?? '',
            folderPath: activeCrumb?.folderPath ?? '',
          );
          if (!ref.mounted ||
              requestId != _navRequestId ||
              state.currentRemote != remote ||
              state.currentPath != displayPath) {
            return;
          }
          _putSharedCache(cacheKey, result);
          state = state.copyWith(
            sharedItems: result.items,
            sharedWarning: () => result.warning,
            isLoading: false,
            isRefreshing: false,
          );
        } catch (_) {
          if (ref.mounted &&
              requestId == _navRequestId &&
              state.currentRemote == remote &&
              state.currentPath == displayPath) {
            state = state.copyWith(isRefreshing: false);
          }
        }
        return;
      }

      if (state.isTrashMode) {
        final requestId = ++_navRequestId;
        _trashCache.remove(remote);
        state = state.copyWith(isLoading: false, isRefreshing: true);
        try {
          final result = await _rcloneService.listTrash(
            remote: TrashRemoteKey.baseRemote(remote),
          );
          if (!ref.mounted ||
              requestId != _navRequestId ||
              state.currentRemote != remote) {
            return;
          }
          _putTrashCache(remote, result);
          state = state.copyWith(
            trashItems: result.items,
            trashSupportsEmpty: result.supportsEmptyTrash,
            trashWarning: () => result.warning,
            trashWebUrl: () => result.webTrashUrl,
            isLoading: false,
            isRefreshing: false,
          );
        } catch (_) {
          if (ref.mounted &&
              requestId == _navRequestId &&
              state.currentRemote == remote) {
            state = state.copyWith(isRefreshing: false);
          }
        }
        return;
      }

      final normalizedPath = DirectoryCacheService.normalizePath(state.currentPath);
      final requestId = ++_navRequestId;
      state = state.copyWith(isLoading: false, isRefreshing: true);

      try {
        final freshItems = await _cache.fetchDirectory(
          remote: remote,
          path: normalizedPath,
          forceRefresh: true,
        );
        if (!_isActiveRequest(requestId, remote, normalizedPath)) return;

        final availablePaths = freshItems.map((i) => i.path).toSet();
        final retainedSelection = state.selectedPaths.isEmpty
            ? const <String>{}
            : state.selectedPaths.where(availablePaths.contains).toSet();

        state = state.copyWith(
          items: freshItems,
          isLoading: false,
          isRefreshing: false,
          selectedPaths: retainedSelection,
        );
        _schedulePrefetchFor(
          remote: remote,
          path: normalizedPath,
          items: freshItems,
        );
      } catch (_) {
        if (_isActiveRequest(requestId, remote, normalizedPath)) {
          state = state.copyWith(isRefreshing: false);
        }
      }
    } finally {
      _isBackgroundRefreshing = false;
      if (_pendingBackgroundRefresh && ref.mounted) {
        _pendingBackgroundRefresh = false;
        unawaited(refreshInBackground());
      }
    }
  }

  /// Refreshes items in the current remote and path, bypassing the RAM cache.
  Future<void> refresh() async {
    final remote = state.currentRemote;
    if (remote == null) return;
    if (state.isSharedMode) {
      _sharedFolderCache.removeWhere((k, _) => k.startsWith('$remote::'));
      await _loadSharedDirectory(
        virtualRemote: remote,
        breadcrumbs: state.sharedBreadcrumbs,
        forceRefresh: true,
        resetViewFilters: false,
      );
      return;
    }
    if (state.isTrashMode) {
      _trashCache.remove(remote);
      await _loadTrashDirectory(
        virtualRemote: remote,
        forceRefresh: true,
        resetViewFilters: false,
      );
      return;
    }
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
    if (remote == null || remote.isEmpty || state.isSpecialSection) return;
    _cache.prefetchSingleFolder(
      remote: remote,
      path: folderPath,
    );
  }

  Future<void> _loadSharedDirectory({
    required String virtualRemote,
    required List<SharedBreadcrumb> breadcrumbs,
    required bool forceRefresh,
    required bool resetViewFilters,
  }) async {
    final requestId = ++_navRequestId;
    final baseRemote = SharedRemoteKey.baseRemote(virtualRemote);
    final activeCrumb = breadcrumbs.isNotEmpty ? breadcrumbs.last : null;
    final folderId = activeCrumb?.folderId ?? '';
    final remoteDriveId = activeCrumb?.remoteDriveId ?? '';
    final folderPath = activeCrumb?.folderPath ?? '';
    final cacheKey = '$virtualRemote::${activeCrumb?.cacheKey ?? 'ROOT'}';
    final displayPath = breadcrumbs.map((b) => b.label).join('/');

    if (!forceRefresh) {
      final cached = _getFreshSharedCache(cacheKey);
      if (cached != null) {
        state = state.copyWith(
          currentRemote: virtualRemote,
          currentPath: displayPath,
          items: const [],
          sharedItems: cached.items,
          sharedBreadcrumbs: List<SharedBreadcrumb>.unmodifiable(breadcrumbs),
          sharedWarning: () => cached.warning,
          sharedWarningDismissed: false,
          trashItems: const [],
          trashSupportsEmpty: false,
          trashWarning: () => null,
          trashWarningDismissed: false,
          trashWebUrl: () => null,
          isLoading: false,
          isRefreshing: false,
          searchQuery: resetViewFilters ? '' : state.searchQuery,
          isSearching: resetViewFilters ? false : state.isSearching,
          selectedPaths: const {},
          selectionModeActive: false,
        );
        return;
      }
    }

    final isSameLocation =
        state.currentRemote == virtualRemote && state.currentPath == displayPath;
    final keepExisting =
        forceRefresh && isSameLocation && state.sharedItems.isNotEmpty;

    state = state.copyWith(
      currentRemote: virtualRemote,
      currentPath: displayPath,
      items: const [],
      sharedItems: keepExisting ? state.sharedItems : const [],
      sharedBreadcrumbs: List<SharedBreadcrumb>.unmodifiable(breadcrumbs),
      sharedWarning: () => keepExisting ? state.sharedWarning : null,
      sharedWarningDismissed: keepExisting && state.sharedWarningDismissed,
      trashItems: const [],
      trashSupportsEmpty: false,
      trashWarning: () => null,
      trashWarningDismissed: false,
      trashWebUrl: () => null,
      isLoading: !keepExisting,
      isRefreshing: keepExisting,
      searchQuery: resetViewFilters ? '' : state.searchQuery,
      isSearching: resetViewFilters ? false : state.isSearching,
      selectedPaths: const {},
      selectionModeActive: false,
    );

    try {
      final result = await _rcloneService.listSharedWithMe(
        remote: baseRemote,
        folderId: folderId,
        remoteDriveId: remoteDriveId,
        folderPath: folderPath,
      );
      if (!ref.mounted ||
          requestId != _navRequestId ||
          state.currentRemote != virtualRemote) {
        return;
      }
      _putSharedCache(cacheKey, result);
      state = state.copyWith(
        sharedItems: result.items,
        sharedWarning: () => result.warning,
        sharedWarningDismissed: false,
        isLoading: false,
        isRefreshing: false,
      );
    } catch (e) {
      if (!ref.mounted ||
          requestId != _navRequestId ||
          state.currentRemote != virtualRemote) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        isRefreshing: false,
        error: e.toString(),
      );
    }
  }

  Future<void> _loadTrashDirectory({
    required String virtualRemote,
    required bool forceRefresh,
    required bool resetViewFilters,
  }) async {
    final requestId = ++_navRequestId;
    final baseRemote = TrashRemoteKey.baseRemote(virtualRemote);

    if (!forceRefresh) {
      final cached = _getFreshTrashCache(virtualRemote);
      if (cached != null) {
        state = state.copyWith(
          currentRemote: virtualRemote,
          currentPath: '',
          items: const [],
          sharedItems: const [],
          sharedBreadcrumbs: const [],
          sharedWarning: () => null,
          sharedWarningDismissed: false,
          trashItems: cached.items,
          trashSupportsEmpty: cached.supportsEmptyTrash,
          trashWarning: () => cached.warning,
          trashWarningDismissed: false,
          trashWebUrl: () => cached.webTrashUrl,
          isLoading: false,
          isRefreshing: false,
          searchQuery: resetViewFilters ? '' : state.searchQuery,
          isSearching: resetViewFilters ? false : state.isSearching,
          selectedPaths: const {},
          selectionModeActive: false,
        );
        return;
      }
    }

    final keepExisting = forceRefresh &&
        state.currentRemote == virtualRemote &&
        state.trashItems.isNotEmpty;

    state = state.copyWith(
      currentRemote: virtualRemote,
      currentPath: '',
      items: const [],
      sharedItems: const [],
      sharedBreadcrumbs: const [],
      sharedWarning: () => null,
      sharedWarningDismissed: false,
      trashItems: keepExisting ? state.trashItems : const [],
      trashSupportsEmpty: keepExisting ? state.trashSupportsEmpty : false,
      trashWarning: () => keepExisting ? state.trashWarning : null,
      trashWarningDismissed: false,
      trashWebUrl: () => keepExisting ? state.trashWebUrl : null,
      isLoading: !keepExisting,
      isRefreshing: keepExisting,
      searchQuery: resetViewFilters ? '' : state.searchQuery,
      isSearching: resetViewFilters ? false : state.isSearching,
      selectedPaths: const {},
      selectionModeActive: false,
    );

    try {
      final result = await _rcloneService.listTrash(remote: baseRemote);
      if (!ref.mounted ||
          requestId != _navRequestId ||
          state.currentRemote != virtualRemote) {
        return;
      }
      _putTrashCache(virtualRemote, result);
      state = state.copyWith(
        trashItems: result.items,
        trashSupportsEmpty: result.supportsEmptyTrash,
        trashWarning: () => result.warning,
        trashWarningDismissed: false,
        trashWebUrl: () => result.webTrashUrl,
        isLoading: false,
        isRefreshing: false,
      );
      unawaited(_persistOneDriveTrashStateIfNeeded(baseRemote));
    } catch (e) {
      if (!ref.mounted ||
          requestId != _navRequestId ||
          state.currentRemote != virtualRemote) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        isRefreshing: false,
        error: e.toString(),
      );
    }
  }

  /// Restores [item] from the current cloud's Trash and invalidates cached
  /// private directory listings so the restored item appears immediately.
  Future<void> restoreTrashItem(TrashItem item) async {
    final baseRemote = item.remote.isNotEmpty
        ? item.remote
        : (state.baseRemoteName ?? '');
    if (baseRemote.isEmpty) return;

    await _rcloneService.restoreTrashItem(
      remote: baseRemote,
      itemId: item.id,
      originalPath: item.originalPath ?? '',
    );
    if (!ref.mounted) return;

    _cache.invalidateRemote(baseRemote);
    final virtualRemote = TrashRemoteKey.forRemote(baseRemote);
    _trashCache.remove(virtualRemote);

    if (state.currentRemote == virtualRemote) {
      final remaining = state.trashItems
          .where((t) => t.id != item.id)
          .toList(growable: false);
      state = state.copyWith(trashItems: remaining);
    }
    unawaited(_persistOneDriveTrashStateIfNeeded(baseRemote));
  }

  /// Permanently deletes a single [item] from the current cloud's Trash.
  Future<void> deleteTrashItemPermanently(TrashItem item) async {
    final baseRemote = item.remote.isNotEmpty
        ? item.remote
        : (state.baseRemoteName ?? '');
    if (baseRemote.isEmpty) return;

    await _rcloneService.deleteTrashItem(
      remote: baseRemote,
      itemId: item.id,
    );
    if (!ref.mounted) return;

    final virtualRemote = TrashRemoteKey.forRemote(baseRemote);
    _trashCache.remove(virtualRemote);

    if (state.currentRemote == virtualRemote) {
      final remaining = state.trashItems
          .where((t) => t.id != item.id)
          .toList(growable: false);
      state = state.copyWith(trashItems: remaining);
    }
    unawaited(_persistOneDriveTrashStateIfNeeded(baseRemote));
  }

  /// Persists in-memory encrypted config when OneDrive trash journal / delta
  /// metadata may have changed so deleted items remain restorable after restart.
  Future<void> _persistOneDriveTrashStateIfNeeded(String baseRemote) async {
    if (!ref.mounted || baseRemote.trim().isEmpty) return;
    try {
      final remoteType =
          ref.read(fileOpenerServiceProvider).resolveRemoteType(baseRemote);
      if (remoteType != 'onedrive') return;
      final exportedIni = CloudAccountsNotifier.stripTransientMountSections(
        await _rcloneService.exportConfigInMemory(),
      );
      if (!ref.mounted || exportedIni.trim().isEmpty) return;
      await ref
          .read(secureConfigServiceProvider)
          .saveEncryptedConfig(exportedIni);
    } catch (_) {
      // Best-effort persistence; never interrupt explorer or trash actions.
    }
  }

  /// Permanently empties the Trash for the currently open cloud drive.
  Future<void> emptyTrash() async {
    final baseRemote = state.baseRemoteName;
    if (baseRemote == null || baseRemote.isEmpty) return;

    await _rcloneService.emptyTrash(remote: baseRemote);
    if (!ref.mounted) return;

    final virtualRemote = TrashRemoteKey.forRemote(baseRemote);
    _trashCache.remove(virtualRemote);

    if (state.currentRemote == virtualRemote) {
      state = state.copyWith(trashItems: const []);
    }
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
        sharedItems: const [],
        sharedBreadcrumbs: const [],
        sharedWarning: () => null,
        sharedWarningDismissed: false,
        trashItems: const [],
        trashSupportsEmpty: false,
        trashWarning: () => null,
        trashWarningDismissed: false,
        trashWebUrl: () => null,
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
      sharedItems: const [],
      sharedBreadcrumbs: const [],
      sharedWarning: () => null,
      sharedWarningDismissed: false,
      trashItems: const [],
      trashSupportsEmpty: false,
      trashWarning: () => null,
      trashWarningDismissed: false,
      trashWebUrl: () => null,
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

  /// Deletes one or more [items] from the current remote, resolving canonical paths,
  /// pruning stale pinned favorites, and refreshing even if a batch partially fails.
  Future<void> deleteItems(
    List<CloudItem> items, {
    bool clearSelectionAfter = false,
  }) async {
    final remote = state.currentRemote;
    if (remote == null || state.isSpecialSection) return;
    if (items.isEmpty) return;

    final currentPath = state.currentPath;
    state = state.copyWith(isLoading: true);
    var deletedAny = false;
    try {
      for (final item in items) {
        final canonicalPath = resolveRemoteItemPath(item.path, currentPath);
        await _rcloneService.deleteFile(remote: remote, filePath: canonicalPath);
        deletedAny = true;
        if (!ref.mounted) return;
        if (item.isDir) {
          _cache.invalidateSubtree(remote, canonicalPath);
        }
        try {
          await ref.read(favoritesProvider.notifier).removeByPathOrSubtree(
                remote,
                canonicalPath,
                isDir: item.isDir,
              );
        } catch (_) {}
      }
      if (!ref.mounted) return;
      _cache.invalidateDirectory(remote, currentPath);
      invalidateTrashRemote(remote);
      unawaited(_persistOneDriveTrashStateIfNeeded(remote));
      if (clearSelectionAfter) {
        clearSelection();
      }
      await refresh();
    } catch (e, stack) {
      if (ref.mounted) {
        if (deletedAny) {
          _cache.invalidateDirectory(remote, currentPath);
          if (clearSelectionAfter) {
            clearSelection();
          }
          try {
            await refresh();
          } catch (_) {}
        }
        if (ref.mounted) {
          state = state.copyWith(isLoading: false, error: e.toString());
          _notifyExplorerError(
            remote: remote,
            error: e,
            stackTrace: stack,
            isBatchDelete: items.length > 1 || clearSelectionAfter,
          );
        }
      }
      rethrow;
    }
  }

  /// Deletes all currently selected items in batch.
  Future<void> deleteSelected() async {
    await deleteItems(state.selectedItems, clearSelectionAfter: true);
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
    if (remote == null || state.isSpecialSection) return;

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
    await deleteItems([item]);
  }

  /// Atomically renames a file or directory using server-side `MoveItem`.
  Future<void> renameItem(CloudItem item, String newName) async {
    final remote = state.currentRemote;
    if (remote == null || state.isSpecialSection) return;

    final validatedName = _validateEntryName(newName);
    if (validatedName == item.name) {
      return;
    }

    final canonicalSrc = resolveRemoteItemPath(item.path, state.currentPath);
    final normalizedSrc = DirectoryCacheService.normalizePath(canonicalSrc);
    final dir = p.posix.dirname(normalizedSrc);
    final targetPath =
        (dir == '.' || dir == '/') ? validatedName : '$dir/$validatedName';

    state = state.copyWith(isLoading: true);
    try {
      await _rcloneService.moveItem(
        remote: remote,
        srcPath: canonicalSrc,
        dstPath: targetPath,
        isDir: item.isDir,
      );
      if (!ref.mounted) return;
      _cache.invalidateDirectory(remote, state.currentPath);
      if (item.isDir) {
        _cache.invalidateSubtree(remote, canonicalSrc);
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
      if (isCyclicFolderTransfer(
        srcRemote: remote,
        srcPath: src,
        isDir: item.isDir,
        dstRemote: dstRemote,
        dstPath: dst,
      )) {
        throw ArgumentError(
          'Cannot ${isMove ? 'move' : 'copy'} folder "${item.name}" into itself or a subfolder.',
        );
      }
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

/// Minimum explorer viewport width (logical px / dp) required to render two
/// side-by-side panes cleanly (`>= 300px` per pane). Every modern phone in
/// landscape (`640–932dp`) and unfolded foldables/tablets meet this threshold,
/// while narrow portrait phones (`< 600dp`) fall back safely to single-pane.
const double kMinDualPaneWidth = 600.0;

/// Resolves whether Dual-Pane Commander mode should render for the current
/// viewport orientation and width, honoring any per-session manual toggle
/// override while enforcing [kMinDualPaneWidth].
bool resolveDualPaneActive({
  required DualPaneMode mode,
  required bool isLandscape,
  double? viewportWidth,
  bool? sessionOverride,
}) {
  if (viewportWidth != null && viewportWidth < kMinDualPaneWidth) {
    return false;
  }
  if (sessionOverride != null) return sessionOverride;
  return switch (mode) {
    DualPaneMode.always => true,
    DualPaneMode.landscapeOnly => isLandscape,
    DualPaneMode.off => false,
  };
}

/// Optional per-session manual override for Dual-Pane Commander mode.
/// Automatically resets to `null` whenever [AppSettings.dualPaneMode] changes.
class DualPaneOverrideNotifier extends Notifier<bool?> {
  @override
  bool? build() {
    ref.watch(settingsProvider.select((s) => s.dualPaneMode));
    return null;
  }

  void set(bool? value) {
    state = value;
  }
}

final dualPaneOverrideProvider =
    NotifierProvider<DualPaneOverrideNotifier, bool?>(
  DualPaneOverrideNotifier.new,
);

/// State notifier managing whether Dual-Pane / Commander mode is active.
class DualPaneActiveNotifier extends Notifier<bool> {
  @override
  bool build() {
    final mode = ref.watch(settingsProvider.select((s) => s.dualPaneMode));
    final override = ref.watch(dualPaneOverrideProvider);
    return override ?? (mode != DualPaneMode.off);
  }

  void toggle({bool? currentEffective}) {
    final next = !(currentEffective ?? state);
    ref.read(dualPaneOverrideProvider.notifier).set(next);
  }

  void set(bool value) {
    ref.read(dualPaneOverrideProvider.notifier).set(value);
  }

  void clearOverride() {
    ref.read(dualPaneOverrideProvider.notifier).set(null);
  }
}

final dualPaneActiveProvider =
    NotifierProvider<DualPaneActiveNotifier, bool>(
  DualPaneActiveNotifier.new,
);
