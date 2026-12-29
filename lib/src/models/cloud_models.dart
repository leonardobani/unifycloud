import 'dart:convert';
import 'dart:typed_data';

import '../utils/file_format_utils.dart';

/// Represents storage usage and quota information for a cloud remote or local drive.
class StorageQuota { // in bytes, -1 if unknown

  const StorageQuota({
    this.total = -1,
    this.used = -1,
    this.free = -1,
  });

  factory StorageQuota.fromJson(Map<String, dynamic> json) {
    return StorageQuota(
      total: (json['total'] as num?)?.toInt() ?? -1,
      used: (json['used'] as num?)?.toInt() ?? -1,
      free: (json['free'] as num?)?.toInt() ?? -1,
    );
  }
  final int total; // in bytes, -1 if unknown
  final int used; // in bytes, -1 if unknown
  final int free;

  bool get hasData => total > 0 || used > 0 || free > 0;

  int get effectiveTotal {
    if (total >= 0) return total;
    if (used >= 0 && free >= 0) return used + free;
    return 0;
  }

  int get effectiveUsed {
    if (used >= 0) return used;
    if (total >= 0 && free >= 0 && total >= free) return total - free;
    return 0;
  }

  int get effectiveFree {
    if (free >= 0) return free;
    if (total >= 0 && used >= 0 && total >= used) return total - used;
    return 0;
  }

  double get usedPercentage {
    final t = effectiveTotal;
    if (t <= 0) return 0.0;
    final u = effectiveUsed;
    return (u / t).clamp(0.0, 1.0);
  }

  static String formatBytes(int bytes) {
    if (bytes < 0) return '--';
    return FileFormatUtils.formatBytes(
      bytes,
      nonPositivePlaceholder: '0 B',
    );
  }

  Map<String, dynamic> toJson() => {
    'total': total,
    'used': used,
    'free': free,
  };

  @override
  String toString() => 'StorageQuota(total: $total, used: $used, free: $free)';
}

/// Represents a configured cloud remote provider.
class CloudRemote {

  const CloudRemote({
    required this.name,
    required this.type,
    this.description,
    this.remote,
    this.quota,
    this.supportsShared = false,
    this.supportsTrash = false,
  });

  factory CloudRemote.fromJson(Map<String, dynamic> json) {
    return CloudRemote(
      name: json['name'] as String? ?? '',
      type: json['type'] as String? ?? '',
      description: json['description'] as String?,
      remote: json['remote'] as String?,
      quota: json['quota'] != null
          ? StorageQuota.fromJson(json['quota'] as Map<String, dynamic>)
          : null,
      supportsShared: json['supports_shared'] as bool? ?? false,
      supportsTrash: json['supports_trash'] as bool? ?? false,
    );
  }
  final String name;
  final String type;
  final String? description;
  final String? remote;
  final StorageQuota? quota;
  final bool supportsShared;
  final bool supportsTrash;

  bool get isCrypt => type.toLowerCase() == 'crypt';

  CloudRemote copyWith({
    String? name,
    String? type,
    String? description,
    String? remote,
    StorageQuota? quota,
    bool? supportsShared,
    bool? supportsTrash,
  }) {
    return CloudRemote(
      name: name ?? this.name,
      type: type ?? this.type,
      description: description ?? this.description,
      remote: remote ?? this.remote,
      quota: quota ?? this.quota,
      supportsShared: supportsShared ?? this.supportsShared,
      supportsTrash: supportsTrash ?? this.supportsTrash,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'type': type,
    if (description != null) 'description': description,
    if (remote != null) 'remote': remote,
    if (quota != null) 'quota': quota!.toJson(),
    if (supportsShared) 'supports_shared': supportsShared,
    if (supportsTrash) 'supports_trash': supportsTrash,
  };

  @override
  String toString() =>
      'CloudRemote(name: $name, type: $type, remote: $remote, quota: $quota)';
}


/// Represents an item (file or directory) in a cloud remote or local filesystem.
class CloudItem {

  const CloudItem({
    required this.name,
    required this.path,
    required this.isDir,
    required this.size,
    this.modTime,
    this.mimeType,
    this.id,
    this.remote,
    this.remoteDriveId,
    this.webUrl,
    this.sharedBy,
    this.canWrite,
    this.isMounted,
  });

  factory CloudItem.fromJson(Map<String, dynamic> json) {
    DateTime? parsedModTime;
    final rawModTime = json['mod_time'] as String?;
    if (rawModTime != null && rawModTime.isNotEmpty) {
      parsedModTime = DateTime.tryParse(rawModTime);
    }

    return CloudItem(
      name: json['name'] as String? ?? '',
      path: json['path'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      size: (json['size'] as num?)?.toInt() ?? 0,
      modTime: parsedModTime,
      mimeType: json['mime_type'] as String?,
      id: json['id'] as String?,
      remote: json['remote'] as String?,
      remoteDriveId: json['remote_drive_id'] as String?,
      webUrl: json['web_url'] as String?,
      sharedBy: json['shared_by'] as String?,
      canWrite: json['can_write'] as bool?,
      isMounted: json['is_mounted'] as bool?,
    );
  }
  final String name;
  final String path;
  final bool isDir;
  final int size;
  final DateTime? modTime;
  final String? mimeType;
  final String? id;
  final String? remote;
  final String? remoteDriveId;
  final String? webUrl;
  final String? sharedBy;
  final bool? canWrite;
  final bool? isMounted;

  CloudItem copyWith({
    String? name,
    String? path,
    bool? isDir,
    int? size,
    DateTime? modTime,
    String? mimeType,
    String? id,
    String? remote,
    String? remoteDriveId,
    String? webUrl,
    String? sharedBy,
    bool? canWrite,
    bool? isMounted,
  }) {
    return CloudItem(
      name: name ?? this.name,
      path: path ?? this.path,
      isDir: isDir ?? this.isDir,
      size: size ?? this.size,
      modTime: modTime ?? this.modTime,
      mimeType: mimeType ?? this.mimeType,
      id: id ?? this.id,
      remote: remote ?? this.remote,
      remoteDriveId: remoteDriveId ?? this.remoteDriveId,
      webUrl: webUrl ?? this.webUrl,
      sharedBy: sharedBy ?? this.sharedBy,
      canWrite: canWrite ?? this.canWrite,
      isMounted: isMounted ?? this.isMounted,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'path': path,
    'is_dir': isDir,
    'size': size,
    if (modTime != null) 'mod_time': modTime!.toIso8601String(),
    if (mimeType != null) 'mime_type': mimeType,
    if (id != null) 'id': id,
    if (remote != null) 'remote': remote,
    if (remoteDriveId != null) 'remote_drive_id': remoteDriveId,
    if (webUrl != null) 'web_url': webUrl,
    if (sharedBy != null) 'shared_by': sharedBy,
    if (canWrite != null) 'can_write': canWrite,
    if (isMounted != null) 'is_mounted': isMounted,
  };

  @override
  String toString() => 'CloudItem(name: $name, isDir: $isDir, size: $size)';
}

/// Wrapper for standard response from Rclone Go wrapper.
class RcloneResponse<T> {

  const RcloneResponse({
    required this.success,
    this.error,
    this.data,
  });

  factory RcloneResponse.fromJson(
    String jsonString,
    T Function(dynamic json) fromJsonData,
  ) {
    final map = jsonDecode(jsonString) as Map<String, dynamic>;
    final success = map['success'] as bool? ?? false;
    final error = map['error'] as String?;
    final rawData = map['data'];

    return RcloneResponse<T>(
      success: success,
      error: error,
      data: success && rawData != null ? fromJsonData(rawData) : null,
    );
  }
  final bool success;
  final String? error;
  final T? data;
}

/// Result returned by Go's zero-full-download `GetThumbnail` FFI endpoint.
class ThumbnailFetchResult {
  const ThumbnailFetchResult({
    this.bytes,
    this.mimeType,
    this.source = 'unsupported',
  });

  factory ThumbnailFetchResult.fromJson(Map<String, dynamic> json) {
    final rawBase64 = json['bytes_base64'] as String?;
    Uint8List? decoded;
    if (rawBase64 != null && rawBase64.isNotEmpty) {
      try {
        decoded = base64Decode(rawBase64);
      } catch (_) {
        decoded = null;
      }
    }
    return ThumbnailFetchResult(
      bytes: decoded,
      mimeType: json['mime_type'] as String?,
      source: (json['source'] as String?) ?? 'unsupported',
    );
  }

  final Uint8List? bytes;
  final String? mimeType;
  final String source;

  bool get hasBytes => bytes != null && bytes!.isNotEmpty;
}
