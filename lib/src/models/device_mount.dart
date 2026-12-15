import 'package:path/path.dart' as p;

import 'cloud_models.dart';

/// Hardware / storage category of a mounted device volume.
enum DeviceMountKind {
  internal,
  usb,
  sdCard,
  ssd,
  hdd,
  external,
}

/// Prefix used for ephemeral in-memory rclone remotes backing discovered device mounts.
const String kDeviceMountRemotePrefix = '__uc_mount_';

/// Represents a mounted storage volume on the host device (internal disk, USB, SD, HDD, SSD).
class DeviceMount {
  const DeviceMount({
    required this.id,
    required this.remoteName,
    required this.label,
    required this.mountPath,
    required this.kind,
    this.isRemovable = false,
    this.isReadOnly = false,
    this.isEditable = true,
    this.isSystemMount = false,
    this.filesystem,
    this.quota,
  });

  final String id;
  final String remoteName;
  final String label;
  final String mountPath;
  final DeviceMountKind kind;
  final bool isRemovable;
  final bool isReadOnly;
  final bool isEditable;
  final bool isSystemMount;
  final String? filesystem;
  final StorageQuota? quota;

  DeviceMount copyWith({
    String? id,
    String? remoteName,
    String? label,
    String? mountPath,
    DeviceMountKind? kind,
    bool? isRemovable,
    bool? isReadOnly,
    bool? isEditable,
    bool? isSystemMount,
    String? filesystem,
    StorageQuota? quota,
  }) {
    return DeviceMount(
      id: id ?? this.id,
      remoteName: remoteName ?? this.remoteName,
      label: label ?? this.label,
      mountPath: mountPath ?? this.mountPath,
      kind: kind ?? this.kind,
      isRemovable: isRemovable ?? this.isRemovable,
      isReadOnly: isReadOnly ?? this.isReadOnly,
      isEditable: isEditable ?? this.isEditable,
      isSystemMount: isSystemMount ?? this.isSystemMount,
      filesystem: filesystem ?? this.filesystem,
      quota: quota ?? this.quota,
    );
  }

  /// Converts this mount into a [CloudRemote] for interoperability with explorer/transfer UI.
  CloudRemote toCloudRemote() {
    return CloudRemote(
      name: remoteName,
      type: 'local',
      description: label,
      remote: mountPath,
      quota: quota,
    );
  }

  /// Returns `true` if [remoteName] is an ephemeral auto-discovered device mount ID.
  static bool isDeviceMountRemoteName(String? remoteName) {
    return remoteName != null && remoteName.startsWith(kDeviceMountRemotePrefix);
  }

  /// Resolves [localPath] relative to [rootPath] as a normalized POSIX path
  /// (`""` when equal to [rootPath]), or `null` if [localPath] is outside [rootPath].
  static String? relativePosixPathForRoot({
    required String rootPath,
    required String localPath,
  }) {
    final trimmedRoot = rootPath.trim();
    final trimmedTarget = localPath.trim();
    if (trimmedRoot.isEmpty || trimmedTarget.isEmpty) return null;

    final cleanRoot = p.normalize(trimmedRoot);
    final cleanTarget = p.normalize(trimmedTarget);
    if (p.equals(cleanRoot, cleanTarget)) {
      return '';
    }
    if (!p.isWithin(cleanRoot, cleanTarget)) {
      return null;
    }
    final rel = p.relative(cleanTarget, from: cleanRoot);
    if (rel.isEmpty || rel == '.') return '';
    return p
        .split(rel)
        .where((s) => s.isNotEmpty && s != '.')
        .join('/');
  }

  /// Resolves [localPath] relative to this mount's [mountPath], or `null` if outside.
  String? relativePosixPath(String localPath) =>
      relativePosixPathForRoot(rootPath: mountPath, localPath: localPath);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DeviceMount &&
        other.id == id &&
        other.remoteName == remoteName &&
        other.label == label &&
        other.mountPath == mountPath &&
        other.kind == kind &&
        other.isRemovable == isRemovable &&
        other.isReadOnly == isReadOnly &&
        other.isEditable == isEditable &&
        other.isSystemMount == isSystemMount &&
        other.filesystem == filesystem &&
        other.quota?.total == quota?.total &&
        other.quota?.used == quota?.used &&
        other.quota?.free == quota?.free;
  }

  @override
  int get hashCode => Object.hash(
        id,
        remoteName,
        label,
        mountPath,
        kind,
        isRemovable,
        isReadOnly,
        isEditable,
        isSystemMount,
        filesystem,
        quota?.total,
        quota?.used,
        quota?.free,
      );
}
