import 'dart:io';
import 'dart:isolate';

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

class _LinuxMountCandidate {
  _LinuxMountCandidate({
    required this.partitionKey,
    required this.device,
    required this.mountPath,
    required this.fsType,
    required this.isReadOnly,
    required this.isSystemMount,
    required this.priority,
  });

  final String partitionKey;
  final String device;
  final String mountPath;
  final String fsType;
  final bool isReadOnly;
  final bool isSystemMount;
  final int priority;
}

/// Cross-platform service that discovers mounted storage volumes (internal storage,
/// USB sticks, SD cards, HDDs, SSDs) on Linux, Android, macOS, and Windows.
class DeviceMountsService {
  DeviceMountsService({
    MethodChannel? androidChannel,
    Future<String> Function()? readLinuxMounts,
    Future<String> Function()? readLinuxMountInfo,
    Future<String?> Function(String path)? readSysfsFile,
    bool Function(String path)? isDirectory,
    Future<bool> Function(String path)? isWritable,
    Future<List<String>> Function()? listMacVolumes,
    Future<List<String>> Function()? listWindowsDrives,
    this.homeDirOverride,
    this.platformOverride,
  })  : _hasCustomDiscoveryOverrides = androidChannel != null ||
            readLinuxMounts != null ||
            readLinuxMountInfo != null ||
            readSysfsFile != null ||
            isDirectory != null ||
            isWritable != null ||
            listMacVolumes != null ||
            listWindowsDrives != null ||
            homeDirOverride != null ||
            platformOverride != null,
        _androidChannel = androidChannel ??
            const MethodChannel('dev.leonardobani.unifycloud/storage_permission'),
        _readLinuxMounts = readLinuxMounts ?? _defaultReadLinuxMounts,
        _readLinuxMountInfo = readLinuxMountInfo ?? _defaultReadLinuxMountInfo,
        _readSysfsFile = readSysfsFile ?? _defaultReadSysfsFile,
        _isDirectory = isDirectory ?? _defaultIsDirectory,
        _isWritable = isWritable ?? _defaultIsWritable,
        _listMacVolumes = listMacVolumes ?? _defaultListMacVolumes,
        _listWindowsDrives = listWindowsDrives ?? _defaultListWindowsDrives;

  final bool _hasCustomDiscoveryOverrides;
  final MethodChannel _androidChannel;
  final Future<String> Function() _readLinuxMounts;
  final Future<String> Function() _readLinuxMountInfo;
  final Future<String?> Function(String path) _readSysfsFile;
  final bool Function(String path) _isDirectory;
  final Future<bool> Function(String path) _isWritable;
  final Future<List<String>> Function() _listMacVolumes;
  final Future<List<String>> Function() _listWindowsDrives;
  final String? homeDirOverride;
  final String? platformOverride;

  static final RegExp _trailingSlashRegex = RegExp(r'/+$');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _nvmeOrMmcRegex = RegExp(r'^((?:nvme\d+n\d+)|(?:mmcblk\d+))');
  static final RegExp _sdBlockRegex = RegExp(r'^([a-z]+)\d*$');
  static final RegExp _nonAlphaNumRegex = RegExp('[^a-z0-9]+');
  static final RegExp _edgeUnderscoreRegex = RegExp(r'^_+|_+$');

  String get _platform {
    if (platformOverride != null) return platformOverride!;
    if (kIsWeb) return 'web';
    return Platform.operatingSystem;
  }

  String? get _homeDir {
    final raw = homeDirOverride ??
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'];
    if (raw == null || raw.trim().isEmpty) return null;
    return raw.trim().replaceAll(_trailingSlashRegex, '');
  }

  static Future<String> _defaultReadLinuxMounts() async {
    return Isolate.run(() {
      final file = File('/proc/mounts');
      if (!file.existsSync()) return '';
      return file.readAsStringSync();
    });
  }

  static Future<String> _defaultReadLinuxMountInfo() async {
    return Isolate.run(() {
      final file = File('/proc/self/mountinfo');
      if (!file.existsSync()) return '';
      return file.readAsStringSync();
    });
  }

  static bool _defaultIsDirectory(String path) {
    try {
      return FileSystemEntity.isDirectorySync(path);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _defaultIsWritable(String path) async {
    try {
      if (Platform.isLinux || Platform.isMacOS) {
        final stat = await FileStat.stat(path);
        if (stat.type == FileSystemEntityType.notFound) return false;
        // Fast path: world-writable directories skip spawning a subprocess
        if ((stat.mode & 0x002) != 0) return true;
        final res = await Process.run('test', ['-w', path])
            .timeout(const Duration(seconds: 2));
        return res.exitCode == 0;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> _defaultReadSysfsFile(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      return (await file.readAsString()).trim();
    } catch (_) {
      return null;
    }
  }

  static Future<List<String>> _defaultListMacVolumes() async {
    return Isolate.run(() {
      final volumesDir = Directory('/Volumes');
      if (!volumesDir.existsSync()) return const <String>[];
      final paths = <String>[];
      for (final entity in volumesDir.listSync(followLinks: false)) {
        if (entity is Directory) {
          paths.add(entity.path);
        }
      }
      return paths;
    });
  }

  static Future<List<String>> _defaultListWindowsDrives() async {
    return Isolate.run(() {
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
    });
  }

  /// Discovers mounted storage volumes on the host OS.
  ///
  /// When [includeReadOnlyAndSystem] is `false` (default), filters out
  /// read-only, non-editable, and OS/system partitions so only actual editable
  /// disks (such as `$HOME`, external SSDs/HDDs, USB sticks, SD cards) remain.
  /// Whether this service instance is an unconfigured default running under
  /// `flutter test`, in which case it returns an empty mount list immediately
  /// instead of probing the host/CI runner's `/proc/mounts` via `Isolate.run`.
  ///
  /// Note: `this is DeviceMountsService` remains true for subclasses like
  /// `_StubMountsService` in tests, so we check exact `runtimeType` as well!
  bool get isHermeticTestNoop =>
      runtimeType == DeviceMountsService &&
      !_hasCustomDiscoveryOverrides &&
      !kIsWeb &&
      Platform.environment.containsKey('FLUTTER_TEST');

  Future<List<DeviceMount>> discoverMounts({
    bool includeReadOnlyAndSystem = false,
  }) async {
    // Keep unmocked widget tests hermetic: avoid spawning Isolate.run / Process.run
    // against the host/CI runner's /proc/mounts inside FakeAsync test zones.
    if (isHermeticTestNoop) {
      return const <DeviceMount>[];
    }
    switch (_platform) {
      case 'linux':
        return _discoverLinuxMounts(
          includeReadOnlyAndSystem: includeReadOnlyAndSystem,
        );
      case 'android':
        return _discoverAndroidMounts(
          includeReadOnlyAndSystem: includeReadOnlyAndSystem,
        );
      case 'macos':
        return _discoverMacOsMounts(
          includeReadOnlyAndSystem: includeReadOnlyAndSystem,
        );
      case 'windows':
        return _discoverWindowsMounts();
      default:
        return const [];
    }
  }

  static const Set<String> _ignoredLinuxFs = {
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
    'bdev',
  };

  Future<List<DeviceMount>> _discoverLinuxMounts({
    required bool includeReadOnlyAndSystem,
  }) async {
    final rawMountInfo = await _readLinuxMountInfo();
    final rawMounts = rawMountInfo.trim().isNotEmpty
        ? const <String>[]
        : (await _readLinuxMounts()).split('\n');

    final candidates = <_LinuxMountCandidate>[];
    final homeDir = _homeDir;

    if (rawMountInfo.trim().isNotEmpty) {
      for (final line in rawMountInfo.split('\n')) {
        final parsed = _parseMountInfoLine(line, homeDir: homeDir);
        if (parsed != null) {
          candidates.add(parsed);
        }
      }
    } else {
      for (final line in rawMounts) {
        final parsed = _parseProcMountsLine(line, homeDir: homeDir);
        if (parsed != null) {
          candidates.add(parsed);
        }
      }
    }

    if (candidates.isEmpty) return const [];

    // Deduplicate physical partitions: pick the single canonical mount path per partition.
    final bestByPartition = <String, _LinuxMountCandidate>{};
    for (final c in candidates) {
      final existing = bestByPartition[c.partitionKey];
      if (existing == null || _isBetterCandidate(c, existing)) {
        bestByPartition[c.partitionKey] = c;
      }
    }

    final uniqueCandidates = <_LinuxMountCandidate>[];
    final seenPaths = <String>{};
    for (final c in bestByPartition.values) {
      if (seenPaths.add(c.mountPath)) {
        uniqueCandidates.add(c);
      }
    }

    // Probe writability and block-device classification concurrently.
    final probed = await Future.wait(
      uniqueCandidates.map((c) async {
        final writable = !c.isReadOnly && await _isWritable(c.mountPath);
        final isEditable = !c.isReadOnly && writable;
        if (!includeReadOnlyAndSystem && (!isEditable || c.isSystemMount)) {
          return null;
        }
        final kind = await _classifyLinuxDevice(c.device, c.mountPath, homeDir);
        return (candidate: c, isEditable: isEditable, kind: kind);
      }),
    );

    final usedRemoteNames = <String>{};
    final mounts = <DeviceMount>[];
    for (final entry in probed) {
      if (entry == null) continue;
      final c = entry.candidate;
      final kind = entry.kind;
      final label = _buildLinuxLabel(c.mountPath, kind, homeDir);
      final remoteName = _uniqueRemoteName(
        base: _isHomeMountPath(c.mountPath, homeDir)
            ? 'home'
            : (c.mountPath == '/' ? 'internal' : p.basename(c.mountPath)),
        used: usedRemoteNames,
      );

      mounts.add(
        DeviceMount(
          id: c.mountPath,
          remoteName: remoteName,
          label: label,
          mountPath: c.mountPath,
          kind: kind,
          isRemovable:
              kind == DeviceMountKind.usb || kind == DeviceMountKind.sdCard,
          isReadOnly: c.isReadOnly,
          isEditable: entry.isEditable,
          isSystemMount: c.isSystemMount,
          filesystem: c.fsType,
        ),
      );
    }

    return mounts;
  }

  _LinuxMountCandidate? _parseMountInfoLine(String line, {String? homeDir}) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return null;
    final sepIdx = trimmed.indexOf(' - ');
    if (sepIdx <= 0) return null;

    final left = trimmed.substring(0, sepIdx).split(_whitespaceRegex);
    final right = trimmed.substring(sepIdx + 3).split(_whitespaceRegex);
    if (left.length < 6 || right.length < 2) return null;

    final majorMinor = left[2];
    final mountPath = _unescapeProcMount(left[4]);
    final mountOpts = left[5].split(',');
    final fsType = right[0].toLowerCase();
    final mountSource = _unescapeProcMount(right[1]);

    return _buildLinuxCandidate(
      device: mountSource,
      majorMinor: majorMinor,
      mountPath: mountPath,
      fsType: fsType,
      options: mountOpts,
      homeDir: homeDir,
    );
  }

  _LinuxMountCandidate? _parseProcMountsLine(String line, {String? homeDir}) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(_whitespaceRegex);
    if (parts.length < 4) return null;

    final device = _unescapeProcMount(parts[0]);
    final mountPath = _unescapeProcMount(parts[1]);
    final fsType = parts[2].toLowerCase();
    final options = parts[3].split(',');

    return _buildLinuxCandidate(
      device: device,
      majorMinor: '',
      mountPath: mountPath,
      fsType: fsType,
      options: options,
      homeDir: homeDir,
    );
  }

  _LinuxMountCandidate? _buildLinuxCandidate({
    required String device,
    required String majorMinor,
    required String mountPath,
    required String fsType,
    required List<String> options,
    required String? homeDir,
  }) {
    if (_ignoredLinuxFs.contains(fsType)) return null;
    if (_isHardIgnoredLinuxMountPath(mountPath)) return null;
    if (!_isDirectory(mountPath)) return null;
    if (!_isRealLinuxBlockOrMediaMount(device, mountPath, fsType, homeDir)) {
      return null;
    }

    final isReadOnly = options.contains('ro');
    final isSystemMount = _isSystemLinuxMountPath(mountPath, homeDir);
    // Group by block device when present (critical for Btrfs subvolumes sharing /dev/nvme0n1p3).
    final partitionKey = device.startsWith('/dev/')
        ? device
        : (majorMinor.isNotEmpty ? majorMinor : mountPath);

    final priority = _linuxCandidatePriority(
      mountPath: mountPath,
      homeDir: homeDir,
      isReadOnly: isReadOnly,
      isSystemMount: isSystemMount,
    );

    return _LinuxMountCandidate(
      partitionKey: partitionKey,
      device: device,
      mountPath: mountPath,
      fsType: fsType,
      isReadOnly: isReadOnly,
      isSystemMount: isSystemMount,
      priority: priority,
    );
  }

  static bool _isBetterCandidate(
    _LinuxMountCandidate a,
    _LinuxMountCandidate b,
  ) {
    if (a.priority != b.priority) return a.priority > b.priority;
    if (a.isReadOnly != b.isReadOnly) return !a.isReadOnly;
    return a.mountPath.length < b.mountPath.length;
  }

  static bool _isHardIgnoredLinuxMountPath(String mountPath) {
    if (mountPath == '/run/host' || mountPath.startsWith('/run/host/')) {
      return true;
    }
    if (mountPath.contains('/.local/share/containers/')) return true;
    if (mountPath.startsWith('/snap/')) return true;
    if (mountPath.startsWith('/var/lib/docker/')) return true;
    if (mountPath.startsWith('/run/user/')) return true;
    if (mountPath == '/dev' || mountPath.startsWith('/dev/')) return true;
    if (mountPath == '/sys' || mountPath.startsWith('/sys/')) return true;
    if (mountPath == '/proc' || mountPath.startsWith('/proc/')) return true;
    return false;
  }

  static bool _isSystemLinuxMountPath(String mountPath, String? homeDir) {
    if (_isHomeMountPath(mountPath, homeDir)) return false;
    if (mountPath.startsWith('/run/media/') || mountPath.startsWith('/media/')) {
      return false;
    }
    if (mountPath.startsWith('/mnt/')) return false;
    if (mountPath == '/boot' || mountPath.startsWith('/boot/')) return true;
    if (mountPath == '/var/mnt' || mountPath.startsWith('/var/mnt/')) return true;
    if (mountPath == '/var/log' || mountPath.startsWith('/var/log/')) return true;
    if (mountPath == '/var/lib' || mountPath.startsWith('/var/lib/')) return true;
    if (mountPath == '/var/cache' || mountPath.startsWith('/var/cache/')) return true;
    if (mountPath == '/var/tmp' || mountPath.startsWith('/var/tmp/')) return true;
    if (mountPath == '/etc' || mountPath.startsWith('/etc/')) return true;
    if (mountPath == '/usr' || mountPath.startsWith('/usr/')) return true;
    if (mountPath == '/opt' || mountPath.startsWith('/opt/')) return true;
    if (mountPath == '/sysroot' || mountPath.startsWith('/sysroot/')) return true;
    if (mountPath == '/ostree' || mountPath.startsWith('/ostree/')) return true;
    if (mountPath == '/nix' || mountPath.startsWith('/nix/')) return true;
    return false;
  }

  static bool _isHomeMountPath(String mountPath, String? homeDir) {
    if (homeDir != null && homeDir.isNotEmpty) {
      if (mountPath == homeDir) return true;
      final base = p.basename(homeDir);
      if (mountPath == '/var/home/$base' || mountPath == '/home/$base') {
        return true;
      }
    }
    return mountPath == '/home';
  }

  static int _linuxCandidatePriority({
    required String mountPath,
    required String? homeDir,
    required bool isReadOnly,
    required bool isSystemMount,
  }) {
    if (mountPath.startsWith('/run/media/') ||
        mountPath.startsWith('/media/') ||
        mountPath.startsWith('/mnt/')) {
      return 100;
    }
    if (homeDir != null && homeDir.isNotEmpty && mountPath == homeDir) {
      return 90;
    }
    if (_isHomeMountPath(mountPath, homeDir)) {
      return 80;
    }
    if (mountPath == '/') {
      return isReadOnly ? 40 : 70;
    }
    if (!isSystemMount) {
      return 60;
    }
    return 10;
  }

  static bool _isRealLinuxBlockOrMediaMount(
    String device,
    String mountPath,
    String fsType,
    String? homeDir,
  ) {
    if (mountPath == '/' || _isHomeMountPath(mountPath, homeDir)) return true;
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
    if (fsType == 'fuseblk' ||
        fsType == 'exfat' ||
        fsType == 'vfat' ||
        fsType == 'ntfs' ||
        fsType == 'ntfs3') {
      return true;
    }
    return false;
  }

  Future<DeviceMountKind> _classifyLinuxDevice(
    String device,
    String mountPath,
    String? homeDir,
  ) async {
    if (_isHomeMountPath(mountPath, homeDir)) {
      return DeviceMountKind.internal;
    }
    final baseBlock = _extractLinuxBaseBlockDevice(device);
    if (baseBlock != null) {
      if (baseBlock.startsWith('mmcblk')) {
        return DeviceMountKind.sdCard;
      }
      final removable = await _readSysfsFile('/sys/block/$baseBlock/removable');
      if (removable == '1') {
        return DeviceMountKind.usb;
      }
      final rotational =
          await _readSysfsFile('/sys/block/$baseBlock/queue/rotational');
      if (rotational == '0') {
        return mountPath == '/' ? DeviceMountKind.internal : DeviceMountKind.ssd;
      }
      if (rotational == '1') {
        return mountPath == '/' ? DeviceMountKind.internal : DeviceMountKind.hdd;
      }
    }
    if (mountPath == '/') {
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
      final match = _nvmeOrMmcRegex.firstMatch(name);
      return match?.group(1);
    }
    final match = _sdBlockRegex.firstMatch(name);
    return match?.group(1);
  }

  static String _buildLinuxLabel(
    String mountPath,
    DeviceMountKind kind,
    String? homeDir,
  ) {
    if (_isHomeMountPath(mountPath, homeDir)) return 'Home';
    if (mountPath == '/') return 'System Disk';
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

  Future<List<DeviceMount>> _discoverAndroidMounts({
    required bool includeReadOnlyAndSystem,
  }) async {
    try {
      final rawList =
          await _androidChannel.invokeListMethod<dynamic>('listStorageVolumes');
      if (rawList == null) return const [];

      final usedRemoteNames = <String>{};
      final mounts = <DeviceMount>[];

      for (final entry in rawList) {
        if (entry is! Map) continue;
        final mountPath = (entry['mountPath'] as String? ?? '').trim();
        if (mountPath.isEmpty) continue;

        final isPrimary = entry['isPrimary'] as bool? ?? false;
        final isRemovable = entry['isRemovable'] as bool? ?? !isPrimary;
        final isReadOnly = entry['isReadOnly'] as bool? ?? false;
        final isEditable = !isReadOnly;
        if (!includeReadOnlyAndSystem && !isEditable) {
          continue;
        }

        final label = (entry['label'] as String? ?? '').trim();
        final totalBytes = (entry['totalBytes'] as num?)?.toInt() ?? -1;
        final freeBytes = (entry['freeBytes'] as num?)?.toInt() ?? -1;
        final usedBytes =
            (totalBytes >= 0 && freeBytes >= 0 && totalBytes >= freeBytes)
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
            isReadOnly: isReadOnly,
            isEditable: isEditable,
            quota: totalBytes > 0
                ? StorageQuota(
                    total: totalBytes,
                    used: usedBytes,
                    free: freeBytes,
                  )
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

  Future<List<DeviceMount>> _discoverMacOsMounts({
    required bool includeReadOnlyAndSystem,
  }) async {
    final usedRemoteNames = <String>{};
    final mounts = <DeviceMount>[];

    final rootWritable = await _isWritable('/');
    if (includeReadOnlyAndSystem || rootWritable) {
      mounts.add(
        DeviceMount(
          id: '/',
          remoteName: _uniqueRemoteName(
            base: 'macintosh_hd',
            used: usedRemoteNames,
          ),
          label: 'Macintosh HD',
          mountPath: '/',
          kind: DeviceMountKind.internal,
          isReadOnly: !rootWritable,
          isEditable: rootWritable,
          isSystemMount: !rootWritable,
        ),
      );
    }

    final home = _homeDir;
    if (home != null && _isDirectory(home)) {
      final homeWritable = await _isWritable(home);
      if (includeReadOnlyAndSystem || homeWritable) {
        mounts.add(
          DeviceMount(
            id: home,
            remoteName: _uniqueRemoteName(base: 'home', used: usedRemoteNames),
            label: 'Home',
            mountPath: home,
            kind: DeviceMountKind.internal,
            isReadOnly: !homeWritable,
            isEditable: homeWritable,
          ),
        );
      }
    }

    final volumes = await _listMacVolumes();
    for (final volPath in volumes) {
      if (volPath == '/' || volPath.isEmpty) continue;
      final volWritable = await _isWritable(volPath);
      if (!includeReadOnlyAndSystem && !volWritable) continue;
      final label = p.basename(volPath);
      mounts.add(
        DeviceMount(
          id: volPath,
          remoteName: _uniqueRemoteName(base: label, used: usedRemoteNames),
          label: label,
          mountPath: volPath,
          kind: DeviceMountKind.external,
          isRemovable: true,
          isReadOnly: !volWritable,
          isEditable: volWritable,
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
          remoteName: _uniqueRemoteName(
            base: 'drive_$letter',
            used: usedRemoteNames,
          ),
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
        .replaceAll(_nonAlphaNumRegex, '_')
        .replaceAll(_edgeUnderscoreRegex, '');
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
