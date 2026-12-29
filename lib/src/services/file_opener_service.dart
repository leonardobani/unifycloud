import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n_extension.dart';
import '../models/cloud_models.dart';
import '../models/device_mount.dart';
import '../models/settings_models.dart';
import '../models/shared_models.dart';
import '../models/transfer_models.dart';
import '../providers/cloud_accounts_provider.dart';
import '../providers/device_mounts_provider.dart';
import '../providers/file_explorer_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/sync_provider.dart';
import '../utils/url_utils.dart';
import 'local_cloud_doc_service.dart';
import 'rclone_service.dart';

/// Riverpod provider for [FileOpenerService].
final fileOpenerServiceProvider = Provider<FileOpenerService>((ref) {
  return FileOpenerService(
    rcloneService: ref.watch(rcloneServiceProvider),
    ref: ref,
  );
});

/// Snapshot of disk usage for the regular (non-vault) preview cache directory.
class PreviewCacheStats {
  const PreviewCacheStats({
    required this.fileCount,
    required this.totalBytes,
  });

  final int fileCount;
  final int totalBytes;
}

class _OpenOperationToken {
  String? jobId;
  File? partialFile;
  bool cancelled = false;
}

/// Independent cancellation token for in-app preview fetches (e.g. Photo QuickPeek).
class PreviewFetchCancellationToken {
  bool _cancelled = false;
  final List<Future<void> Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void addCancelListener(Future<void> Function() listener) {
    if (_cancelled) {
      unawaited(listener());
      return;
    }
    _listeners.add(listener);
  }

  Future<void> cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    final callbacks = List<Future<void> Function()>.from(_listeners);
    _listeners.clear();
    for (final cb in callbacks) {
      try {
        await cb();
      } catch (_) {}
    }
  }
}

class _InflightPreviewFetch {
  _InflightPreviewFetch({
    required this.token,
    required this.future,
  });

  final _OpenOperationToken token;
  final Future<File?> future;
  int subscribers = 1;
}

final RegExp _leadingSlashRegex = RegExp('^/+');
final RegExp _trailingSlashRegex = RegExp(r'/+$');
final RegExp _unsafeRemoteCharRegex = RegExp('[^a-zA-Z0-9_-]');

/// Resolves the canonical remote path for a file item given the current directory path.
///
/// Ensures no redundant leading slashes, and avoids duplicating folder prefixes
/// (e.g. currentPath="/Photos" and item.path="Photos/img.png" remains "Photos/img.png").
String resolveRemoteItemPath(String itemPath, [String? currentPath]) {
  final cleanItem = itemPath.replaceAll(_leadingSlashRegex, '');
  if (currentPath == null || currentPath.trim().isEmpty) {
    return cleanItem;
  }
  final cleanCurrent = currentPath
      .replaceAll(_leadingSlashRegex, '')
      .replaceAll(_trailingSlashRegex, '');
  if (cleanCurrent.isEmpty) {
    return cleanItem;
  }
  if (cleanItem.startsWith('$cleanCurrent/') || cleanItem == cleanCurrent) {
    return cleanItem;
  }
  return '$cleanCurrent/$cleanItem';
}

/// Returns `true` when copying/moving a directory [srcPath] on [srcRemote]
/// into [dstPath] on [dstRemote] would place the folder inside itself or one
/// of its own descendants.
bool isCyclicFolderTransfer({
  required String srcRemote,
  required String srcPath,
  required bool isDir,
  required String dstRemote,
  required String dstPath,
}) {
  if (!isDir) return false;
  if (srcRemote.trim() != dstRemote.trim()) return false;
  final normSrc = p.posix
      .normalize(srcPath.replaceAll(r'\', '/').replaceAll(_leadingSlashRegex, ''))
      .replaceAll(_trailingSlashRegex, '');
  final normDst = p.posix
      .normalize(dstPath.replaceAll(r'\', '/').replaceAll(_leadingSlashRegex, ''))
      .replaceAll(_trailingSlashRegex, '');
  if (normSrc.isEmpty || normSrc == '.') return false;
  if (normDst.isEmpty || normDst == '.') return false;
  if (normDst == normSrc || normDst.startsWith('$normSrc/')) {
    return true;
  }
  return false;
}

/// Extracts a safe single filename from a remote path or item name, preventing
/// path traversal (`../`), null bytes, or directory escape.
String sanitizeLocalFileName(String rawName, {String fallback = 'file'}) {
  final normalized = rawName.replaceAll('\x00', '').replaceAll(r'\', '/');
  final stripped = normalized.replaceAll(_trailingSlashRegex, '');
  final base = p.posix.basename(stripped).trim();
  if (base.isEmpty || base == '.' || base == '..') {
    return fallback;
  }
  return base;
}

/// Service responsible for downloading files to a local preview cache and opening them
/// using the host platform's default application.
class FileOpenerService {
  FileOpenerService({
    required this.rcloneService,
    this.ref,
    Future<Directory> Function()? getTempDir,
    Future<Directory> Function()? getVaultTempDir,
    Future<OpenResult> Function(String filePath)? openFile,
    Future<bool> Function(Uri url)? openWebUrl,
    DateTime Function()? clock,
  })  : _getTempDir = getTempDir ?? _defaultCacheDir,
        _getVaultTempDir = getVaultTempDir ?? _defaultVaultTempDir,
        _openFile = openFile ?? openSystemFile,
        _openWebUrl = openWebUrl ?? UrlUtils.openWebUrl,
        _clock = clock ?? DateTime.now;

  static const String regularCacheFolderName = 'unifycloud_previews';
  static const String thumbnailCacheFolderName = 'unifycloud_thumbnails';
  static const String vaultCacheFolderName = 'unifycloud_vault_previews';
  static const int maxThumbnailDiskCacheBytes = 50 * 1024 * 1024; // 50 MB cap

  static const Set<String> _googleWebAppExts = {
    '.gdoc',
    '.gsheet',
    '.gslides',
    '.gdraw',
    '.gform',
    '.docx',
    '.doc',
    '.xlsx',
    '.xls',
    '.pptx',
    '.ppt',
    '.odt',
    '.ods',
    '.odp',
  };

  static const Set<String> _oneDriveWebAppExts = {
    '.docx',
    '.doc',
    '.xlsx',
    '.xls',
    '.pptx',
    '.ppt',
    '.odt',
    '.ods',
    '.odp',
    '.one',
    '.onetoc2',
  };

  static const Set<String> _flutterDecodableImageExts = {
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
    '.bmp',
    '.wbmp',
  };

  static const Set<String> _flutterDecodableImageMimes = {
    'image/jpeg',
    'image/jpg',
    'image/png',
    'image/gif',
    'image/webp',
    'image/bmp',
    'image/x-ms-bmp',
    'image/vnd.wap.wbmp',
  };

  static const Set<String> _serverPreviewImageExts = {
    '.heic',
    '.heif',
    '.tif',
    '.tiff',
    '.dng',
    '.raw',
    '.cr2',
    '.nef',
    '.arw',
  };

  static const Set<String> _serverPreviewImageMimes = {
    'image/heic',
    'image/heif',
    'image/heic-sequence',
    'image/heif-sequence',
    'image/tiff',
    'image/x-adobe-dng',
    'image/x-canon-cr2',
    'image/x-nikon-nef',
    'image/x-sony-arw',
  };

  static const Set<String> _quickPeekVideoExts = {
    '.mp4',
    '.m4v',
    '.mov',
    '.webm',
    '.mkv',
    '.3gp',
  };

  final RcloneService rcloneService;
  final Ref? ref;
  final Future<Directory> Function() _getTempDir;
  final Future<Directory> Function() _getVaultTempDir;
  final Future<OpenResult> Function(String filePath) _openFile;
  final Future<bool> Function(Uri url) _openWebUrl;
  final DateTime Function() _clock;

  _OpenOperationToken? _currentOperation;
  final Map<String, _InflightPreviewFetch> _inflightPreviewFetches = {};
  int _partFileCounter = 0;

  static Future<Directory> defaultCacheBaseDir() => _defaultCacheDir();

  static Future<Directory> _defaultCacheDir() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return Directory.systemTemp;
    }
    if (Platform.isLinux) {
      final xdgCache = Platform.environment['XDG_CACHE_HOME']?.trim() ?? '';
      if (xdgCache.isNotEmpty) {
        final xdgDir = Directory(xdgCache);
        if (xdgDir.existsSync()) {
          return xdgDir;
        }
      }
      final home = Platform.environment['HOME'] ?? '';
      if (home.isNotEmpty && Directory(home).existsSync()) {
        final cacheDir = Directory(p.join(home, '.cache'));
        if (cacheDir.existsSync()) {
          return cacheDir;
        }
      }
      return Directory.systemTemp;
    }
    return getTemporaryDirectory();
  }

  static Future<Directory> _defaultVaultTempDir() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return Directory.systemTemp;
    }
    if (Platform.isLinux) {
      final runtimeDir = Platform.environment['XDG_RUNTIME_DIR']?.trim() ?? '';
      if (runtimeDir.isNotEmpty) {
        final type = FileSystemEntity.typeSync(runtimeDir, followLinks: false);
        if (type == FileSystemEntityType.directory) {
          return Directory(runtimeDir);
        }
      }
      final xdgCache = Platform.environment['XDG_CACHE_HOME']?.trim() ?? '';
      if (xdgCache.isNotEmpty &&
          FileSystemEntity.typeSync(xdgCache, followLinks: false) ==
              FileSystemEntityType.directory) {
        return Directory(xdgCache);
      }
      final home = Platform.environment['HOME']?.trim() ?? '';
      if (home.isNotEmpty) {
        final cacheDir = Directory(p.join(home, '.cache'));
        if (FileSystemEntity.typeSync(cacheDir.path, followLinks: false) ==
            FileSystemEntityType.directory) {
          return cacheDir;
        }
      }
      return Directory.systemTemp;
    }
    return getTemporaryDirectory();
  }

  static Future<void> _restrictPosixDirectoryPermissions(Directory dir) async {
    if (Platform.isLinux || Platform.isMacOS || Platform.isAndroid) {
      try {
        await Process.run('chmod', ['700', dir.path])
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
  }

  static Future<void> _restrictPosixFilePermissions(File file) async {
    if (Platform.isLinux || Platform.isMacOS || Platform.isAndroid) {
      try {
        await Process.run('chmod', ['600', file.path])
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
  }

  /// Checks whether a [CloudItem] is a PDF file based on its name or mimeType.
  static bool isPdf(CloudItem item) {
    final name = item.name.toLowerCase();
    final ext = p.extension(name).toLowerCase();
    return ext == '.pdf' ||
        name.endsWith('.pdf') ||
        item.mimeType?.toLowerCase() == 'application/pdf';
  }

  /// Whether Flutter's built-in image codec can natively decode [item] from raw bytes/file.
  static bool isFlutterDecodableImage(CloudItem item) {
    if (item.isDir || SharedItem.isGoogleNativeMime(item.mimeType)) {
      return false;
    }
    final ext = p.extension(item.name).toLowerCase();
    if (_flutterDecodableImageExts.contains(ext)) return true;
    final mime = (item.mimeType ?? '').trim().toLowerCase();
    return _flutterDecodableImageMimes.contains(mime);
  }

  /// Whether [item] is a photo format (e.g. HEIC/HEIF/RAW/TIFF) that can be rendered
  /// in-app via a cloud provider's server-side JPEG preview API.
  static bool isServerPreviewableImage(CloudItem item) {
    if (item.isDir || SharedItem.isGoogleNativeMime(item.mimeType)) {
      return false;
    }
    final ext = p.extension(item.name).toLowerCase();
    if (_serverPreviewImageExts.contains(ext)) return true;
    final mime = (item.mimeType ?? '').trim().toLowerCase();
    return _serverPreviewImageMimes.contains(mime);
  }

  /// Whether [remoteType] provides a server-side 1600 px HD preview endpoint.
  static bool supportsServerHdPreview(String? remoteType) {
    switch ((remoteType ?? '').trim().toLowerCase()) {
      case 'drive':
      case 'onedrive':
      case 'dropbox':
      case 'webdav':
        return true;
      default:
        return false;
    }
  }

  /// Whether [item] is eligible to open in UnifyCloud's built-in Photo QuickPeek viewer.
  static bool isQuickPeekSupported(
    CloudItem item, {
    String? remoteType,
  }) {
    if (item.isDir || SharedItem.isGoogleNativeMime(item.mimeType)) {
      return false;
    }
    if (isFlutterDecodableImage(item)) {
      return true;
    }
    if (isServerPreviewableImage(item)) {
      return supportsServerHdPreview(remoteType);
    }
    return false;
  }

  /// Whether [item] is a video format eligible for built-in Video QuickPeek playback.
  static bool isQuickPeekVideo(CloudItem item) {
    if (item.isDir || SharedItem.isGoogleNativeMime(item.mimeType)) {
      return false;
    }
    final ext = p.extension(item.name).toLowerCase();
    if (_quickPeekVideoExts.contains(ext)) return true;
    final mime = (item.mimeType ?? '').trim().toLowerCase();
    return mime.startsWith('video/');
  }

  /// Classifies [item] into its [QuickPeekMediaType] (photos or videos),
  /// or returns `null` if QuickPeek does not handle this file type.
  static QuickPeekMediaType? classifyQuickPeekMedia(
    CloudItem item, {
    String? remoteType,
  }) {
    if (item.isDir || SharedItem.isGoogleNativeMime(item.mimeType)) {
      return null;
    }
    if (isQuickPeekSupported(item, remoteType: remoteType)) {
      return QuickPeekMediaType.photos;
    }
    if (isQuickPeekVideo(item)) {
      return QuickPeekMediaType.videos;
    }
    return null;
  }

  /// Classifies a [SharedItem] into its [QuickPeekMediaType], or `null` when unsupported
  /// or not directly streamable/downloadable.
  static QuickPeekMediaType? classifyQuickPeekSharedMedia(SharedItem item) {
    if (item.isDir || item.isGoogleNativeDoc || !item.supportsDirectDownload) {
      return null;
    }
    return classifyQuickPeekMedia(
      item.toCloudItem(),
      remoteType: item.remoteType,
    );
  }

  /// Whether a [SharedItem] is eligible to open in Photo QuickPeek.
  static bool isQuickPeekSupportedShared(SharedItem item) {
    if (item.isDir || item.isGoogleNativeDoc || !item.supportsDirectDownload) {
      return false;
    }
    return isQuickPeekSupported(
      item.toCloudItem(),
      remoteType: item.remoteType,
    );
  }

  static const Set<String> _cloudLinkMimes = {
    'application/x-link-html',
    'application/x-link-desktop',
    'application/x-link-url',
    'application/x-link-webloc',
  };

  /// Whether [item] is an rclone-synthesized cloud link shortcut (e.g. `.link.html`
  /// for unexportable Google Workspace files like My Maps, Forms, or Sites).
  static bool isCloudLinkItem(CloudItem item) {
    if (item.isDir) return false;
    final mime = (item.mimeType ?? '').trim().toLowerCase();
    if (_cloudLinkMimes.contains(mime)) return true;
    return item.name.trim().toLowerCase().endsWith('.link.html');
  }

  /// Whether [item] on [remoteType] is eligible to open directly in its native
  /// Google Workspace or Microsoft 365 web app when "Open in native web apps" is enabled.
  static bool isNativeWebAppEligible({
    required String? remoteType,
    required CloudItem item,
  }) {
    if (item.isDir) return false;
    final type = (remoteType ?? '').trim().toLowerCase();
    final ext = p.extension(item.name).toLowerCase();
    final mime = (item.mimeType ?? '').trim().toLowerCase();

    if (type == 'drive') {
      if (SharedItem.isGoogleNativeMime(mime)) return true;
      if (isCloudLinkItem(item)) return true;
      if (_googleWebAppExts.contains(ext)) return true;
      if (mime.contains('officedocument') ||
          mime.contains('msword') ||
          mime.contains('ms-excel') ||
          mime.contains('ms-powerpoint') ||
          mime.contains('opendocument')) {
        return true;
      }
      return false;
    }

    if (type == 'onedrive') {
      if (_oneDriveWebAppExts.contains(ext)) return true;
      if (mime.contains('officedocument') ||
          mime.contains('msword') ||
          mime.contains('ms-excel') ||
          mime.contains('ms-powerpoint') ||
          mime.contains('opendocument') ||
          mime.contains('onenote')) {
        return true;
      }
      return false;
    }

    return false;
  }

  static Future<bool> _executableExists(String executable) async {
    if (executable.contains('/') || executable.contains(r'\')) {
      return File(executable).exists();
    }
    final pathEnv = Platform.environment['PATH'] ?? '';
    if (pathEnv.isEmpty) return false;
    final sep = Platform.isWindows ? ';' : ':';
    for (final dir in pathEnv.split(sep)) {
      if (dir.isEmpty) continue;
      if (await File(p.join(dir, executable)).exists()) {
        return true;
      }
    }
    return false;
  }

  static Future<bool> _tryLaunchProcess(
    String executable,
    List<String> arguments, {
    bool detached = false,
  }) async {
    try {
      if (!await _executableExists(executable)) {
        return false;
      }
      if (detached) {
        await Process.start(
          executable,
          arguments,
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      final process = await Process.start(executable, arguments);
      // Drain pipes so launched desktop openers cannot deadlock on full OS pipe buffers.
      unawaited(process.stdout.drain<void>().catchError((_) {}));
      unawaited(process.stderr.drain<void>().catchError((_) {}));
      final exitCode = await process.exitCode.timeout(
        const Duration(milliseconds: 700),
        onTimeout: () => 0, // Process stayed running (GUI application launched)
      );
      return exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Opens a file with the system default application across platforms.
  static Future<OpenResult> openSystemFile(String filePath) async {
    if (Platform.isLinux) {
      final safePath = p.canonicalize(filePath);
      final isPdfFile = safePath.toLowerCase().endsWith('.pdf');

      // 1. Desktop launchers
      final desktopLaunchers = [
        ('/usr/local/bin/xdg-open', [safePath]),
        ('/usr/bin/distrobox-host-exec', ['xdg-open', safePath]),
        ('/usr/bin/gio', ['open', safePath]),
        ('gio', ['open', safePath]),
        ('/usr/bin/xdg-open', [safePath]),
        ('xdg-open', [safePath]),
      ];

      for (final launcher in desktopLaunchers) {
        if (await _tryLaunchProcess(launcher.$1, launcher.$2)) {
          return OpenResult();
        }
      }

      // 2. Try url_launcher (Portal / GTK)
      try {
        final fileUri = Uri.file(safePath);
        final launched = await launchUrl(
          fileUri,
          mode: LaunchMode.externalApplication,
        );
        if (launched) {
          return OpenResult();
        }
      } catch (_) {}

      // 3. For PDF files: fallback to dedicated viewers and web browsers (spawned detached)
      if (isPdfFile) {
        final pdfViewers = [
          'evince',
          'okular',
          'firefox',
          'google-chrome',
          'google-chrome-stable',
          'chromium',
          'chromium-browser',
          'brave-browser',
          'brave',
          'microsoft-edge',
          'microsoft-edge-stable',
          'zathura',
          'qpdfview',
          'atril',
          'xreader',
        ];

        for (final viewer in pdfViewers) {
          if (await _tryLaunchProcess(viewer, [safePath], detached: true)) {
            return OpenResult();
          }
          if (await _tryLaunchProcess(
            '/usr/bin/distrobox-host-exec',
            [viewer, safePath],
          )) {
            return OpenResult();
          }
        }

        // Also try flatpak browsers/viewers on host
        final flatpaks = [
          ['flatpak', 'run', 'org.mozilla.firefox', safePath],
          ['flatpak', 'run', 'org.gnome.Evince', safePath],
          ['flatpak', 'run', 'com.google.Chrome', safePath],
          ['flatpak', 'run', 'org.kde.okular', safePath],
        ];
        for (final fp in flatpaks) {
          if (await _tryLaunchProcess('/usr/bin/distrobox-host-exec', fp)) {
            return OpenResult();
          }
        }
      }
    }

    try {
      return await OpenFilex.open(filePath);
    } catch (e) {
      return OpenResult(type: ResultType.error, message: e.toString());
    }
  }

  /// Resolves the configured backend type (`drive`, `onedrive`, `dropbox`, `webdav`,
  /// `crypt`, `local`, etc.) for [remote], transparently stripping `__uc_shared__:`.
  String? resolveRemoteType(String remote) {
    final trimmed = remote.trim();
    if (trimmed.isEmpty) return 'local';
    if (_isLocalRemote(trimmed)) return 'local';
    final base = SharedRemoteKey.baseRemote(trimmed);
    if (ref == null) return null;
    try {
      final remotes = ref!.read(cloudAccountsProvider).remotes;
      final match = remotes.where((r) => r.name == base).firstOrNull;
      return match?.type.trim().toLowerCase();
    } catch (_) {
      return null;
    }
  }

  bool _isCryptRemote(String remote) {
    return resolveRemoteType(remote) == 'crypt';
  }

  /// Returns the target cached file for a given remote and item.
  ///
  /// Uses a short SHA-256 hash of `(remote, fullSrcPath)` as a subfolder so
  /// identical filenames in different directories never collide.
  /// Decrypted `crypt` vault files are isolated inside a `0700` ephemeral temp
  /// directory separate from regular cloud previews.
  Future<File> getCachedFile({
    required String remote,
    required CloudItem item,
    String? fullSrcPath,
    bool? isCryptVaultOverride,
  }) async {
    final isVault = isCryptVaultOverride ?? _isCryptRemote(remote);
    final baseDir = isVault ? await _getVaultTempDir() : await _getTempDir();
    final rootFolder =
        isVault ? vaultCacheFolderName : regularCacheFolderName;

    final rootDir = Directory(p.join(baseDir.path, rootFolder));
    final rootType = FileSystemEntity.typeSync(rootDir.path, followLinks: false);
    if (rootType == FileSystemEntityType.link) {
      throw StateError('Refusing symlinked preview cache directory: ${rootDir.path}');
    }
    if (rootType == FileSystemEntityType.notFound) {
      rootDir.createSync(recursive: true);
    }
    if (isVault) {
      await _restrictPosixDirectoryPermissions(rootDir);
    }

    final sanitizedRemote =
        remote.replaceAll(_unsafeRemoteCharRegex, '_');
    final canonicalKey =
        '${remote.trim()}::${(fullSrcPath ?? item.path).trim()}';
    final pathHash =
        sha256.convert(utf8.encode(canonicalKey)).toString().substring(0, 12);

    final previewDir = Directory(
      p.join(rootDir.path, sanitizedRemote, pathHash),
    );
    if (!previewDir.existsSync()) {
      previewDir.createSync(recursive: true);
    }
    if (isVault) {
      await _restrictPosixDirectoryPermissions(previewDir);
    }

    final safeName = sanitizeLocalFileName(item.name, fallback: 'preview_file');
    final candidatePath = p.normalize(p.join(previewDir.path, safeName));
    if (!p.isWithin(previewDir.path, candidatePath)) {
      throw ArgumentError('Invalid file name for preview cache: ${item.name}');
    }
    return File(candidatePath);
  }

  /// Deletes all decrypted ephemeral previews stored for Crypt vaults.
  Future<void> clearVaultPreviews() async {
    try {
      final baseDir = await _getVaultTempDir();
      final vaultDir = Directory(p.join(baseDir.path, vaultCacheFolderName));
      if (!vaultDir.existsSync()) return;
      await vaultDir.delete(recursive: true);
    } catch (_) {}
  }

  /// Read-only lookup for an already-cached regular (non-vault) cloud preview file.
  /// Never creates directories, never touches Crypt vaults, and uses 0 network bytes.
  Future<File?> findCachedRegularPreview({
    required String remote,
    required CloudItem item,
    String? fullSrcPath,
  }) async {
    if (item.isDir || remote.trim().isEmpty || _isCryptRemote(remote)) {
      return null;
    }
    try {
      final baseDir = await _getTempDir();
      final rootDir = Directory(p.join(baseDir.path, regularCacheFolderName));
      if (!await rootDir.exists()) return null;

      final sanitizedRemote = remote.replaceAll(_unsafeRemoteCharRegex, '_');
      final canonicalKey =
          '${remote.trim()}::${(fullSrcPath ?? item.path).trim()}';
      final pathHash =
          sha256.convert(utf8.encode(canonicalKey)).toString().substring(0, 12);
      final previewDir =
          Directory(p.join(rootDir.path, sanitizedRemote, pathHash));
      if (!await previewDir.exists()) return null;

      final safeName =
          sanitizeLocalFileName(item.name, fallback: 'preview_file');
      final candidatePath = p.normalize(p.join(previewDir.path, safeName));
      if (!p.isWithin(previewDir.path, candidatePath)) return null;

      final file = File(candidatePath);
      if (!await file.exists()) return null;
      final stat = await file.stat();
      if (stat.size <= 0) return null;
      if (item.size > 0 && stat.size != item.size) return null;
      final remoteModTime = item.modTime;
      if (remoteModTime != null) {
        final cachedUtc = stat.modified.toUtc();
        final remoteUtc = remoteModTime.toUtc();
        if (remoteUtc.isAfter(cachedUtc.add(const Duration(seconds: 2)))) {
          return null;
        }
      }
      return file;
    } catch (_) {
      return null;
    }
  }

  static String _joinMountRelativePath(String mountRoot, String relativePath) {
    final segments = relativePath
        .split(RegExp(r'[/\\]+'))
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.isEmpty) return mountRoot;
    return p.joinAll([mountRoot, ...segments]);
  }

  /// Asynchronous variant of [resolveLocalFilePath] that avoids blocking the UI
  /// thread with synchronous filesystem `stat()` syscalls while scrolling.
  Future<String?> resolveLocalFilePathAsync({
    required String remote,
    required CloudItem item,
    String? currentPath,
  }) async {
    if (item.isDir || !_isLocalRemote(remote)) return null;

    final mountRoot = _resolveLocalMountRoot(remote);
    if (mountRoot != null) {
      final normRoot = p.normalize(mountRoot);
      final rel = item.path.replaceAll(_leadingSlashRegex, '');
      final mountedCandidate = p.normalize(_joinMountRelativePath(normRoot, rel));
      if (!p.equals(normRoot, mountedCandidate) &&
          !p.isWithin(normRoot, mountedCandidate)) {
        return null;
      }
      if (await File(mountedCandidate).exists()) {
        return mountedCandidate;
      }
      return null;
    }
    if (await File(item.path).exists()) {
      return item.path;
    }
    if ((Platform.isLinux || Platform.isMacOS) &&
        await File('/${item.path}').exists()) {
      return '/${item.path}';
    }

    final activePath =
        currentPath ?? ref?.read(fileExplorerProvider).currentPath ?? '';
    if (activePath.isNotEmpty) {
      final combined = p.join(activePath, item.name);
      if (await File(combined).exists()) {
        return combined;
      }
      final combinedFullPath = p.join(activePath, item.path);
      if (await File(combinedFullPath).exists()) {
        return combinedFullPath;
      }
    }
    return null;
  }

  /// Resolves a local disk file path if [remote] points to local storage or a mounted drive.
  String? resolveLocalFilePath({
    required String remote,
    required CloudItem item,
    String? currentPath,
  }) {
    if (item.isDir || !_isLocalRemote(remote)) return null;

    String? localPath;
    final mountRoot = _resolveLocalMountRoot(remote);
    if (mountRoot != null) {
      final normRoot = p.normalize(mountRoot);
      final rel = item.path.replaceAll(_leadingSlashRegex, '');
      final mountedCandidate = p.normalize(_joinMountRelativePath(normRoot, rel));
      if (!p.equals(normRoot, mountedCandidate) &&
          !p.isWithin(normRoot, mountedCandidate)) {
        return null;
      }
      if (File(mountedCandidate).existsSync()) {
        return mountedCandidate;
      }
      return null;
    }
    if (File(item.path).existsSync()) {
      localPath = item.path;
    } else if (Platform.isLinux || Platform.isMacOS) {
      if (File('/${item.path}').existsSync()) {
        localPath = '/${item.path}';
      }
    }

    if (localPath == null) {
      final activePath =
          currentPath ?? ref?.read(fileExplorerProvider).currentPath ?? '';
      if (activePath.isNotEmpty) {
        final combined = p.join(activePath, item.name);
        if (File(combined).existsSync()) {
          localPath = combined;
        } else {
          final combinedFullPath = p.join(activePath, item.path);
          if (File(combinedFullPath).existsSync()) {
            localPath = combinedFullPath;
          }
        }
      }
    }
    return localPath;
  }

  /// Returns `true` when [remote] refers to local storage or a mounted device disk.
  bool isLocalRemote(String remote) => _isLocalRemote(remote);

  /// Deletes all cached regular (non-vault) cloud preview files and disk thumbnails.
  Future<void> clearRegularPreviews() async {
    try {
      final baseDir = await _getTempDir();
      for (final folder in [regularCacheFolderName, thumbnailCacheFolderName]) {
        final dir = Directory(p.join(baseDir.path, folder));
        if (dir.existsSync()) {
          await dir.delete(recursive: true);
        }
      }
    } catch (_) {}
  }

  /// Deletes both regular cloud previews and Crypt vault previews from disk.
  Future<void> clearAllPreviews() async {
    await Future.wait([
      clearRegularPreviews(),
      clearVaultPreviews(),
    ]);
  }

  /// Computes current file count and total bytes of regular cached previews and disk thumbnails.
  Future<PreviewCacheStats> getRegularPreviewCacheStats() async {
    try {
      final baseDir = await _getTempDir();
      var count = 0;
      var totalBytes = 0;
      for (final folder in [regularCacheFolderName, thumbnailCacheFolderName]) {
        final dir = Directory(p.join(baseDir.path, folder));
        if (!await dir.exists()) continue;
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            try {
              final stat = await entity.stat();
              count++;
              totalBytes += stat.size;
            } catch (_) {}
          }
        }
      }
      return PreviewCacheStats(fileCount: count, totalBytes: totalBytes);
    } catch (_) {
      return const PreviewCacheStats(fileCount: 0, totalBytes: 0);
    }
  }

  /// Enforces the user's preview cache eviction policy (time-based TTL or size-based LRU)
  /// on the regular cloud preview cache directory.
  Future<void> enforcePreviewCachePolicy({
    PreviewCacheEvictionMode? mode,
    int? maxAgeHours,
    int? maxSizeMb,
    int? maxBytesOverride,
  }) async {
    try {
      final settings = ref != null ? _safeReadSettings() : const AppSettings();
      final effectiveMode = mode ?? settings.previewCacheEvictionMode;
      final effectiveAgeHours =
          (maxAgeHours ?? settings.previewCacheMaxAgeHours).clamp(
        AppSettings.minPreviewCacheAgeHours,
        AppSettings.maxPreviewCacheAgeHours,
      );
      final effectiveMaxBytes = maxBytesOverride ??
          ((maxSizeMb ?? settings.previewCacheMaxSizeMb).clamp(
                AppSettings.minPreviewCacheSizeMb,
                AppSettings.maxPreviewCacheSizeMb,
              ) *
              1024 *
              1024);

      final baseDir = await _getTempDir();
      await _enforcePolicyOnDirectory(
        dir: Directory(p.join(baseDir.path, regularCacheFolderName)),
        mode: effectiveMode,
        maxAgeHours: effectiveAgeHours,
        maxBytes: effectiveMaxBytes,
      );
      final thumbCapBytes = effectiveMaxBytes < maxThumbnailDiskCacheBytes
          ? effectiveMaxBytes
          : maxThumbnailDiskCacheBytes;
      await _enforcePolicyOnDirectory(
        dir: Directory(p.join(baseDir.path, thumbnailCacheFolderName)),
        mode: effectiveMode,
        maxAgeHours: effectiveAgeHours,
        maxBytes: thumbCapBytes,
      );
    } catch (_) {}
  }

  Future<void> _enforcePolicyOnDirectory({
    required Directory dir,
    required PreviewCacheEvictionMode mode,
    required int maxAgeHours,
    required int maxBytes,
  }) async {
    if (!await dir.exists()) return;

    final entries = <({File file, int size, DateTime modified})>[];
    await for (final entity
        in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          final stat = await entity.stat();
          entries.add((
            file: entity,
            size: stat.size,
            modified: stat.modified,
          ));
        } catch (_) {}
      }
    }

    if (entries.isEmpty) {
      await _pruneEmptyDirectories(dir);
      return;
    }

    if (mode == PreviewCacheEvictionMode.time) {
      final cutoff = _clock().subtract(Duration(hours: maxAgeHours));
      for (final entry in entries) {
        if (entry.modified.isBefore(cutoff)) {
          try {
            await entry.file.delete();
          } catch (_) {}
        }
      }
    } else {
      var totalBytes = 0;
      for (final entry in entries) {
        totalBytes += entry.size;
      }
      if (totalBytes > maxBytes) {
        // Oldest-modified first (LRU)
        entries.sort((a, b) => a.modified.compareTo(b.modified));
        for (final entry in entries) {
          if (totalBytes <= maxBytes) break;
          try {
            await entry.file.delete();
            totalBytes -= entry.size;
          } catch (_) {}
        }
      }
    }

    await _pruneEmptyDirectories(dir);
  }

  AppSettings _safeReadSettings() {
    try {
      return ref!.read(settingsProvider);
    } catch (_) {
      return const AppSettings();
    }
  }

  static Future<void> _pruneEmptyDirectories(Directory root) async {
    try {
      final dirs = <Directory>[];
      await for (final entity
          in root.list(recursive: true, followLinks: false)) {
        if (entity is Directory) {
          dirs.add(entity);
        }
      }
      // Deepest directories first so removing leaf dirs allows parents to empty.
      dirs.sort((a, b) => b.path.length.compareTo(a.path.length));
      for (final dir in dirs) {
        try {
          if (await dir.list(followLinks: false).isEmpty) {
            await dir.delete();
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  bool _isLocalRemote(String remote) {
    final trimmed = remote.trim();
    if (trimmed.isEmpty ||
        DeviceMount.isDeviceMountRemoteName(trimmed) ||
        trimmed.toLowerCase() == 'local' ||
        trimmed.toLowerCase() == 'localdisk' ||
        trimmed.toLowerCase() == 'local disk' ||
        trimmed.toLowerCase() == 'discolocale' ||
        trimmed.toLowerCase() == 'disco locale') {
      return true;
    }
    if (ref != null) {
      try {
        if (ref!.read(deviceMountsProvider).findByRemoteName(trimmed) != null) {
          return true;
        }
        final remotes = ref!.read(cloudAccountsProvider).remotes;
        final match = remotes.where((r) => r.name == trimmed).firstOrNull;
        if (match != null && match.type.toLowerCase() == 'local') {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  String? _resolveLocalMountRoot(String remote) {
    if (ref == null || remote.trim().isEmpty) return null;
    try {
      final mount = ref!.read(deviceMountsProvider).findByRemoteName(remote);
      if (mount != null) return mount.mountPath;
      final remotes = ref!.read(cloudAccountsProvider).remotes;
      final match = remotes.where((r) => r.name == remote).firstOrNull;
      if (match != null &&
          match.type.toLowerCase() == 'local' &&
          match.remote != null &&
          match.remote!.trim().isNotEmpty) {
        return match.remote!.trim();
      }
    } catch (_) {}
    return null;
  }

  void _handleOpenResult(
    BuildContext? context,
    CloudItem item,
    OpenResult result,
  ) {
    if (context == null || !context.mounted) return;

    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);

    switch (result.type) {
      case ResultType.done:
        break;
      case ResultType.noAppToOpen:
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              l10n.noAppToOpenFile(item.name),
            ),
          ),
        );
      case ResultType.permissionDenied:
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n.permissionDeniedOpenFile),
          ),
        );
      case ResultType.fileNotFound:
      case ResultType.error:
        final rawMsg = result.message;
        final displayMsg =
            (rawMsg.contains('there are some errors') || rawMsg.isEmpty)
                ? l10n.noDefaultAppFound
                : rawMsg;
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n.unableToOpenFile(displayMsg)),
          ),
        );
    }
  }

  /// Requests cancellation of any in-flight preview download initiated by [openCloudItem].
  Future<void> cancelCurrentOpen() async {
    final token = _currentOperation;
    if (token == null) return;
    await _cancelToken(token);
  }

  Future<void> _cancelToken(_OpenOperationToken token) async {
    token.cancelled = true;
    final jobId = token.jobId;
    token.jobId = null;
    final partial = token.partialFile;
    if (jobId != null) {
      try {
        await rcloneService.cancelTransfer(jobId);
      } catch (_) {}
    }
    if (partial != null && partial.existsSync()) {
      try {
        await partial.delete();
      } catch (_) {}
    }
  }

  static Future<void> _runWithProgressDialog({
    required BuildContext context,
    required FileOpenerService opener,
    required String itemName,
    required Future<void> Function() action,
    VoidCallback? onSettled,
  }) async {
    BuildContext? dialogContext;
    var dialogOpen = false;
    var cancelled = false;

    void handleCancelPressed() {
      if (cancelled) return;
      cancelled = true;
      try {
        unawaited(opener.cancelCurrentOpen());
      } catch (_) {}
      if (dialogOpen && dialogContext != null && dialogContext!.mounted) {
        Navigator.of(dialogContext!).pop();
        dialogOpen = false;
      }
      onSettled?.call();
    }

    final indicatorTimer = Timer(const Duration(milliseconds: 150), () {
      if (cancelled || !context.mounted) return;
      dialogOpen = true;
      unawaited(
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) {
            dialogContext = ctx;
            return PopScope(
              canPop: false,
              child: AlertDialog(
                content: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        ctx.l10n.downloadingForExternalOpen(itemName),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    key: const ValueKey('file_open_cancel_button'),
                    onPressed: handleCancelPressed,
                    child: Text(ctx.l10n.cancel),
                  ),
                ],
              ),
            );
          },
        ),
      );
    });

    try {
      await action();
    } finally {
      indicatorTimer.cancel();
      if (dialogOpen && dialogContext != null && dialogContext!.mounted) {
        Navigator.of(dialogContext!).pop();
        dialogOpen = false;
      }
      if (!cancelled) {
        onSettled?.call();
      }
    }
  }

  /// Opens [item] using [opener] while showing a deferred, cancelable blocking
  /// circular progress dialog if downloading takes longer than 150ms.
  static Future<void> openCloudItemWithProgressDialog({
    required BuildContext context,
    required FileOpenerService opener,
    required CloudItem item,
    String? remote,
    String? currentPath,
    bool forceLocal = false,
    VoidCallback? onSettled,
  }) async {
    if (item.isDir) {
      onSettled?.call();
      return;
    }

    await _runWithProgressDialog(
      context: context,
      opener: opener,
      itemName: item.name,
      action: () => opener.openCloudItem(
        context: context,
        item: item,
        remote: remote,
        currentPath: currentPath,
        forceLocal: forceLocal,
      ),
      onSettled: onSettled,
    );
  }

  /// Opens a [SharedItem] using [opener] with a deferred, cancellable progress dialog
  /// whenever downloading or exporting takes longer than 150ms.
  static Future<void> openSharedItemWithProgressDialog({
    required BuildContext context,
    required FileOpenerService opener,
    required SharedItem item,
    bool forceLocal = false,
    VoidCallback? onSettled,
  }) async {
    if (item.isDir) {
      onSettled?.call();
      return;
    }

    await _runWithProgressDialog(
      context: context,
      opener: opener,
      itemName: item.name,
      action: () => opener.openSharedItem(
        context: context,
        item: item,
        forceLocal: forceLocal,
      ),
      onSettled: onSettled,
    );
  }

  Future<bool> _downloadToPreviewCache({
    required _OpenOperationToken token,
    required String remote,
    required String fullSrcPath,
    required File cachedFile,
  }) async {
    final ok = await _pollPreviewTransfer(
      token: token,
      cachedFile: cachedFile,
      startJob: () => rcloneService.startTransfer(
        srcRemote: remote,
        srcPath: fullSrcPath,
        dstRemote: '',
        dstPath: cachedFile.path,
      ),
    );
    if (ok && _isCryptRemote(remote)) {
      await _restrictPosixFilePermissions(cachedFile);
    }
    return ok;
  }

  Future<bool> _downloadSharedToPreviewCache({
    required _OpenOperationToken token,
    required SharedItem item,
    required File cachedFile,
  }) async {
    return _pollPreviewTransfer(
      token: token,
      cachedFile: cachedFile,
      startJob: () => rcloneService.startSharedTransfer(
        SharedTransferRequest.fromSharedItem(
          item: item,
          dstRemote: '',
          dstPath: cachedFile.path,
        ),
      ),
    );
  }

  Future<bool> _pollPreviewTransfer({
    required _OpenOperationToken token,
    required File cachedFile,
    required Future<TransferJob> Function() startJob,
    bool Function()? isCancelled,
  }) async {
    token.partialFile = cachedFile;
    token.jobId = null;

    bool checkCancelled() => token.cancelled || (isCancelled?.call() ?? false);

    try {
      final job = await startJob();
      token.jobId = job.id;

      if (checkCancelled()) {
        await _cancelToken(token);
        return false;
      }
      if (job.status == TransferStatus.completed) {
        return true;
      }
      if (job.status == TransferStatus.cancelled) {
        if (await cachedFile.exists()) {
          try {
            await cachedFile.delete();
          } catch (_) {}
        }
        return false;
      }
      if (job.status == TransferStatus.failed) {
        throw Exception(job.error ?? 'Transfer failed');
      }

      while (!checkCancelled()) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (checkCancelled()) {
          await _cancelToken(token);
          return false;
        }
        final progress = await rcloneService.getTransferProgress(job.id);
        if (progress == null) {
          return await cachedFile.exists();
        }
        if (progress.status == TransferStatus.completed) {
          return true;
        }
        if (progress.status == TransferStatus.cancelled) {
          if (await cachedFile.exists()) {
            try {
              await cachedFile.delete();
            } catch (_) {}
          }
          return false;
        }
        if (progress.status == TransferStatus.failed) {
          throw Exception(progress.error ?? 'Transfer failed');
        }
      }

      await _cancelToken(token);
      return false;
    } finally {
      token.jobId = null;
      token.partialFile = null;
    }
  }

  bool _isCacheValid(
    File cachedFile,
    CloudItem item, {
    bool allowZeroRemoteSize = false,
  }) {
    if (!cachedFile.existsSync()) return false;
    try {
      final stat = cachedFile.statSync();
      if (allowZeroRemoteSize && item.size <= 0) {
        if (stat.size <= 0) return false;
      } else if (item.size >= 0 && stat.size != item.size) {
        return false;
      }
      final remoteModTime = item.modTime;
      if (remoteModTime != null) {
        // Re-download if the cloud file was modified after our cached copy was written.
        final cachedUtc = stat.modified.toUtc();
        final remoteUtc = remoteModTime.toUtc();
        if (remoteUtc.isAfter(cachedUtc.add(const Duration(seconds: 2)))) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Resolves a local file path inside a configured Google Drive / OneDrive [SyncRule]
  /// back to its remote cloud path, returning `null` if unmatched, not eligible, or encrypted.
  ({String remote, String remoteType, String remotePath})?
      _findMatchingSyncRuleTarget(String localPath, CloudItem item) {
    if (ref == null || item.isDir) return null;
    final normLocal = LocalCloudDocRegistryNotifier.normalizeLocalPath(localPath);
    if (normLocal.isEmpty) return null;

    try {
      final rules = ref!.read(syncProvider);
      if (rules.isEmpty) return null;

      ({String remote, String remoteType, String remotePath})? best;
      var bestPrefixLen = -1;

      for (final rule in rules) {
        final ruleRemote = rule.remote.trim();
        if (ruleRemote.isEmpty || _isLocalRemote(ruleRemote)) continue;
        final ruleRemoteType = resolveRemoteType(ruleRemote);
        if (ruleRemoteType != 'drive' && ruleRemoteType != 'onedrive') continue;
        if (!isNativeWebAppEligible(remoteType: ruleRemoteType, item: item)) {
          continue;
        }

        final ruleLocalNorm =
            LocalCloudDocRegistryNotifier.normalizeLocalPath(rule.localPath);
        if (ruleLocalNorm.isEmpty) continue;
        if (!p.isWithin(ruleLocalNorm, normLocal)) continue;
        if (ruleLocalNorm.length <= bestPrefixLen) continue;

        final relPosix = p
            .relative(normLocal, from: ruleLocalNorm)
            .replaceAll(r'\', '/');
        final cleanRuleRemotePath = rule.remotePath
            .trim()
            .replaceAll(_leadingSlashRegex, '')
            .replaceAll(_trailingSlashRegex, '');
        final mappedRemotePath = cleanRuleRemotePath.isEmpty
            ? relPosix
            : '$cleanRuleRemotePath/$relPosix';

        bestPrefixLen = ruleLocalNorm.length;
        best = (
          remote: ruleRemote,
          remoteType: ruleRemoteType!,
          remotePath: mappedRemotePath,
        );
      }

      return best;
    } catch (_) {
      return null;
    }
  }

  /// Synchronous check indicating whether a local file [item] on [remote] is a
  /// known cloud-doc candidate (cloud shortcut stub, UnifyCloud-downloaded doc,
  /// or Google Drive / OneDrive synced doc) so menus can expose "Open in web app".
  bool isLocalWebAppCandidate({
    required String remote,
    required CloudItem item,
    String? currentPath,
  }) {
    if (item.isDir || !_isLocalRemote(remote)) return false;

    final lowerName = item.name.trim().toLowerCase();
    if (LocalCloudDocParser.isExplicitCloudStubExtension(lowerName) ||
        lowerName.endsWith('.link.html') ||
        p.extension(lowerName) == '.url' ||
        p.extension(lowerName) == '.webloc') {
      return true;
    }

    final localPath = resolveLocalFilePath(
      remote: remote,
      item: item,
      currentPath: currentPath,
    );
    if (localPath == null) return false;

    if (ref != null) {
      try {
        if (ref!
                .read(localCloudDocRegistryProvider.notifier)
                .findForLocalPath(localPath) !=
            null) {
          return true;
        }
      } catch (_) {}
    }

    return _findMatchingSyncRuleTarget(localPath, item) != null;
  }

  /// Resolves a local file on disk to its native cloud web-app [Uri] across all 3 layers:
  /// 1. Local cloud shortcut/stub files (`.gdoc`, `.gsheet`, `.gslides`, `.paper`, `.url`, `.webloc`, `.desktop`, `.link.html`)
  /// 2. UnifyCloud download provenance registry (`LocalCloudDocRegistry`)
  /// 3. UnifyCloud `SyncRule` reverse-mapping for Google Drive / OneDrive folders
  Future<Uri?> resolveLocalWebOpenUri({
    required String localPath,
    required CloudItem item,
  }) async {
    // Layer 1: Direct shortcut/stub file parsing (0 network bytes, 64 KB cap).
    final stubUri = await LocalCloudDocParser.extractCloudWebUrlFromFile(
      localPath,
    );
    if (stubUri != null) {
      return stubUri;
    }

    // Layer 2: UnifyCloud download provenance ledger.
    if (ref != null) {
      LocalCloudDocRecord? record;
      try {
        record = ref!
            .read(localCloudDocRegistryProvider.notifier)
            .findForLocalPath(localPath, resolveSymlinks: true);
      } catch (_) {
        record = null;
      }

      if (record != null) {
        if (record.webUrl != null && record.webUrl!.isNotEmpty) {
          final cachedUri = Uri.tryParse(record.webUrl!);
          if (cachedUri != null && UrlUtils.isValidHttpsUrl(cachedUri)) {
            return cachedUri;
          }
        }
        try {
          final lookup = await rcloneService.getWebOpenUrl(
            remote: record.baseRemote,
            filePath: record.remotePath,
            fileId: record.fileId ?? '',
            remoteDriveId: record.remoteDriveId ?? '',
          );
          if (lookup.url != null && lookup.url!.isNotEmpty) {
            final uri = Uri.tryParse(lookup.url!);
            if (uri != null && UrlUtils.isValidHttpsUrl(uri)) {
              try {
                unawaited(
                  ref!
                      .read(localCloudDocRegistryProvider.notifier)
                      .cacheWebUrl(localPath, lookup.url!),
                );
              } catch (_) {}
              return uri;
            }
          }
        } catch (_) {
          // Offline or removed from cloud; fall through gracefully.
        }
      }
    }

    // Layer 3: UnifyCloud SyncRule reverse lookup for Drive / OneDrive folders.
    final syncTarget = _findMatchingSyncRuleTarget(localPath, item);
    if (syncTarget != null) {
      try {
        final lookup = await rcloneService.getWebOpenUrl(
          remote: syncTarget.remote,
          filePath: syncTarget.remotePath,
        );
        if (lookup.url != null && lookup.url!.isNotEmpty) {
          final uri = Uri.tryParse(lookup.url!);
          if (uri != null && UrlUtils.isValidHttpsUrl(uri)) {
            return uri;
          }
        }
      } catch (_) {
        // Offline or not yet synced; fall back to opening locally.
      }
    }

    return null;
  }

  /// Resolves and launches a local/downloaded cloud doc in its native web app / browser.
  /// Returns `true` if a valid URL was launched, `false` to allow fallback to local app.
  Future<bool> openLocalInWebApp({
    BuildContext? context,
    required String localPath,
    required CloudItem item,
    bool showErrorSnackbar = false,
  }) async {
    final uri = await resolveLocalWebOpenUri(
      localPath: localPath,
      item: item,
    );
    if (uri != null) {
      final launched = await _openWebUrl(uri);
      if (launched) return true;
    }

    if (showErrorSnackbar && context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.unableToOpenFile(item.name)),
        ),
      );
    }
    return false;
  }

  /// Resolves and opens [item] in its native web app (Google Workspace / Microsoft 365)
  /// or directly via [directWebUrl] / `item.webUrl`. Supports both cloud items and
  /// local/downloaded cloud docs. Returns `true` if launched.
  Future<bool> openInWebApp({
    BuildContext? context,
    required String remote,
    required CloudItem item,
    String? currentPath,
    String? directWebUrl,
    bool showErrorSnackbar = false,
  }) async {
    final candidateUrl = (directWebUrl != null && directWebUrl.trim().isNotEmpty)
        ? directWebUrl.trim()
        : (item.webUrl?.trim() ?? '');

    if (candidateUrl.isEmpty && _isLocalRemote(remote)) {
      final localPath = await resolveLocalFilePathAsync(
        remote: remote,
        item: item,
        currentPath: currentPath,
      );
      if (localPath != null) {
        return openLocalInWebApp(
          context: (context != null && context.mounted) ? context : null,
          localPath: localPath,
          item: item,
          showErrorSnackbar: showErrorSnackbar,
        );
      }
    }

    String? resolvedUrl = candidateUrl.isNotEmpty ? candidateUrl : null;
    if (resolvedUrl == null) {
      final baseRemote = SharedRemoteKey.baseRemote(remote);
      final fullSrcPath = resolveRemoteItemPath(item.path, currentPath);
      try {
        final lookup = await rcloneService.getWebOpenUrl(
          remote: baseRemote,
          filePath: fullSrcPath,
          fileId: item.id ?? '',
          remoteDriveId: item.remoteDriveId ?? '',
        );
        resolvedUrl = lookup.url;
      } catch (_) {
        resolvedUrl = null;
      }
    }

    if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
      final uri = Uri.tryParse(resolvedUrl);
      final remoteType = resolveRemoteType(remote);
      final requiresHttps = remoteType == 'drive' ||
          remoteType == 'onedrive' ||
          remoteType == 'dropbox' ||
          remoteType == 'pcloud' ||
          remoteType == 'box' ||
          remoteType == 'yandex' ||
          remoteType == 'kdrive';
      final isAllowed = uri != null &&
          (requiresHttps
              ? UrlUtils.isValidHttpsUrl(uri)
              : UrlUtils.isValidWebUrl(uri));
      if (isAllowed) {
        final launched = await _openWebUrl(uri);
        if (launched) return true;
      }
    }

    if (showErrorSnackbar && context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.unableToOpenFile(item.name)),
        ),
      );
    }
    return false;
  }

  /// Opens a [SharedItem] in its native web app (when enabled & eligible) or
  /// downloads/exports it to the regular preview cache and opens it locally.
  Future<void> openSharedItem({
    BuildContext? context,
    required SharedItem item,
    bool forceLocal = false,
  }) async {
    if (item.isDir) return;

    final previousOp = _currentOperation;
    if (previousOp != null) {
      unawaited(_cancelToken(previousOp));
    }
    final token = _OpenOperationToken();
    _currentOperation = token;

    final resolvedType = item.remoteType.isNotEmpty
        ? item.remoteType.toLowerCase()
        : (resolveRemoteType(item.remote) ?? '');
    final effectiveItem = item.remoteType.isEmpty && resolvedType.isNotEmpty
        ? SharedItem(
            remote: item.remote,
            remoteType: resolvedType,
            id: item.id,
            remoteDriveId: item.remoteDriveId,
            name: item.name,
            path: item.path,
            isDir: item.isDir,
            size: item.size,
            modTime: item.modTime,
            sharedTime: item.sharedTime,
            mimeType: item.mimeType,
            sharedBy: item.sharedBy,
            sharedByEmail: item.sharedByEmail,
            webUrl: item.webUrl,
            canWrite: item.canWrite,
            isMounted: item.isMounted,
            isGoogleNativeDoc: item.isGoogleNativeDoc,
          )
        : item;

    final cloudView = effectiveItem.toCloudItem();
    final settings = _safeReadSettings();
    final webAppEligible = isNativeWebAppEligible(
      remoteType: resolvedType,
      item: cloudView,
    );

    try {
      // 1. Open directly in native web app when enabled (or when item is link-only).
      if ((!forceLocal && settings.openInNativeWebApps && webAppEligible) ||
          !effectiveItem.supportsDirectDownload) {
        final opened = await openInWebApp(
          context: context,
          remote: effectiveItem.virtualRemote,
          item: cloudView,
          directWebUrl: effectiveItem.webUrl,
          showErrorSnackbar: !effectiveItem.supportsDirectDownload,
        );
        if (opened || !effectiveItem.supportsDirectDownload) {
          return;
        }
        // If web-app launch failed for a downloadable file, gracefully fall back to local download.
      }

      if (token.cancelled) return;

      // 2. Download/export to the regular preview cache and open locally.
      final downloadItem = CloudItem(
        name: effectiveItem.effectiveDownloadName,
        path: effectiveItem.effectiveStoragePath,
        isDir: false,
        size: effectiveItem.isGoogleNativeDoc ? 0 : effectiveItem.size,
        modTime: effectiveItem.modTime ?? effectiveItem.sharedTime,
        mimeType: effectiveItem.mimeType,
        id: effectiveItem.id,
        remote: effectiveItem.virtualRemote,
      );

      final cachedFile = await getCachedFile(
        remote: effectiveItem.virtualRemote,
        item: downloadItem,
        fullSrcPath: effectiveItem.effectiveStoragePath,
        isCryptVaultOverride: false,
      );

      final isCached = _isCacheValid(
        cachedFile,
        downloadItem,
        allowZeroRemoteSize: true,
      );
      if (!isCached) {
        final completed = await _downloadSharedToPreviewCache(
          token: token,
          item: effectiveItem,
          cachedFile: cachedFile,
        );
        if (!completed || token.cancelled) {
          return;
        }
      }

      if (token.cancelled) return;

      try {
        await cachedFile.setLastModified(_clock());
      } catch (_) {}
      unawaited(enforcePreviewCachePolicy());

      final result = await _openFile(cachedFile.path);
      if (context != null && context.mounted) {
        _handleOpenResult(context, downloadItem, result);
      }
    } catch (e) {
      if (token.cancelled) return;
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.errorOpeningFile(e.toString())),
          ),
        );
      }
    } finally {
      if (identical(_currentOperation, token)) {
        _currentOperation = null;
      }
    }
  }

  /// Opens an already-present local [file] directly with the host platform's default app.
  Future<void> openLocalFileWithSystemApp({
    BuildContext? context,
    required File file,
    required CloudItem item,
  }) async {
    final result = await _openFile(file.path);
    if (context != null && context.mounted) {
      _handleOpenResult(context, item, result);
    }
  }

  /// Read-only lookup returning either a direct local disk [File] or an already-cached
  /// regular cloud preview [File] without performing any network I/O or touching vaults.
  Future<File?> findCachedPreviewFile({
    required CloudItem item,
    required String remote,
    String? currentPath,
    SharedItem? sharedItem,
  }) async {
    if (item.isDir) return null;

    if (sharedItem != null || SharedRemoteKey.isSharedRemote(remote)) {
      final effectiveShared = sharedItem ??
          SharedItem.fromCloudItem(
            item,
            remote: remote,
            remoteType: resolveRemoteType(remote),
          );
      final downloadItem = CloudItem(
        name: effectiveShared.effectiveDownloadName,
        path: effectiveShared.effectiveStoragePath,
        isDir: false,
        size: effectiveShared.isGoogleNativeDoc ? 0 : effectiveShared.size,
        modTime: effectiveShared.modTime ?? effectiveShared.sharedTime,
        mimeType: effectiveShared.mimeType,
        id: effectiveShared.id,
        remote: effectiveShared.virtualRemote,
      );
      return findCachedRegularPreview(
        remote: effectiveShared.virtualRemote,
        item: downloadItem,
        fullSrcPath: effectiveShared.effectiveStoragePath,
      );
    }

    final localPath = await resolveLocalFilePathAsync(
      remote: remote,
      item: item,
      currentPath: currentPath,
    );
    if (localPath != null) {
      return File(localPath);
    }

    final remoteType = resolveRemoteType(remote);
    if (remoteType == 'crypt') return null;

    final fullSrcPath = resolveRemoteItemPath(item.path, currentPath);
    return findCachedRegularPreview(
      remote: remote,
      item: item,
      fullSrcPath: fullSrcPath,
    );
  }

  /// Fetches [item] to a local file suitable for in-app viewing (e.g. Photo QuickPeek)
  /// without launching an external OS app.
  ///
  /// - Local files return their direct on-disk [File] with zero copy.
  /// - Regular cloud & shared items reuse/populate `unifycloud_previews`.
  /// - Crypt E2E vault items decrypt strictly into the `0700` ephemeral
  ///   `unifycloud_vault_previews` directory.
  /// - Concurrent requests for the exact same cached target share one transfer and
  ///   use atomic `.part_` -> final rename so partial downloads never corrupt the cache.
  Future<File?> fetchPreviewFile({
    required CloudItem item,
    required String remote,
    String? currentPath,
    SharedItem? sharedItem,
    PreviewFetchCancellationToken? cancelToken,
    bool Function()? isCancelled,
  }) async {
    if (item.isDir) return null;
    if ((cancelToken?.isCancelled ?? false) || (isCancelled?.call() ?? false)) {
      return null;
    }

    final isShared = sharedItem != null || SharedRemoteKey.isSharedRemote(remote);
    if (isShared) {
      final resolvedType = (sharedItem?.remoteType.isNotEmpty ?? false)
          ? sharedItem!.remoteType.toLowerCase()
          : (resolveRemoteType(remote) ?? '');
      final effectiveShared = sharedItem ??
          SharedItem.fromCloudItem(
            item,
            remote: remote,
            remoteType: resolvedType,
          );
      if (!effectiveShared.supportsDirectDownload) {
        return null;
      }

      final downloadItem = CloudItem(
        name: effectiveShared.effectiveDownloadName,
        path: effectiveShared.effectiveStoragePath,
        isDir: false,
        size: effectiveShared.isGoogleNativeDoc ? 0 : effectiveShared.size,
        modTime: effectiveShared.modTime ?? effectiveShared.sharedTime,
        mimeType: effectiveShared.mimeType,
        id: effectiveShared.id,
        remote: effectiveShared.virtualRemote,
      );
      final cachedFile = await getCachedFile(
        remote: effectiveShared.virtualRemote,
        item: downloadItem,
        fullSrcPath: effectiveShared.effectiveStoragePath,
        isCryptVaultOverride: false,
      );
      if (_isCacheValid(cachedFile, downloadItem, allowZeroRemoteSize: true)) {
        try {
          await cachedFile.setLastModified(_clock());
        } catch (_) {}
        return cachedFile;
      }
      return _coalescedPreviewDownload(
        cachedFile: cachedFile,
        isVault: false,
        cancelToken: cancelToken,
        isCancelled: isCancelled,
        startJob: (partPath) => rcloneService.startSharedTransfer(
          SharedTransferRequest.fromSharedItem(
            item: effectiveShared,
            dstRemote: '',
            dstPath: partPath,
          ),
        ),
      );
    }

    final localPath = await resolveLocalFilePathAsync(
      remote: remote,
      item: item,
      currentPath: currentPath,
    );
    if (localPath != null) {
      return File(localPath);
    }

    if (remote.trim().isEmpty) return null;

    final fullSrcPath = resolveRemoteItemPath(item.path, currentPath);
    final remoteType = resolveRemoteType(remote);
    final isVault = remoteType == 'crypt';

    final cachedFile = await getCachedFile(
      remote: remote,
      item: item,
      fullSrcPath: fullSrcPath,
      isCryptVaultOverride: isVault,
    );

    if (!isVault &&
        _isCacheValid(
          cachedFile,
          item,
          allowZeroRemoteSize: SharedItem.isGoogleNativeMime(item.mimeType),
        )) {
      try {
        await cachedFile.setLastModified(_clock());
      } catch (_) {}
      return cachedFile;
    }

    return _coalescedPreviewDownload(
      cachedFile: cachedFile,
      isVault: isVault,
      cancelToken: cancelToken,
      isCancelled: isCancelled,
      startJob: (partPath) => rcloneService.startTransfer(
        srcRemote: remote,
        srcPath: fullSrcPath,
        dstRemote: '',
        dstPath: partPath,
      ),
    );
  }

  Future<File?> _coalescedPreviewDownload({
    required File cachedFile,
    required bool isVault,
    required Future<TransferJob> Function(String partPath) startJob,
    PreviewFetchCancellationToken? cancelToken,
    bool Function()? isCancelled,
  }) async {
    final key = cachedFile.path;
    final existing = _inflightPreviewFetches[key];
    if (existing != null) {
      existing.subscribers++;
      var callerCancelled = false;
      void handleCancel() {
        if (callerCancelled) return;
        callerCancelled = true;
        existing.subscribers--;
        if (existing.subscribers <= 0) {
          unawaited(_cancelToken(existing.token));
        }
      }

      cancelToken?.addCancelListener(() async => handleCancel());
      try {
        final result = await existing.future;
        if (callerCancelled || (isCancelled?.call() ?? false)) return null;
        return result;
      } finally {
        if (!callerCancelled) {
          existing.subscribers--;
        }
      }
    }

    final opToken = _OpenOperationToken();
    final partFile = File('${cachedFile.path}.part_${++_partFileCounter}');

    late final _InflightPreviewFetch entry;
    final completer = Completer<File?>();
    completer.future.ignore();
    entry = _InflightPreviewFetch(token: opToken, future: completer.future);
    _inflightPreviewFetches[key] = entry;

    var callerCancelled = false;
    void handleCancel() {
      if (callerCancelled) return;
      callerCancelled = true;
      entry.subscribers--;
      if (entry.subscribers <= 0) {
        unawaited(_cancelToken(opToken));
      }
    }

    cancelToken?.addCancelListener(() async => handleCancel());

    try {
      final completed = await _pollPreviewTransfer(
        token: opToken,
        cachedFile: partFile,
        startJob: () => startJob(partFile.path),
        isCancelled: () =>
            opToken.cancelled ||
            entry.subscribers <= 0 ||
            (entry.subscribers == 1 && (isCancelled?.call() ?? false)),
      );
      if (!completed || opToken.cancelled) {
        if (await partFile.exists()) {
          try {
            await partFile.delete();
          } catch (_) {}
        }
        completer.complete(null);
        return null;
      }
      if (await partFile.exists()) {
        try {
          if (await cachedFile.exists()) {
            await cachedFile.delete();
          }
          await partFile.rename(cachedFile.path);
        } catch (_) {
          // Cross-device or race fallback: copy then delete part.
          await partFile.copy(cachedFile.path);
          try {
            await partFile.delete();
          } catch (_) {}
        }
      }
      if (!await cachedFile.exists()) {
        completer.complete(null);
        return null;
      }
      if (isVault) {
        await _restrictPosixFilePermissions(cachedFile);
      } else {
        try {
          await cachedFile.setLastModified(_clock());
        } catch (_) {}
        unawaited(enforcePreviewCachePolicy());
      }
      completer.complete(cachedFile);
      if (callerCancelled || (isCancelled?.call() ?? false)) return null;
      return cachedFile;
    } catch (e) {
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      if (!completer.isCompleted) {
        completer.completeError(e);
      }
      rethrow;
    } finally {
      if (identical(_inflightPreviewFetches[key], entry)) {
        _inflightPreviewFetches.remove(key);
      }
      if (!callerCancelled) {
        entry.subscribers--;
      }
    }
  }

  /// Opens [item] using the system's preferred app or its native web app.
  /// If the item is already on local disk, it opens it directly without copying.
  /// If "Open in native web apps" is enabled and [item] is an eligible Google Workspace
  /// or Microsoft Office document on Google Drive / OneDrive (unless [forceLocal] is true),
  /// opens it directly in the native web app before falling back to local preview download.
  /// Files inside a `crypt` vault are isolated in an ephemeral `0700` temp directory.
  Future<void> openCloudItem({
    BuildContext? context,
    required CloudItem item,
    String? remote,
    String? currentPath,
    bool forceLocal = false,
  }) async {
    if (item.isDir) return;

    final effectiveRemote =
        remote ?? item.remote ?? ref?.read(fileExplorerProvider).currentRemote ?? '';

    if (SharedRemoteKey.isSharedRemote(effectiveRemote)) {
      await openSharedItem(
        context: context,
        item: SharedItem.fromCloudItem(
          item,
          remote: effectiveRemote,
          remoteType: resolveRemoteType(effectiveRemote),
        ),
        forceLocal: forceLocal,
      );
      return;
    }

    final localPath = resolveLocalFilePath(
      remote: effectiveRemote,
      item: item,
      currentPath: currentPath,
    );

    // If found on local disk, check "Cloud and local" web-app resolution first
    // (unless forceLocal is explicitly requested), falling back seamlessly to local app.
    if (localPath != null) {
      if (!forceLocal && _safeReadSettings().openLocalInNativeWebApps) {
        final openedInWeb = await openLocalInWebApp(
          context: context,
          localPath: localPath,
          item: item,
        );
        if (openedInWeb) {
          return;
        }
      }
      final result = await _openFile(localPath);
      if (context != null && context.mounted) {
        _handleOpenResult(context, item, result);
      }
      return;
    }

    if (effectiveRemote.isEmpty) {
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.noCloudSelected)),
        );
      }
      return;
    }

    final previousOp = _currentOperation;
    if (previousOp != null) {
      unawaited(_cancelToken(previousOp));
    }
    final token = _OpenOperationToken();
    _currentOperation = token;

    final activePath =
        currentPath ?? ref?.read(fileExplorerProvider).currentPath ?? '';
    final fullSrcPath = resolveRemoteItemPath(item.path, activePath);
    final remoteType = resolveRemoteType(effectiveRemote);
    final isVault = remoteType == 'crypt';

    try {
      // Open Google Workspace & Microsoft Office docs directly in native web apps when enabled.
      // Unexportable Google Drive link items (.link.html / application/x-link-html) have no
      // offline export format, so tapping them always opens their webViewLink directly unless
      // forceLocal was explicitly requested.
      final isLinkOnlyDriveItem = remoteType == 'drive' && isCloudLinkItem(item);
      if (!forceLocal &&
          !isVault &&
          (isLinkOnlyDriveItem ||
              (_safeReadSettings().openInNativeWebApps &&
                  isNativeWebAppEligible(remoteType: remoteType, item: item)))) {
        final openedInWeb = await openInWebApp(
          context: context,
          remote: effectiveRemote,
          item: item,
          currentPath: activePath,
        );
        if (openedInWeb) {
          return;
        }
      }

      if (token.cancelled) return;

      final cachedFile = await getCachedFile(
        remote: effectiveRemote,
        item: item,
        fullSrcPath: fullSrcPath,
        isCryptVaultOverride: isVault,
      );

      final isCached = _isCacheValid(
        cachedFile,
        item,
        allowZeroRemoteSize: SharedItem.isGoogleNativeMime(item.mimeType),
      );
      if (!isCached) {
        final completed = await _downloadToPreviewCache(
          token: token,
          remote: effectiveRemote,
          fullSrcPath: fullSrcPath,
          cachedFile: cachedFile,
        );
        if (!completed || token.cancelled) {
          return;
        }
      }

      if (token.cancelled) return;

      // Update mtime on hit/write so LRU size eviction keeps recently opened previews.
      if (isVault) {
        await _restrictPosixFilePermissions(cachedFile);
      } else {
        try {
          await cachedFile.setLastModified(_clock());
        } catch (_) {}
        unawaited(enforcePreviewCachePolicy());
      }

      final result = await _openFile(cachedFile.path);
      if (context != null && context.mounted) {
        _handleOpenResult(context, item, result);
      }
    } catch (e) {
      if (token.cancelled) return;
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.errorOpeningFile(e.toString())),
          ),
        );
      }
    } finally {
      if (identical(_currentOperation, token)) {
        _currentOperation = null;
      }
    }
  }
}
