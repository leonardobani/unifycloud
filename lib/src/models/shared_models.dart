import 'cloud_models.dart';

/// Utilities for UnifyCloud's standalone per-cloud "Shared with me" virtual remotes.
///
/// Mirrors [DeviceMount]'s virtual remote key pattern so each sharing-capable cloud
/// (`__uc_shared__:<remote>`) works seamlessly across Home cards, Explorer panes &
/// dropdowns, Global Search scope filtering, Thumbnails, and Pinned Favorites.
class SharedRemoteKey {
  const SharedRemoteKey._();

  static const String prefix = '__uc_shared__:';

  /// Returns the virtual shared remote identifier for [baseRemote].
  static String forRemote(String baseRemote) {
    final clean = baseRemote.trim();
    if (clean.startsWith(prefix)) return clean;
    return '$prefix$clean';
  }

  /// Whether [remote] represents a virtual "Shared with me" source.
  static bool isSharedRemote(String? remote) {
    if (remote == null) return false;
    final trimmed = remote.trim();
    return trimmed.startsWith(prefix) && trimmed.length > prefix.length;
  }

  /// Extracts the underlying configured remote name from [remote].
  static String baseRemote(String remote) {
    final trimmed = remote.trim();
    if (trimmed.startsWith(prefix)) {
      return trimmed.substring(prefix.length).trim();
    }
    return trimmed;
  }
}

/// Represents a file or folder shared with the user on a supported cloud provider.
class SharedItem {
  const SharedItem({
    required this.remote,
    required this.remoteType,
    required this.id,
    this.remoteDriveId,
    required this.name,
    required this.path,
    required this.isDir,
    required this.size,
    this.modTime,
    this.sharedTime,
    this.mimeType,
    this.sharedBy,
    this.sharedByEmail,
    this.webUrl,
    this.canWrite = false,
    this.canDownload,
    this.isMounted = false,
    this.isGoogleNativeDoc = false,
    this.resourceKey,
  });

  factory SharedItem.fromJson(Map<String, dynamic> json) {
    DateTime? parseTime(String? raw) =>
        (raw != null && raw.isNotEmpty) ? DateTime.tryParse(raw) : null;

    final mime = json['mime_type'] as String?;
    final rawNative = json['is_google_native_doc'] as bool?;
    return SharedItem(
      remote: SharedRemoteKey.baseRemote(json['remote'] as String? ?? ''),
      remoteType: (json['remote_type'] as String? ?? '').trim().toLowerCase(),
      id: json['id'] as String? ?? '',
      remoteDriveId: _nonEmpty(json['remote_drive_id'] as String?),
      name: json['name'] as String? ?? '',
      path: json['path'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      size: (json['size'] as num?)?.toInt() ?? 0,
      modTime: parseTime(json['mod_time'] as String?),
      sharedTime: parseTime(json['shared_time'] as String?),
      mimeType: _nonEmpty(mime),
      sharedBy: _nonEmpty(json['shared_by'] as String?),
      sharedByEmail: _nonEmpty(json['shared_by_email'] as String?),
      webUrl: _nonEmpty(json['web_url'] as String?),
      canWrite: json['can_write'] as bool? ?? false,
      canDownload: json['can_download'] as bool?,
      isMounted: json['is_mounted'] as bool? ?? false,
      isGoogleNativeDoc: rawNative ?? isGoogleNativeMime(mime),
      resourceKey: _nonEmpty(json['resource_key'] as String?),
    );
  }

  /// Reconstructs a [SharedItem] from a Global Search [CloudItem] hit whose remote
  /// is a virtual shared remote (`__uc_shared__:<remote>`).
  factory SharedItem.fromCloudItem(
    CloudItem item, {
    String? remote,
    String? remoteType,
  }) {
    final effectiveRemote = SharedRemoteKey.baseRemote(
      (remote != null && remote.trim().isNotEmpty)
          ? remote
          : (item.remote ?? ''),
    );
    var itemId = item.id ?? '';
    var driveId = _nonEmpty(item.remoteDriveId);
    if (itemId.contains('#')) {
      final idx = itemId.indexOf('#');
      if (idx > 0 && idx < itemId.length - 1) {
        driveId ??= itemId.substring(0, idx);
        itemId = itemId.substring(idx + 1);
      }
    }

    return SharedItem(
      remote: effectiveRemote,
      remoteType: (remoteType ?? '').trim().toLowerCase(),
      id: itemId,
      remoteDriveId: driveId,
      name: item.name,
      path: item.path,
      isDir: item.isDir,
      size: item.size,
      modTime: item.modTime,
      mimeType: item.mimeType,
      sharedBy: item.sharedBy,
      webUrl: item.webUrl,
      canWrite: item.canWrite ?? false,
      isMounted: item.isMounted ?? false,
      isGoogleNativeDoc: isGoogleNativeMime(item.mimeType),
    );
  }

  final String remote;
  final String remoteType;
  final String id;
  final String? remoteDriveId;
  final String name;
  final String path;
  final bool isDir;
  final int size;
  final DateTime? modTime;
  final DateTime? sharedTime;
  final String? mimeType;
  final String? sharedBy;
  final String? sharedByEmail;
  final String? webUrl;
  final bool canWrite;
  final bool? canDownload;
  final bool isMounted;
  final bool isGoogleNativeDoc;
  final String? resourceKey;

  static String? _nonEmpty(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  static bool isGoogleNativeMime(String? mime) {
    final m = (mime ?? '').trim().toLowerCase();
    return m.startsWith('application/vnd.google-apps.') &&
        m != 'application/vnd.google-apps.folder' &&
        m != 'application/vnd.google-apps.shortcut';
  }

  /// Whether Google Drive's `/files/{id}/export` endpoint supports exporting
  /// this Google Workspace MIME type into a standalone file.
  ///
  /// Non-exportable types (e.g. Google My Maps, Forms, Sites, Jamboard) return
  /// `false` and should be opened directly in the browser via `webUrl`.
  static bool isExportableGoogleNativeMime(String? mime) {
    switch ((mime ?? '').trim().toLowerCase()) {
      case 'application/vnd.google-apps.document':
      case 'application/vnd.google-apps.spreadsheet':
      case 'application/vnd.google-apps.presentation':
      case 'application/vnd.google-apps.drawing':
      case 'application/vnd.google-apps.script':
        return true;
      default:
        return false;
    }
  }

  /// Virtual remote key (`__uc_shared__:<remote>`).
  String get virtualRemote => SharedRemoteKey.forRemote(remote);

  /// Identifier understood by Go's `GetThumbnail` endpoint (`driveId#itemId` for
  /// cross-drive OneDrive items, `id` for Google Drive).
  String? get effectiveThumbnailId {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;
    if (remoteType.toLowerCase() == 'onedrive') {
      final cleanDrive = remoteDriveId?.trim() ?? '';
      if (cleanDrive.isNotEmpty && !cleanId.contains('#')) {
        return '$cleanDrive#$cleanId';
      }
    }
    return cleanId;
  }

  /// Export file extension for exportable Google Workspace native documents
  /// (`.docx`, `.xlsx`, `.pptx`, `.pdf`, `.json`), or empty string for normal
  /// binary files and unexportable Google Workspace items (Maps, Forms, Sites).
  String get exportExtension {
    if (!isGoogleNativeDoc && !isGoogleNativeMime(mimeType)) return '';
    switch ((mimeType ?? '').trim().toLowerCase()) {
      case 'application/vnd.google-apps.document':
        return '.docx';
      case 'application/vnd.google-apps.spreadsheet':
        return '.xlsx';
      case 'application/vnd.google-apps.presentation':
        return '.pptx';
      case 'application/vnd.google-apps.drawing':
        return '.pdf';
      case 'application/vnd.google-apps.script':
        return '.json';
      default:
        return '';
    }
  }

  /// Filename to use when downloading/exporting locally or copying to another cloud.
  String get effectiveDownloadName {
    final ext = exportExtension;
    if (ext.isEmpty) return name;
    if (name.toLowerCase().endsWith(ext)) return name;
    return '$name$ext';
  }

  /// Stable non-empty identifier path for favorites and cache keys.
  String get effectiveStoragePath {
    if (path.trim().isNotEmpty) return path.trim();
    if (id.trim().isNotEmpty) return id.trim();
    return name;
  }

  /// Whether direct download / Copy to My Cloud is supported for this item.
  bool get supportsDirectDownload {
    if (isDir) return false;
    if (canDownload != null) return canDownload!;
    final type = remoteType.toLowerCase();
    if (type == 'drive') {
      if (id.trim().isEmpty) return false;
      if (isGoogleNativeMime(mimeType) &&
          !isExportableGoogleNativeMime(mimeType)) {
        return false;
      }
      return true;
    }
    if (type == 'onedrive' ||
        type == 'mega' ||
        type == 'pcloud' ||
        type == 'kdrive' ||
        type == 'box') {
      return id.trim().isNotEmpty;
    }
    if (type == 'webdav' || type == 'yandex' || type == 'google photos') {
      return path.trim().isNotEmpty;
    }
    if (type == 'koofr' || type == 'seafile') {
      return (remoteDriveId?.trim().isNotEmpty ?? false) &&
          path.trim().isNotEmpty;
    }
    if (type == 'dropbox') {
      if (isMounted && path.trim().isNotEmpty) return true;
      final lowerUrl = (webUrl ?? '').toLowerCase();
      return lowerUrl.contains('dropbox.com/s/') ||
          lowerUrl.contains('dropbox.com/scl/fi/') ||
          lowerUrl.contains('dropbox.com/scl/fo/') ||
          lowerUrl.contains('dropbox.com/sh/');
    }
    return false;
  }

  /// Converts to a [CloudItem] for shared widgets such as `FileThumbnail` and `FileTypeIcon`.
  CloudItem toCloudItem() {
    return CloudItem(
      name: name,
      path: path.isNotEmpty ? path : name,
      isDir: isDir,
      size: size,
      modTime: modTime ?? sharedTime,
      mimeType: mimeType,
      id: effectiveThumbnailId,
      remote: virtualRemote,
      remoteDriveId: remoteDriveId,
      webUrl: webUrl,
      sharedBy: sharedBy,
      canWrite: canWrite,
      isMounted: isMounted,
    );
  }

  Map<String, dynamic> toJson() => {
        'remote': remote,
        'remote_type': remoteType,
        'id': id,
        if (remoteDriveId != null) 'remote_drive_id': remoteDriveId,
        'name': name,
        'path': path,
        'is_dir': isDir,
        'size': size,
        if (modTime != null) 'mod_time': modTime!.toIso8601String(),
        if (sharedTime != null) 'shared_time': sharedTime!.toIso8601String(),
        if (mimeType != null) 'mime_type': mimeType,
        if (sharedBy != null) 'shared_by': sharedBy,
        if (sharedByEmail != null) 'shared_by_email': sharedByEmail,
        if (webUrl != null) 'web_url': webUrl,
        'can_write': canWrite,
        if (canDownload != null) 'can_download': canDownload,
        'is_mounted': isMounted,
        if (isGoogleNativeDoc) 'is_google_native_doc': true,
        if (resourceKey != null) 'resource_key': resourceKey,
      };
}

/// Response returned by `ListSharedWithMe`.
class SharedListResult {
  const SharedListResult({
    this.items = const [],
    this.warning,
  });

  factory SharedListResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    final rawWarning = json['warning'] as String?;
    return SharedListResult(
      items: rawItems
          .map((e) => SharedItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      warning: (rawWarning != null && rawWarning.trim().isNotEmpty)
          ? rawWarning.trim()
          : null,
    );
  }

  final List<SharedItem> items;
  final String? warning;
}

/// One breadcrumb level when drilling down inside a shared folder hierarchy.
class SharedBreadcrumb {
  const SharedBreadcrumb({
    required this.label,
    this.folderId = '',
    this.remoteDriveId = '',
    this.folderPath = '',
  });

  final String label;
  final String folderId;
  final String remoteDriveId;
  final String folderPath;

  /// Cache key uniquely identifying this folder level within a shared remote.
  String get cacheKey => '$folderId|$remoteDriveId|$folderPath';
}

/// Request payload sent to Go's `StartSharedTransfer` FFI function.
class SharedTransferRequest {
  const SharedTransferRequest({
    required this.remote,
    this.remoteType,
    this.itemId,
    this.remoteDriveId,
    this.itemPath,
    required this.itemName,
    this.mimeType,
    this.size = 0,
    this.isMounted = false,
    this.webUrl,
    this.resourceKey,
    required this.dstRemote,
    required this.dstPath,
  });

  factory SharedTransferRequest.fromSharedItem({
    required SharedItem item,
    required String dstRemote,
    required String dstPath,
  }) {
    return SharedTransferRequest(
      remote: item.remote,
      remoteType: item.remoteType,
      itemId: item.id,
      remoteDriveId: item.remoteDriveId,
      itemPath: item.path,
      itemName: item.effectiveDownloadName,
      mimeType: item.mimeType,
      size: item.size,
      isMounted: item.isMounted,
      webUrl: item.webUrl,
      resourceKey: item.resourceKey,
      dstRemote: dstRemote,
      dstPath: dstPath,
    );
  }

  final String remote;
  final String? remoteType;
  final String? itemId;
  final String? remoteDriveId;
  final String? itemPath;
  final String itemName;
  final String? mimeType;
  final int size;
  final bool isMounted;
  final String? webUrl;
  final String? resourceKey;
  final String dstRemote;
  final String dstPath;

  Map<String, dynamic> toJson() => {
        'remote': SharedRemoteKey.baseRemote(remote),
        if (remoteType != null && remoteType!.isNotEmpty)
          'remote_type': remoteType,
        if (itemId != null && itemId!.isNotEmpty) 'item_id': itemId,
        if (remoteDriveId != null && remoteDriveId!.isNotEmpty)
          'remote_drive_id': remoteDriveId,
        if (itemPath != null && itemPath!.isNotEmpty) 'item_path': itemPath,
        'item_name': itemName,
        if (mimeType != null && mimeType!.isNotEmpty) 'mime_type': mimeType,
        if (size > 0) 'size': size,
        if (isMounted) 'is_mounted': true,
        if (webUrl != null && webUrl!.isNotEmpty) 'web_url': webUrl,
        if (resourceKey != null && resourceKey!.isNotEmpty)
          'resource_key': resourceKey,
        'dst_remote': dstRemote,
        'dst_path': dstPath,
      };
}

/// Result returned by Go's `GetWebOpenURL` FFI function.
class WebOpenUrlResult {
  const WebOpenUrlResult({
    this.url,
    this.mimeType,
  });

  factory WebOpenUrlResult.fromJson(Map<String, dynamic> json) {
    final rawUrl = (json['url'] as String?)?.trim();
    final rawMime = (json['mime_type'] as String?)?.trim();
    return WebOpenUrlResult(
      url: (rawUrl != null && rawUrl.isNotEmpty) ? rawUrl : null,
      mimeType: (rawMime != null && rawMime.isNotEmpty) ? rawMime : null,
    );
  }

  final String? url;
  final String? mimeType;

  bool get hasUrl => url != null && url!.isNotEmpty;
}
