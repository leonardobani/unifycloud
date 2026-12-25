import 'cloud_models.dart';

/// Utilities for UnifyCloud's per-cloud Trash / Recycle Bin virtual remotes.
///
/// Mirrors [SharedRemoteKey] (`__uc_trash__:<remote>`) so each trash-capable
/// cloud can switch cleanly between Private, Shared, and Trash inside any
/// Explorer pane.
class TrashRemoteKey {
  const TrashRemoteKey._();

  static const String prefix = '__uc_trash__:';

  /// Returns the virtual trash remote identifier for [baseRemote].
  static String forRemote(String baseRemote) {
    final clean = baseRemote.trim();
    if (clean.startsWith(prefix)) return clean;
    return '$prefix$clean';
  }

  /// Whether [remote] represents a virtual Trash source.
  static bool isTrashRemote(String? remote) {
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

/// Represents a deleted file or folder inside a cloud provider's Trash.
class TrashItem {
  const TrashItem({
    required this.remote,
    required this.remoteType,
    required this.id,
    required this.name,
    this.originalPath,
    required this.isDir,
    required this.size,
    this.modTime,
    this.trashedTime,
    this.mimeType,
    this.webUrl,
    this.canRestore = true,
    this.canDeletePermanently = true,
  });

  factory TrashItem.fromJson(Map<String, dynamic> json) {
    DateTime? parseTime(String? raw) =>
        (raw != null && raw.isNotEmpty) ? DateTime.tryParse(raw) : null;
    String? nonEmpty(String? raw) {
      final trimmed = raw?.trim();
      return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    }

    return TrashItem(
      remote: TrashRemoteKey.baseRemote(json['remote'] as String? ?? ''),
      remoteType: (json['remote_type'] as String? ?? '').trim().toLowerCase(),
      id: (json['id'] as String? ?? '').trim(),
      name: json['name'] as String? ?? '',
      originalPath: nonEmpty(json['original_path'] as String?),
      isDir: json['is_dir'] as bool? ?? false,
      size: (json['size'] as num?)?.toInt() ?? 0,
      modTime: parseTime(json['mod_time'] as String?),
      trashedTime: parseTime(json['trashed_time'] as String?),
      mimeType: nonEmpty(json['mime_type'] as String?),
      webUrl: nonEmpty(json['web_url'] as String?),
      canRestore: json['can_restore'] as bool? ?? true,
      canDeletePermanently: json['can_delete_permanently'] as bool? ?? true,
    );
  }

  final String remote;
  final String remoteType;
  final String id;
  final String name;
  final String? originalPath;
  final bool isDir;
  final int size;
  final DateTime? modTime;
  final DateTime? trashedTime;
  final String? mimeType;
  final String? webUrl;
  final bool canRestore;
  final bool canDeletePermanently;

  /// Virtual remote key (`__uc_trash__:<remote>`).
  String get virtualRemote => TrashRemoteKey.forRemote(remote);

  /// Converts to a lightweight [CloudItem] for shared icon helpers.
  CloudItem toCloudItem() {
    return CloudItem(
      name: name,
      path: originalPath ?? name,
      isDir: isDir,
      size: size,
      modTime: trashedTime ?? modTime,
      mimeType: mimeType,
      id: id,
      remote: virtualRemote,
      webUrl: webUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'remote': remote,
        'remote_type': remoteType,
        'id': id,
        'name': name,
        if (originalPath != null) 'original_path': originalPath,
        'is_dir': isDir,
        'size': size,
        if (modTime != null) 'mod_time': modTime!.toIso8601String(),
        if (trashedTime != null) 'trashed_time': trashedTime!.toIso8601String(),
        if (mimeType != null) 'mime_type': mimeType,
        if (webUrl != null) 'web_url': webUrl,
        'can_restore': canRestore,
        'can_delete_permanently': canDeletePermanently,
      };
}

/// Response returned by `ListTrash`.
class TrashListResult {
  const TrashListResult({
    this.items = const [],
    this.supportsEmptyTrash = false,
    this.warning,
    this.webTrashUrl,
  });

  factory TrashListResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    final rawWarning = json['warning'] as String?;
    final rawWebTrashUrl = json['web_trash_url'] as String?;
    return TrashListResult(
      items: rawItems
          .map((e) => TrashItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      supportsEmptyTrash: json['supports_empty_trash'] as bool? ?? false,
      warning: (rawWarning != null && rawWarning.trim().isNotEmpty)
          ? rawWarning.trim()
          : null,
      webTrashUrl:
          (rawWebTrashUrl != null && rawWebTrashUrl.trim().isNotEmpty)
              ? rawWebTrashUrl.trim()
              : null,
    );
  }

  final List<TrashItem> items;
  final bool supportsEmptyTrash;
  final String? warning;
  final String? webTrashUrl;
}
