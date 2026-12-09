import 'dart:io';
import 'dart:typed_data';

import '../services/file_opener_service.dart';
import 'cloud_models.dart';
import 'settings_models.dart';
import 'shared_models.dart';

/// Alias for [PhotoQuickPeekEntry] when representing photos, videos, or PDFs.
typedef QuickPeekEntry = PhotoQuickPeekEntry;

/// Origin category for an image displayed inside [PhotoQuickPeekScreen].
///
/// Controls safety guards (read-only Shared items, zero-leak Crypt E2E vaults,
/// local disk direct paths, and context-aware bottom actions).
enum QuickPeekSourceKind {
  normalCloud,
  localDisk,
  sharedWithMe,
  cryptVault,
  resolvedLink,
}

/// Progressive rendering stage for an active photo inside QuickPeek.
enum PhotoQuickPeekStage {
  loading,
  thumbnailPlaceholder,
  hdPreview,
  fullOriginal,
  unsupportedFormat,
  error,
}

/// Immutable descriptor for a single photo entry inside the QuickPeek viewer.
class PhotoQuickPeekEntry {
  const PhotoQuickPeekEntry({
    required this.item,
    required this.remote,
    required this.sourceKind,
    this.mediaType = QuickPeekMediaType.photos,
    this.currentPath,
    this.remoteType,
    this.sharedItem,
    this.displaySourceName,
  });

  /// Creates an entry from a normal or local File Explorer / Search / Favorite item.
  factory PhotoQuickPeekEntry.fromCloudItem({
    required CloudItem item,
    required String remote,
    String? currentPath,
    String? remoteType,
    String? displaySourceName,
    bool isLocal = false,
  }) {
    final normalizedType = remoteType?.trim().toLowerCase();
    final isSharedKey = SharedRemoteKey.isSharedRemote(remote);
    if (isSharedKey) {
      final shared = SharedItem.fromCloudItem(
        item,
        remote: remote,
        remoteType: normalizedType,
      );
      return PhotoQuickPeekEntry.fromSharedItem(
        sharedItem: shared,
        displaySourceName: displaySourceName,
      );
    }

    final QuickPeekSourceKind kind;
    if (isLocal || normalizedType == 'local') {
      kind = QuickPeekSourceKind.localDisk;
    } else if (normalizedType == 'crypt') {
      kind = QuickPeekSourceKind.cryptVault;
    } else {
      kind = QuickPeekSourceKind.normalCloud;
    }

    final detectedType = FileOpenerService.classifyQuickPeekMedia(
          item,
          remoteType: normalizedType,
        ) ??
        QuickPeekMediaType.photos;

    return PhotoQuickPeekEntry(
      item: item,
      remote: remote,
      currentPath: currentPath,
      remoteType: normalizedType,
      sourceKind: kind,
      mediaType: detectedType,
      displaySourceName: displaySourceName ?? remote,
    );
  }

  /// Creates an entry from a Shared with Me item or a resolved cloud link.
  factory PhotoQuickPeekEntry.fromSharedItem({
    required SharedItem sharedItem,
    QuickPeekSourceKind sourceKind = QuickPeekSourceKind.sharedWithMe,
    String? displaySourceName,
  }) {
    final detectedType = FileOpenerService.classifyQuickPeekSharedMedia(
          sharedItem,
        ) ??
        QuickPeekMediaType.photos;
    return PhotoQuickPeekEntry(
      item: sharedItem.toCloudItem(),
      remote: sharedItem.virtualRemote,
      remoteType: sharedItem.remoteType.trim().toLowerCase(),
      sharedItem: sharedItem,
      sourceKind: sourceKind,
      mediaType: detectedType,
      displaySourceName: displaySourceName ?? sharedItem.remote,
    );
  }

  final CloudItem item;
  final String remote;
  final String? currentPath;
  final String? remoteType;
  final SharedItem? sharedItem;
  final QuickPeekSourceKind sourceKind;
  final QuickPeekMediaType mediaType;
  final String? displaySourceName;

  bool get isVideo => mediaType == QuickPeekMediaType.videos;
  bool get isPdf => mediaType == QuickPeekMediaType.pdfs;
  bool get isPhoto => mediaType == QuickPeekMediaType.photos;

  bool get isShared =>
      sharedItem != null ||
      sourceKind == QuickPeekSourceKind.sharedWithMe ||
      sourceKind == QuickPeekSourceKind.resolvedLink;

  bool get isCryptVault =>
      sourceKind == QuickPeekSourceKind.cryptVault ||
      remoteType?.toLowerCase() == 'crypt';

  bool get isLocal =>
      sourceKind == QuickPeekSourceKind.localDisk ||
      remoteType?.toLowerCase() == 'local';

  bool get isReadOnly => isShared;

  bool get canDownload =>
      !isLocal && (!isShared || (sharedItem?.supportsDirectDownload ?? false));

  bool get canDelete => !isShared;

  bool get canRename => !isShared;

  bool get canShareLink => !isLocal && !isCryptVault;

  /// Canonical storage path for caching, display, and transfer operations.
  String get canonicalPath {
    if (sharedItem != null) {
      return sharedItem!.effectiveStoragePath;
    }
    return resolveRemoteItemPath(item.path, currentPath);
  }

  /// File identifier formatted for Go's `GetThumbnail` endpoint (`driveId#itemId` on OneDrive).
  String? get effectiveThumbnailId {
    if (sharedItem != null) {
      return sharedItem!.effectiveThumbnailId;
    }
    final cleanId = item.id?.trim() ?? '';
    if (cleanId.isEmpty) return null;
    final driveId = item.remoteDriveId?.trim() ?? '';
    if (driveId.isNotEmpty && !cleanId.contains('#')) {
      return '$driveId#$cleanId';
    }
    return cleanId;
  }

  /// Unique key identifying this entry version across caches and page view state.
  String get stableKey {
    final modIso = item.modTime?.toUtc().toIso8601String() ?? '';
    return '${remote.trim()}::$canonicalPath::${item.id ?? ''}::${item.size}::$modIso';
  }

  /// Human-readable web URL if available (e.g. Shared with Me / resolved link).
  String? get webUrl {
    final sharedUrl = sharedItem?.webUrl?.trim();
    if (sharedUrl != null && sharedUrl.isNotEmpty) return sharedUrl;
    final itemUrl = item.webUrl?.trim();
    if (itemUrl != null && itemUrl.isNotEmpty) return itemUrl;
    return null;
  }

  PhotoQuickPeekEntry copyWithItem(CloudItem updatedItem) {
    return PhotoQuickPeekEntry(
      item: updatedItem,
      remote: remote,
      currentPath: currentPath,
      remoteType: remoteType,
      sharedItem: sharedItem,
      sourceKind: sourceKind,
      mediaType: mediaType,
      displaySourceName: displaySourceName,
    );
  }
}

/// Resolved visual payload and metadata for a photo inside [PhotoQuickPeekScreen].
class PhotoQuickPeekLoadResult {
  const PhotoQuickPeekLoadResult({
    required this.stage,
    this.localFile,
    this.bytes,
    this.source,
    this.errorMessage,
    this.canUpgradeToOriginal = false,
  });

  const PhotoQuickPeekLoadResult.loading()
      : stage = PhotoQuickPeekStage.loading,
        localFile = null,
        bytes = null,
        source = null,
        errorMessage = null,
        canUpgradeToOriginal = false;

  const PhotoQuickPeekLoadResult.thumbnailPlaceholder({
    this.localFile,
    this.bytes,
    this.source = 'thumbnail',
  })  : stage = PhotoQuickPeekStage.thumbnailPlaceholder,
        errorMessage = null,
        canUpgradeToOriginal = false;

  const PhotoQuickPeekLoadResult.hdPreview({
    required Uint8List this.bytes,
    required String this.source,
    this.canUpgradeToOriginal = true,
  })  : stage = PhotoQuickPeekStage.hdPreview,
        localFile = null,
        errorMessage = null;

  const PhotoQuickPeekLoadResult.fullOriginal({
    required File this.localFile,
    required String this.source,
  })  : stage = PhotoQuickPeekStage.fullOriginal,
        bytes = null,
        errorMessage = null,
        canUpgradeToOriginal = false;

  const PhotoQuickPeekLoadResult.unsupportedFormat({
    this.source = 'unsupported',
  })  : stage = PhotoQuickPeekStage.unsupportedFormat,
        localFile = null,
        bytes = null,
        errorMessage = null,
        canUpgradeToOriginal = false;

  const PhotoQuickPeekLoadResult.error(String message)
      : stage = PhotoQuickPeekStage.error,
        localFile = null,
        bytes = null,
        source = null,
        errorMessage = message,
        canUpgradeToOriginal = false;

  final PhotoQuickPeekStage stage;
  final File? localFile;
  final Uint8List? bytes;
  final String? source;
  final String? errorMessage;
  final bool canUpgradeToOriginal;

  bool get hasImage =>
      localFile != null || (bytes != null && bytes!.isNotEmpty);

  bool get isHdPreview => stage == PhotoQuickPeekStage.hdPreview;
  bool get isFullOriginal => stage == PhotoQuickPeekStage.fullOriginal;
}
