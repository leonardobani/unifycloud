import 'cloud_models.dart';
import 'shared_models.dart';

/// Represents a file or folder pinned to the Home screen for quick access.
/// Supports both regular connected cloud/device items and Shared with me items.
class FavoriteItem {
  const FavoriteItem({
    required this.remote,
    required this.path,
    required this.name,
    required this.isDir,
    this.size = 0,
    this.mimeType,
    required this.pinnedAt,
    this.isShared = false,
    this.itemId,
    this.remoteDriveId,
    this.webUrl,
    this.sharedBy,
    this.remoteType,
    this.isMounted = false,
  });

  factory FavoriteItem.fromJson(Map<String, dynamic> json) {
    final rawPinnedAt = json['pinned_at'] as String?;
    final rawRemote = json['remote'] as String? ?? '';
    final isShared = (json['is_shared'] as bool?) ??
        SharedRemoteKey.isSharedRemote(rawRemote);
    return FavoriteItem(
      remote: rawRemote,
      path: json['path'] as String? ?? '',
      name: json['name'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      size: (json['size'] as num?)?.toInt() ?? 0,
      mimeType: json['mime_type'] as String?,
      pinnedAt: (rawPinnedAt != null ? DateTime.tryParse(rawPinnedAt) : null) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      isShared: isShared,
      itemId: json['item_id'] as String?,
      remoteDriveId: json['remote_drive_id'] as String?,
      webUrl: json['web_url'] as String?,
      sharedBy: json['shared_by'] as String?,
      remoteType: json['remote_type'] as String?,
      isMounted: json['is_mounted'] as bool? ?? false,
    );
  }

  factory FavoriteItem.fromSharedItem(
    SharedItem item, {
    DateTime? pinnedAt,
  }) {
    return FavoriteItem(
      remote: SharedRemoteKey.forRemote(item.remote),
      path: item.effectiveStoragePath,
      name: item.name,
      isDir: item.isDir,
      size: item.size,
      mimeType: item.mimeType,
      pinnedAt: pinnedAt ?? DateTime.now(),
      isShared: true,
      itemId: item.id.isNotEmpty ? item.id : null,
      remoteDriveId: item.remoteDriveId,
      webUrl: item.webUrl,
      sharedBy: item.sharedBy,
      remoteType: item.remoteType.isNotEmpty ? item.remoteType : null,
      isMounted: item.isMounted,
    );
  }

  final String remote;
  final String path;
  final String name;
  final bool isDir;
  final int size;
  final String? mimeType;
  final DateTime pinnedAt;
  final bool isShared;
  final String? itemId;
  final String? remoteDriveId;
  final String? webUrl;
  final String? sharedBy;
  final String? remoteType;
  final bool isMounted;

  /// Canonical unique identifier across remotes, shared items, and paths.
  String get storageId {
    if (isShared) {
      final base = SharedRemoteKey.baseRemote(remote);
      final idPart = (itemId != null && itemId!.isNotEmpty)
          ? '${remoteDriveId ?? ''}#$itemId'
          : path;
      return '${SharedRemoteKey.prefix}$base:$idPart';
    }
    return '$remote:$path';
  }

  /// Underlying configured remote name (strips `__uc_shared__:` for shared favorites).
  String get baseRemote => SharedRemoteKey.baseRemote(remote);

  /// Converts this pinned entry into a [CloudItem] for [FileOpenerService].
  CloudItem toCloudItem() {
    return CloudItem(
      name: name,
      path: path,
      isDir: isDir,
      size: size,
      mimeType: mimeType,
      id: itemId,
      remote: remote,
      remoteDriveId: remoteDriveId,
      webUrl: webUrl,
      sharedBy: sharedBy,
      isMounted: isMounted,
    );
  }

  /// Converts a shared pinned favorite back into a [SharedItem].
  SharedItem toSharedItem({String? fallbackRemoteType}) {
    return SharedItem(
      remote: baseRemote,
      remoteType: (remoteType != null && remoteType!.isNotEmpty)
          ? remoteType!
          : (fallbackRemoteType ?? ''),
      id: itemId ?? '',
      remoteDriveId: remoteDriveId,
      name: name,
      path: path,
      isDir: isDir,
      size: size,
      mimeType: mimeType,
      sharedBy: sharedBy,
      webUrl: webUrl,
      isMounted: isMounted,
      isGoogleNativeDoc: SharedItem.isGoogleNativeMime(mimeType),
    );
  }

  Map<String, dynamic> toJson() => {
        'remote': remote,
        'path': path,
        'name': name,
        'is_dir': isDir,
        'size': size,
        if (mimeType != null) 'mime_type': mimeType,
        'pinned_at': pinnedAt.toIso8601String(),
        if (isShared) 'is_shared': true,
        if (itemId != null && itemId!.isNotEmpty) 'item_id': itemId,
        if (remoteDriveId != null && remoteDriveId!.isNotEmpty)
          'remote_drive_id': remoteDriveId,
        if (webUrl != null && webUrl!.isNotEmpty) 'web_url': webUrl,
        if (sharedBy != null && sharedBy!.isNotEmpty) 'shared_by': sharedBy,
        if (remoteType != null && remoteType!.isNotEmpty)
          'remote_type': remoteType,
        if (isMounted) 'is_mounted': true,
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FavoriteItem &&
        other.remote == remote &&
        other.path == path &&
        other.name == name &&
        other.isDir == isDir &&
        other.size == size &&
        other.mimeType == mimeType &&
        other.isShared == isShared &&
        other.itemId == itemId &&
        other.remoteDriveId == remoteDriveId &&
        other.webUrl == webUrl &&
        other.sharedBy == sharedBy &&
        other.remoteType == remoteType &&
        other.isMounted == isMounted;
  }

  @override
  int get hashCode => Object.hash(
        remote,
        path,
        name,
        isDir,
        size,
        mimeType,
        isShared,
        itemId,
        remoteDriveId,
        webUrl,
        sharedBy,
        remoteType,
        isMounted,
      );
}
