import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/cloud_models.dart';
import '../models/device_mount.dart';

/// Riverpod provider exposing [DeviceMountsService].
final deviceMountsServiceProvider = Provider<DeviceMountsService>((ref) {
  return DeviceMountsService();
});

/// Cross-platform service that discovers mounted storage volumes (internal storage,
/// USB sticks, SD cards, HDDs, SSDs) on Linux, Android, macOS, and Windows.
class DeviceMountsService {
  DeviceMountsService({
    MethodChannel? androidChannel,
    Future<String> Function()? readLinuxMounts,
    Future<String?> Function(String path)? readSysfsFile,
    Future<List<String>> Function()? listMacVolumes,
    Future<List<String>> Function()? listWindowsDrives,
    this.platformOverride,
  })  : _androidChannel = androidChannel ??
            const MethodChannel('dev.leonardobani.unifycloud/storage_permission'),
        _readLinuxMounts = readLinuxMounts ?? _defaultReadLinuxMounts,
        _readSysfsFile = readSysfsFile ?? _defaultReadSysfsFile,
        _listMacVolumes = listMacVolumes ?? _defaultListMacVolumes,
        _listWindowsDrives = listWindowsDrives ?? _defaultListWindowsDrives;

  final MethodChannel _androidChannel;
  final Future<String> Function() _readLinuxMounts;
  final Future<String?> Function(String path) _readSysfsFile;
  final Future<List<String>> Function() _listMacVolumes;
  final Future<List<String>> Function() _listWindowsDrives;
  final String? platformOverride;

  String get _platform {
    if (platformOverride != null) return platformOverride!;
    if (kIsWeb) return 'web';
    return Platform.operatingSystem;
  }

  static Future<String> _defaultReadLinuxMounts() async {
    final file = File('/proc/mounts');
    if (!file.existsSync()) return '';
    return file.readAsString();
  }

  static Future<String?> _defaultReadSysfsFile(String path) async {
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      return (await file.readAsString()).trim();
    } catch (_) {
      return null;
    }
  }

  static Future<List<String>> _defaultListMacVolumes() async {
    final volumesDir = Directory('/Volumes');
    if (!volumesDir.existsSync()) return const [];
    final paths = <String>[];
    await for (final entity in volumesDir.list(followLinks: false)) {
      if (entity is Directory) {
        paths.add(entity.path);
      }
    }
    return paths;
  }

  static Future<List<String>> _defaultListWindowsDrives() async {
    final drives = <String>[];
    for (var code = 65; code <= 90; code++) {
      final letter = String.fromCharCode(code);
      final root = '$letter:\\';
      try {
        if (Directory(root).existsSync()) {
          drives.add(root);
        }
      } catch (_) {}
    }
    return drives;
  }

  /// Discovers all currently mounted storage volumes on the host OS.
  Future<List<DeviceMount>> discoverMounts() async {
    switch (_platform) {
      case 'linux':
        return _discoverLinuxMounts();
      case 'android':
        return _discoverAndroidMounts();
      case 'macos':
        return _discoverMacOsMounts();
      case 'windows':
        return _discoverWindowsMounts();
      default:
        return const [];
    }
  }

  Future<List<DeviceMount>> _discoverLinuxMounts() async {
    final raw = await _readLinuxMounts();
    if (raw.trim().isEmpty) return const [];

    const ignoredFs = {
      'proc',
      'sysfs',
      'tmpfs',
      'devtmpfs',
      'devpts',
      'cgroup',
      'cgroup2',
      'pstore',
      'efivarfs',
      'bpf',
      'autofs',
      'mqueue',
      'hugetlbfs',
      'debugfs',
      'tracefs',
      'securityfs',
      'configfs',
      'fusectl',
      'selinuxfs',
      'ramfs',
      'overlay',
      'squashfs',
      'fuse.portal',
      'fuse.gvfsd-fuse',
      'rpc_pipefs',
      'binfmt_misc',
      'nsfs',
    };

    final seenPaths = <String>{};
    final usedRemoteNames = <String>{};
    final mounts = <DeviceMount>[];

    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final parts = trimmed.split(RegExp(r'\s+'));
      if (parts.length < 4) continue;

      final device = _unescapeProcMount(parts[0]);
      final mountPath = _unescapeProcMount(parts[1]);
      final fsType = parts[2].toLowerCase();
      final options = parts[3].split(',');

      if (ignoredFs.contains(fsType)) continue;
      if (_isIgnoredLinuxMountPath(mountPath)) continue;
      if (!_isRealLinuxBlockOrMediaMount(device, mountPath, fsType)) continue;
      if (!seenPaths.add(mountPath)) continue;

      final kind = await _classifyLinuxDevice(device, mountPath);
      final label = _buildLinuxLabel(mountPath, kind);
      final isReadOnly = options.contains('ro');
      final remoteName = _uniqueRemoteName(
        base: mountPath == '/' ? 'internal' : p.basename(mountPath),
        used: usedRemoteNames,
      );

      mounts.add(
        DeviceMount(
          id: mountPath,
          remoteName: remoteName,
          label: label,
          mountPath: mountPath,
          kind: kind,
          isRemovable: kind == DeviceMountKind.usb || kind == DeviceMountKind.sdCard,
          isReadOnly: isReadOnly,
          filesystem: fsType,
        ),
      );
    }

    return mounts;
  }

  static bool _isIgnoredLinuxMountPath(String mountPath) {
    if (mountPath == '/boot' || mountPath.startsWith('/boot/')) return true;
    if (mountPath.startsWith('/snap/')) return true;
    if (mountPath.startsWith('/var/lib/docker/')) return true;
    if (mountPath.startsWith('/run/user/')) return true;
    if (mountPath == '/dev' || mountPath.startsWith('/dev/')) return true;
    if (mountPath == '/sys' || mountPath.startsWith('/sys/')) return true;
    if (mountPath == '/proc' || mountPath.startsWith('/proc/')) return true;
    return false;
  }

  static bool _isRealLinuxBlockOrMediaMount(
    String device,
    String mountPath,
    String fsType,
  ) {
    if (mountPath == '/' || mountPath == '/home') return true;
    if (mountPath.startsWith('/run/media/') ||
        mountPath.startsWith('/media/') ||
        mountPath.startsWith('/mnt/')) {
      return true;
    }
    if (device.startsWith('/dev/sd') ||
        device.startsWith('/dev/nvme') ||
        device.startsWith('/dev/mmcblk') ||
        device.startsWith('/dev/vd') ||
        device.startsWith('/dev/mapper/')) {
      return true;
    }
    if (fsType == 'fuseblk' || fsType == 'exfat' || fsType == 'vfat' || fsType == 'ntfs' || fsType == 'ntfs3') {
      return true;
    }
    return false;
  }

  Future<DeviceMountKind> _classifyLinuxDevice(
    String device,
    String mountPath,
  ) async {
    final baseBlock = _extractLinuxBaseBlockDevice(device);
    if (baseBlock != null) {
      if (baseBlock.startsWith('mmcblk')) {
        return DeviceMountKind.sdCard;
      }
      final removable = await _readSysfsFile('/sys/block/$baseBlock/removable');
      if (removable == '1') {
        return DeviceMountKind.usb;
      }
      final rotational = await _readSysfsFile('/sys/block/$baseBlock/queue/rotational');
      if (rotational == '0') {
        return mountPath == '/' ? DeviceMountKind.internal : DeviceMountKind.ssd;
      }
      if (rotational == '1') {
        return mountPath == '/' ? DeviceMountKind.internal : DeviceMountKind.hdd;
      }
    }
    if (mountPath == '/' || mountPath == '/home') {
      return DeviceMountKind.internal;
    }
    if (mountPath.startsWith('/run/media/') || mountPath.startsWith('/media/')) {
      return DeviceMountKind.usb;
    }
    return DeviceMountKind.external;
  }

  static String? _extractLinuxBaseBlockDevice(String device) {
    if (!device.startsWith('/dev/')) return null;
    final name = device.substring(5);
    if (name.startsWith('nvme') || name.startsWith('mmcblk')) {
      final match = RegExp(r'^((?:nvme\d+n\d+)|(?:mmcblk\d+))').firstMatch(name);
      return match?.group(1);
    }
    final match = RegExp(r'^([a-z]+)\d*$').firstMatch(name);
    return match?.group(1);
  }

  static String _buildLinuxLabel(String mountPath, DeviceMountKind kind) {
    if (mountPath == '/') return 'System Disk';
    if (mountPath == '/home') return 'Home';
    final base = p.basename(mountPath);
    if (base.isNotEmpty && base != '/') return base;
    return kind.name.toUpperCase();
  }

  static String _unescapeProcMount(String raw) {
    return raw
        .replaceAll(r'\040', ' ')
        .replaceAll(r'\011', '\t')
        .replaceAll(r'\012', '\n')
        .replaceAll(r'\134', r'\');
  }

  Future<List<DeviceMount>> _discoverAndroidMounts() async {
    try {
      final rawList = await _androidChannel.invokeListMethod<dynamic>('listStorageVolumes');
      if (rawList == null) return const [];

      final usedRemoteNames = <String>{};
      final mounts = <DeviceMount>[];

      for (final entry in rawList) {
        if (entry is! Map) continue;
        final mountPath = (entry['mountPath'] as String? ?? '').trim();
        if (mountPath.isEmpty) continue;

        final isPrimary = entry['isPrimary'] as bool? ?? false;
        final isRemovable = entry['isRemovable'] as bool? ?? !isPrimary;
        final label = (entry['label'] as String? ?? '').trim();
        final totalBytes = (entry['totalBytes'] as num?)?.toInt() ?? -1;
        final freeBytes = (entry['freeBytes'] as num?)?.toInt() ?? -1;
        final usedBytes = (totalBytes >= 0 && freeBytes >= 0 && totalBytes >= freeBytes)
            ? totalBytes - freeBytes
            : -1;

        final lowerLabel = label.toLowerCase();
        final DeviceMountKind kind;
        if (isPrimary) {
          kind = DeviceMountKind.internal;
        } else if (lowerLabel.contains('sd')) {
          kind = DeviceMountKind.sdCard;
        } else if (isRemovable) {
          kind = DeviceMountKind.usb;
        } else {
          kind = DeviceMountKind.external;
        }

        final displayLabel = label.isNotEmpty
            ? label
            : (isPrimary ? 'Internal Storage' : p.basename(mountPath));
        final remoteName = _uniqueRemoteName(
          base: isPrimary ? 'internal' : displayLabel,
          used: usedRemoteNames,
        );

        mounts.add(
          DeviceMount(
            id: mountPath,
            remoteName: remoteName,
            label: displayLabel,
            mountPath: mountPath,
            kind: kind,
            isRemovable: isRemovable,
            quota: totalBytes > 0
                ? StorageQuota(total: totalBytes, used: usedBytes, free: freeBytes)
                : null,
          ),
        );
      }
      return mounts;
    } on MissingPluginException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<DeviceMount>> _discoverMacOsMounts() async {
    final usedRemoteNames = <String>{};
    final mounts = <DeviceMount>[
      DeviceMount(
        id: '/',
        remoteName: _uniqueRemoteName(base: 'macintosh_hd', used: usedRemoteNames),
        label: 'Macintosh HD',
        mountPath: '/',
        kind: DeviceMountKind.internal,
      ),
    ];

    final volumes = await _listMacVolumes();
    for (final volPath in volumes) {
      if (volPath == '/' || volPath.isEmpty) continue;
      final label = p.basename(volPath);
      mounts.add(
        DeviceMount(
          id: volPath,
          remoteName: _uniqueRemoteName(base: label, used: usedRemoteNames),
          label: label,
          mountPath: volPath,
          kind: DeviceMountKind.external,
          isRemovable: true,
        ),
      );
    }
    return mounts;
  }

  Future<List<DeviceMount>> _discoverWindowsMounts() async {
    final drives = await _listWindowsDrives();
    final usedRemoteNames = <String>{};
    final mounts = <DeviceMount>[];

    for (final drive in drives) {
      final letter = drive.replaceAll(':', '').replaceAll(r'\', '').trim();
      final isSystem = letter.toUpperCase() == 'C';
      mounts.add(
        DeviceMount(
          id: drive,
          remoteName: _uniqueRemoteName(base: 'drive_$letter', used: usedRemoteNames),
          label: 'Local Disk (${letter.toUpperCase()}:)',
          mountPath: drive,
          kind: isSystem ? DeviceMountKind.internal : DeviceMountKind.external,
          isRemovable: !isSystem,
        ),
      );
    }
    return mounts;
  }

  static String _uniqueRemoteName({
    required String base,
    required Set<String> used,
  }) {
    final sanitized = base
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final slug = sanitized.isEmpty ? 'disk' : sanitized;
    var candidate = '$kDeviceMountRemotePrefix$slug';
    var suffix = 2;
    while (used.contains(candidate)) {
      candidate = '$kDeviceMountRemotePrefix${slug}_$suffix';
      suffix++;
    }
    used.add(candidate);
    return candidate;
  }
}
