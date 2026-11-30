import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../l10n/l10n_extension.dart';
import '../models/cloud_error.dart';
import '../models/cloud_models.dart';
import '../models/transfer_models.dart';
import '../services/bug_report_service.dart';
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

  /// Calculates the breadcrumbs trail from the current remote and path.
  List<BreadcrumbItem> get breadcrumbs {
    final list = <BreadcrumbItem>[
      const BreadcrumbItem(label: 'Home', path: '', isRoot: true),
    ];

    if (currentRemote == null || currentRemote!.isEmpty) {
      return list;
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

    return list;
  }

  /// Returns items filtered by hidden preferences, search query and sorted with directories first.
  List<CloudItem> get displayItems {
    var result = List<CloudItem>.from(items);

    if (!showHiddenFiles) {
      result = result.where((item) => !item.name.startsWith('.')).toList();
    }

    if (searchQuery.trim().isNotEmpty) {
      final query = searchQuery.toLowerCase().trim();
      result = result
          .where((item) => item.name.toLowerCase().contains(query))
          .toList();
    }

    result.sort((a, b) {
      // Always put directories first
      if (a.isDir && !b.isDir) return -1;
      if (!a.isDir && b.isDir) return 1;

      switch (sortMode) {
        case FileSortMode.nameAsc:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case FileSortMode.nameDesc:
          return b.name.toLowerCase().compareTo(a.name.toLowerCase());
        case FileSortMode.sizeAsc:
          return a.size.compareTo(b.size);
        case FileSortMode.sizeDesc:
          return b.size.compareTo(a.size);
        case FileSortMode.dateAsc:
          if (a.modTime == null) return 1;
          if (b.modTime == null) return -1;
          return a.modTime!.compareTo(b.modTime!);
        case FileSortMode.dateDesc:
          if (a.modTime == null) return 1;
          if (b.modTime == null) return -1;
          return b.modTime!.compareTo(a.modTime!);
      }
    });

    return result;
  }
}

/// State notifier for [FileExplorerState] in Riverpod 3.
class FileExplorerNotifier extends Notifier<FileExplorerState> {
  RcloneService get _rcloneService => ref.read(rcloneServiceProvider);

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

  /// Sets the active remote and loads its root directory.
  Future<void> openRemote(String remote, {String path = ''}) async {
    state = state.copyWith(
      currentRemote: remote,
      currentPath: path,
      items: const [],
      isLoading: true,
      searchQuery: '',
      isSearching: false,
      selectedPaths: const {},
      selectionModeActive: false,
    );
    await refresh();
  }

  /// Navigates to a specific subfolder within the current remote.
  Future<void> navigateTo(String path) async {
    state = state.copyWith(
      currentPath: path,
      items: const [],
      isLoading: true,
      searchQuery: '',
      isSearching: false,
      selectedPaths: const {},
      selectionModeActive: false,
    );
    await refresh();
  }

  /// Navigates up one directory level.
  Future<void> navigateUp() async {
    if (state.currentPath.isEmpty) return;
    final parent = p.dirname(state.currentPath);
    final nextPath = (parent == '.' || parent == '/') ? '' : parent;
    await navigateTo(nextPath);
  }

  /// Refreshes items in the current remote and path.
  Future<void> refresh() async {
    final remote = state.currentRemote;
    if (remote == null) return;

    state = state.copyWith(
      isLoading: true,
      selectedPaths: const {},
      selectionModeActive: false,
    );
    try {
      final items = await _rcloneService.listDirectory(
        remote: remote,
        path: state.currentPath,
      );
      state = state.copyWith(items: items, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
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
      }
      clearSelection();
      await refresh();
    } catch (e, stack) {
      state = state.copyWith(isLoading: false, error: e.toString());
      _notifyExplorerError(
        remote: remote,
        error: e,
        stackTrace: stack,
        isBatchDelete: true,
      );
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

    final targetPath = state.currentPath.isEmpty
        ? name
        : '${state.currentPath}/$name';

    state = state.copyWith(isLoading: true);
    try {
      await _rcloneService.makeDir(remote: remote, dirPath: targetPath);
      await refresh();
    } catch (e, stack) {
      state = state.copyWith(isLoading: false, error: e.toString());
      _notifyExplorerError(
        remote: remote,
        error: e,
        stackTrace: stack,
        isBatchDelete: false,
      );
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
      await refresh();
    } catch (e, stack) {
      state = state.copyWith(isLoading: false, error: e.toString());
      _notifyExplorerError(
        remote: remote,
        error: e,
        stackTrace: stack,
        isBatchDelete: false,
      );
      rethrow;
    }
  }

  /// Renames an item by moving/copying to the new name and deleting the old.
  Future<void> renameItem(CloudItem item, String newName) async {
    final remote = state.currentRemote;
    if (remote == null) return;

    final dir = p.dirname(item.path);
    final targetPath = (dir == '.' || dir == '/') ? newName : '$dir/$newName';

    state = state.copyWith(isLoading: true);
    try {
      await _rcloneService.copyFile(
        srcRemote: remote,
        srcPath: item.path,
        dstRemote: remote,
        dstPath: targetPath,
      );
      await _rcloneService.deleteFile(remote: remote, filePath: item.path);
      await refresh();
    } catch (e, stack) {
      state = state.copyWith(isLoading: false, error: e.toString());
      _notifyExplorerError(
        remote: remote,
        error: e,
        stackTrace: stack,
        isBatchDelete: false,
      );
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
      final src = (state.currentPath.isNotEmpty && !item.path.startsWith(state.currentPath))
          ? '${state.currentPath}/${item.path}'
          : item.path;
      final dst = dstPath.isEmpty ? item.name : '$dstPath/${item.name}';
      final job = await ref.read(transferProvider.notifier).startTransfer(
            srcRemote: remote,
            srcPath: src,
            dstRemote: dstRemote,
            dstPath: dst,
            isMove: isMove,
          );
      launchedJobs.add(job);
    }

    if (isMove) {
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
