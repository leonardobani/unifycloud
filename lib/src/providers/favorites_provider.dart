import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/cloud_models.dart';
import '../models/favorite_item.dart';
import '../models/shared_models.dart';
import '../services/file_opener_service.dart';
import 'settings_provider.dart';

/// Provider exposing the list of [FavoriteItem]s pinned to the Home screen.
final favoritesProvider =
    NotifierProvider<FavoritesNotifier, List<FavoriteItem>>(
  FavoritesNotifier.new,
);

/// Riverpod Notifier managing pinned favorites and persistence.
class FavoritesNotifier extends Notifier<List<FavoriteItem>> {
  FavoritesNotifier([this._initialFavorites]);

  static const String favoritesStorageKey = 'unifycloud_favorites_v1';
  final List<FavoriteItem>? _initialFavorites;
  bool _hasLocalChanges = false;
  Future<void> _persistQueue = Future<void>.value();

  FlutterSecureStorage get _storage => ref.read(settingsStorageProvider);

  @override
  List<FavoriteItem> build() {
    _hasLocalChanges = false;
    if (_initialFavorites != null) {
      return _initialFavorites;
    }
    scheduleMicrotask(_loadFromStorage);
    return const [];
  }

  Future<void> _loadFromStorage() async {
    try {
      final rawJson = await _storage.read(key: favoritesStorageKey);
      if (!ref.mounted) return;
      if (!_hasLocalChanges && rawJson != null && rawJson.trim().isNotEmpty) {
        final decoded = jsonDecode(rawJson) as List<dynamic>;
        state = decoded
            .map((item) => FavoriteItem.fromJson(item as Map<String, dynamic>))
            .where((item) => item.remote.isNotEmpty && item.name.isNotEmpty)
            .toList();
      }
    } catch (_) {
      // Keep current state on storage/parse error
    }
  }

  Future<void> _persist(List<FavoriteItem> newFavorites) async {
    _hasLocalChanges = true;
    state = newFavorites;
    final jsonString =
        jsonEncode(newFavorites.map((item) => item.toJson()).toList());
    _persistQueue = _persistQueue.then((_) async {
      try {
        await _storage.write(key: favoritesStorageKey, value: jsonString);
      } catch (_) {}
    });
    await _persistQueue;
  }

  /// Resolves the canonical path for [itemPath] inside [currentPath].
  static String canonicalPath(String itemPath, [String? currentPath]) {
    return resolveRemoteItemPath(itemPath, currentPath);
  }

  /// Returns whether the given remote + canonical path is currently pinned.
  bool isPinned(String remote, String path, {String? currentPath}) {
    final resolved = canonicalPath(path, currentPath);
    return state.any(
      (fav) => !fav.isShared && fav.remote == remote && fav.path == resolved,
    );
  }

  bool _matchesSharedFavorite(FavoriteItem fav, SharedItem item) {
    if (!fav.isShared) return false;
    if (fav.baseRemote != SharedRemoteKey.baseRemote(item.remote)) {
      return false;
    }
    if (item.id.isNotEmpty && (fav.itemId ?? '').isNotEmpty) {
      return fav.itemId == item.id &&
          (fav.remoteDriveId ?? '') == (item.remoteDriveId ?? '');
    }
    return fav.path == item.effectiveStoragePath;
  }

  /// Returns whether a [SharedItem] is currently pinned to Home.
  bool isSharedPinned(SharedItem item) {
    return state.any((fav) => _matchesSharedFavorite(fav, item));
  }

  /// Pins or unpins a [SharedItem] to Home. Returns `true` if now pinned, `false` if unpinned.
  Future<bool> toggleSharedFavorite(SharedItem item) async {
    final cleanRemote = SharedRemoteKey.baseRemote(item.remote);
    if (cleanRemote.isEmpty) return false;

    final existingIndex =
        state.indexWhere((fav) => _matchesSharedFavorite(fav, item));
    if (existingIndex >= 0) {
      final updated = List<FavoriteItem>.from(state)..removeAt(existingIndex);
      await _persist(updated);
      return false;
    }

    final favorite = FavoriteItem.fromSharedItem(item);
    await _persist([...state, favorite]);
    return true;
  }

  /// Pins or unpins [item] on [remote]. Returns `true` if now pinned, `false` if unpinned.
  Future<bool> toggleFavorite({
    required String remote,
    required CloudItem item,
    String? currentPath,
  }) async {
    final cleanRemote = remote.trim();
    if (cleanRemote.isEmpty) return false;

    if (SharedRemoteKey.isSharedRemote(cleanRemote)) {
      return toggleSharedFavorite(
        SharedItem.fromCloudItem(item, remote: cleanRemote),
      );
    }

    final resolvedPath = canonicalPath(item.path, currentPath);
    final existingIndex = state.indexWhere(
      (fav) =>
          !fav.isShared && fav.remote == cleanRemote && fav.path == resolvedPath,
    );

    if (existingIndex >= 0) {
      final updated = List<FavoriteItem>.from(state)..removeAt(existingIndex);
      await _persist(updated);
      return false;
    }

    final favorite = FavoriteItem(
      remote: cleanRemote,
      path: resolvedPath,
      name: item.name,
      isDir: item.isDir,
      size: item.size,
      mimeType: item.mimeType,
      pinnedAt: DateTime.now(),
    );
    await _persist([...state, favorite]);
    return true;
  }

  /// Removes a pinned item matching [remote] and [path] (or by [storageId]).
  Future<void> removeFavorite(
    String remote,
    String path, {
    String? storageId,
  }) async {
    final updated = state.where((fav) {
      if (storageId != null && storageId.isNotEmpty) {
        return fav.storageId != storageId;
      }
      return !(fav.remote == remote && fav.path == path);
    }).toList();
    if (updated.length != state.length) {
      await _persist(updated);
    }
  }

  /// Removes pinned items matching [remote] and canonical [path], and when [isDir]
  /// is true also removes any pinned descendants under that folder.
  Future<void> removeByPathOrSubtree(
    String remote,
    String path, {
    bool isDir = false,
  }) async {
    final cleanRemote = remote.trim();
    final cleanPath = canonicalPath(path);
    if (cleanRemote.isEmpty || cleanPath.isEmpty) return;

    final updated = state.where((fav) {
      if (fav.isShared || fav.remote != cleanRemote) return true;
      final favPath = canonicalPath(fav.path);
      if (favPath == cleanPath) return false;
      if (isDir && favPath.startsWith('$cleanPath/')) return false;
      return true;
    }).toList();
    if (updated.length != state.length) {
      await _persist(updated);
    }
  }

  /// Removes all pinned items belonging to a disconnected [remote] (including shared pins).
  Future<void> removeByRemote(String remote) async {
    final base = SharedRemoteKey.baseRemote(remote);
    final updated = state
        .where((fav) => fav.remote != remote && fav.baseRemote != base)
        .toList();
    if (updated.length != state.length) {
      await _persist(updated);
    }
  }

  /// Clears all pinned favorites from memory and persistent storage.
  Future<void> clearAll() async {
    _hasLocalChanges = true;
    state = const [];
    _persistQueue = _persistQueue.then((_) async {
      try {
        await _storage.delete(key: favoritesStorageKey);
      } catch (_) {}
    });
    await _persistQueue;
  }
}
