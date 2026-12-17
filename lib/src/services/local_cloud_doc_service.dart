import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

import '../models/shared_models.dart';
import '../providers/settings_provider.dart';
import '../utils/url_utils.dart';

/// Parses local cloud document shortcut/stub files (`.gdoc`, `.gsheet`, `.gslides`,
/// `.gdraw`, `.gform`, `.paper`, rclone `.link.html`, `.url`, `.webloc`, `.desktop`)
/// into validated cloud web-app [Uri]s without ever reading large binaries or
/// trusting arbitrary non-cloud domains.
class LocalCloudDocParser {
  const LocalCloudDocParser._();

  /// Hard upper bound on bytes read when inspecting a local shortcut/stub file.
  static const int maxStubFileBytes = 64 * 1024; // 64 KB

  static const Set<String> googleStubExtensions = {
    '.gdoc',
    '.gsheet',
    '.gslides',
    '.gdraw',
    '.gform',
    '.gjam',
    '.gmap',
    '.gsite',
    '.gshortcut',
    '.gscript',
  };

  static const Set<String> dropboxStubExtensions = {
    '.paper',
    '.papert',
  };

  static const Set<String> genericShortcutExtensions = {
    '.url',
    '.webloc',
    '.desktop',
  };

  static final RegExp _driveIdRegex = RegExp(r'^[A-Za-z0-9_-]{8,160}$');
  static final RegExp _resourceKeyRegex = RegExp(r'^[A-Za-z0-9_-]{4,128}$');
  static final RegExp _weblocUrlRegex = RegExp(
    r'<key>\s*URL\s*</key>\s*<string>([^<]+)</string>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _metaRefreshRegex = RegExp(
    r'''<meta[^>]+http-equiv\s*=\s*["']?refresh["']?[^>]+content\s*=\s*["'][^"']*url\s*=\s*([^"';\s>]+)''',
    caseSensitive: false,
  );
  static final RegExp _metaRefreshAltRegex = RegExp(
    r'''<meta[^>]+content\s*=\s*["'][^"']*url\s*=\s*([^"';\s>]+)[^>]+http-equiv\s*=\s*["']?refresh["']?''',
    caseSensitive: false,
  );
  static final RegExp _anchorHrefRegex = RegExp(
    r'''<a[^>]+href\s*=\s*["'](https?://[^"']+)["']''',
    caseSensitive: false,
  );

  /// Whether [fileName] is an explicit cloud-only stub extension (e.g. `.gdoc`, `.paper`).
  static bool isExplicitCloudStubExtension(String fileName) {
    final lower = fileName.trim().toLowerCase();
    final ext = p.extension(lower);
    return googleStubExtensions.contains(ext) ||
        dropboxStubExtensions.contains(ext);
  }

  /// Whether [fileName] has any supported local cloud shortcut/stub extension
  /// (explicit cloud stubs OR generic `.link.html`, `.url`, `.webloc`, `.desktop`).
  static bool isLocalCloudStubExtension(String fileName) {
    final lower = fileName.trim().toLowerCase();
    if (lower.endsWith('.link.html')) return true;
    final ext = p.extension(lower);
    return googleStubExtensions.contains(ext) ||
        dropboxStubExtensions.contains(ext) ||
        genericShortcutExtensions.contains(ext);
  }

  /// Validates whether [uri] points to a trusted cloud workspace domain (Google
  /// Workspace, Microsoft 365 / OneDrive / SharePoint, Dropbox, or a connected
  /// Nextcloud/ownCloud server host).
  static bool isTrustedCloudWorkspaceUri(
    Uri uri, {
    Set<String> trustedNextcloudHosts = const {},
  }) {
    final host = uri.host.trim().toLowerCase();
    if (host.isEmpty) return false;

    final matchesNextcloud = trustedNextcloudHosts.any(
      (h) => h.trim().toLowerCase() == host,
    );
    if (matchesNextcloud) {
      return UrlUtils.isValidWebUrl(uri);
    }

    if (!UrlUtils.isValidHttpsUrl(uri)) return false;

    return _isGoogleWorkspaceUri(uri) ||
        _isMicrosoftCloudHost(host) ||
        _isDropboxHost(host);
  }

  static bool _isGoogleWorkspaceUri(Uri uri) {
    final host = uri.host.trim().toLowerCase();
    if (host == 'docs.google.com' ||
        host == 'drive.google.com' ||
        host == 'sheets.google.com' ||
        host == 'slides.google.com' ||
        host == 'forms.google.com' ||
        host == 'drawings.google.com' ||
        host == 'jamboard.google.com' ||
        host == 'sites.google.com' ||
        host == 'script.google.com' ||
        host == 'maps.google.com' ||
        host == 'mymaps.google.com' ||
        host == 'colab.research.google.com' ||
        host == 'lookerstudio.google.com' ||
        host == 'datastudio.google.com' ||
        host == 'earth.google.com') {
      return true;
    }
    if (host == 'www.google.com' || host == 'google.com') {
      final lowerPath = uri.path.toLowerCase();
      return lowerPath == '/maps' || lowerPath.startsWith('/maps/');
    }
    return false;
  }

  static bool _isMicrosoftCloudHost(String host) {
    return host == '1drv.ms' ||
        host == 'onedrive.live.com' ||
        host == 'onedrive.com' ||
        host.endsWith('.onedrive.com') ||
        host.endsWith('.sharepoint.com') ||
        host.endsWith('.sharepoint.us') ||
        host.endsWith('.sharepoint.de') ||
        host.endsWith('.sharepoint.cn') ||
        host == 'office.com' ||
        host.endsWith('.office.com') ||
        host == 'office365.com' ||
        host.endsWith('.office365.com') ||
        host.endsWith('.officeapps.live.com') ||
        host == 'sway.cloud.microsoft' ||
        host.endsWith('.cloud.microsoft');
  }

  static bool _isDropboxHost(String host) {
    return host == 'dropbox.com' || host.endsWith('.dropbox.com');
  }

  /// Reads up to [maxStubFileBytes] from [localPath] and extracts a validated
  /// cloud workspace [Uri], or returns `null` if the file is not a supported/valid
  /// cloud shortcut.
  static Future<Uri?> extractCloudWebUrlFromFile(
    String localPath, {
    Set<String> trustedNextcloudHosts = const {},
  }) async {
    final trimmedPath = localPath.trim();
    if (trimmedPath.isEmpty) return null;

    final fileName = p.basename(trimmedPath);
    if (!isLocalCloudStubExtension(fileName)) return null;

    try {
      final file = File(trimmedPath);
      if (!await file.exists()) return null;
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file ||
          stat.size <= 0 ||
          stat.size > maxStubFileBytes) {
        return null;
      }

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > maxStubFileBytes) return null;
      final content = utf8.decode(bytes, allowMalformed: true);
      return extractCloudWebUrlFromContent(
        fileName: fileName,
        content: content,
        trustedNextcloudHosts: trustedNextcloudHosts,
      );
    } catch (_) {
      return null;
    }
  }

  /// Pure content parser exposed for direct unit testing and in-memory reuse.
  static Uri? extractCloudWebUrlFromContent({
    required String fileName,
    required String content,
    Set<String> trustedNextcloudHosts = const {},
  }) {
    final lowerName = fileName.trim().toLowerCase();
    final ext = p.extension(lowerName);

    if (googleStubExtensions.contains(ext)) {
      return _parseGoogleJsonStub(ext, content);
    }
    if (dropboxStubExtensions.contains(ext)) {
      return _parseDropboxPaperStub(content);
    }
    if (lowerName.endsWith('.link.html')) {
      return _parseLinkHtml(
        content,
        trustedNextcloudHosts: trustedNextcloudHosts,
      );
    }
    if (ext == '.url') {
      return _parseWindowsUrlShortcut(
        content,
        trustedNextcloudHosts: trustedNextcloudHosts,
      );
    }
    if (ext == '.desktop') {
      return _parseFreedesktopLink(
        content,
        trustedNextcloudHosts: trustedNextcloudHosts,
      );
    }
    if (ext == '.webloc') {
      return _parseMacWebloc(
        content,
        trustedNextcloudHosts: trustedNextcloudHosts,
      );
    }
    return null;
  }

  static Uri? _parseGoogleJsonStub(String ext, String content) {
    try {
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic>) return null;

      final rawUrl = (decoded['url'] as String?)?.trim() ?? '';
      if (rawUrl.isNotEmpty) {
        final uri = Uri.tryParse(rawUrl);
        if (uri != null &&
            UrlUtils.isValidHttpsUrl(uri) &&
            _isGoogleWorkspaceUri(uri)) {
          return uri;
        }
      }

      var rawId = (decoded['doc_id'] ??
              decoded['resource_id'] ??
              decoded['file_id'] ??
              '')
          .toString()
          .trim();
      if (rawId.contains(':')) {
        // Older Google Drive clients encoded "document:<id>" / "spreadsheet:<id>"
        rawId = rawId.split(':').last.trim();
      }
      if (!_driveIdRegex.hasMatch(rawId)) return null;

      final rawResourceKey =
          (decoded['resource_key'] ?? decoded['resourceKey'] ?? '')
              .toString()
              .trim();
      final validKey =
          _resourceKeyRegex.hasMatch(rawResourceKey) ? rawResourceKey : null;

      final query = <String, String>{};
      final String baseUrl;
      switch (ext) {
        case '.gdoc':
          baseUrl = 'https://docs.google.com/document/d/$rawId/edit';
        case '.gsheet':
          baseUrl = 'https://docs.google.com/spreadsheets/d/$rawId/edit';
        case '.gslides':
          baseUrl = 'https://docs.google.com/presentation/d/$rawId/edit';
        case '.gdraw':
          baseUrl = 'https://docs.google.com/drawings/d/$rawId/edit';
        case '.gform':
          baseUrl = 'https://docs.google.com/forms/d/$rawId/edit';
        case '.gjam':
          baseUrl = 'https://jamboard.google.com/d/$rawId/edit';
        case '.gsite':
          baseUrl = 'https://sites.google.com/d/$rawId/edit';
        case '.gscript':
          baseUrl = 'https://script.google.com/d/$rawId/edit';
        default:
          baseUrl = 'https://drive.google.com/open';
          query['id'] = rawId;
      }
      if (validKey != null) {
        query['resourcekey'] = validKey;
      }
      final parsed = Uri.parse(baseUrl);
      return query.isEmpty ? parsed : parsed.replace(queryParameters: query);
    } catch (_) {
      return null;
    }
  }

  static Uri? _parseDropboxPaperStub(String content) {
    try {
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic>) return null;
      final rawUrl = (decoded['url'] as String?)?.trim() ?? '';
      if (rawUrl.isEmpty) return null;
      final uri = Uri.tryParse(rawUrl);
      if (uri != null &&
          UrlUtils.isValidHttpsUrl(uri) &&
          _isDropboxHost(uri.host.toLowerCase())) {
        return uri;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Uri? _parseWindowsUrlShortcut(
    String content, {
    required Set<String> trustedNextcloudHosts,
  }) {
    for (final rawLine in const LineSplitter().convert(content)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith(';') || line.startsWith('#')) {
        continue;
      }
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      final key = line.substring(0, eq).trim().toLowerCase();
      if (key != 'url') continue;
      final value = _stripOuterQuotes(line.substring(eq + 1).trim());
      final uri = Uri.tryParse(value);
      if (uri != null &&
          isTrustedCloudWorkspaceUri(
            uri,
            trustedNextcloudHosts: trustedNextcloudHosts,
          )) {
        return uri;
      }
    }
    return null;
  }

  static Uri? _parseFreedesktopLink(
    String content, {
    required Set<String> trustedNextcloudHosts,
  }) {
    var inDesktopEntry = false;
    var isLinkType = false;
    String? candidateUrl;

    for (final rawLine in const LineSplitter().convert(content)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('[') && line.endsWith(']')) {
        inDesktopEntry = line == '[Desktop Entry]';
        continue;
      }
      if (!inDesktopEntry) continue;
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      final key = line.substring(0, eq).trim();
      final value = line.substring(eq + 1).trim();
      if (key == 'Type') {
        isLinkType = value.toLowerCase() == 'link';
      } else if (key == 'URL') {
        candidateUrl = _stripOuterQuotes(value);
      }
    }

    if (!isLinkType || candidateUrl == null || candidateUrl.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(candidateUrl);
    if (uri != null &&
        isTrustedCloudWorkspaceUri(
          uri,
          trustedNextcloudHosts: trustedNextcloudHosts,
        )) {
      return uri;
    }
    return null;
  }

  static Uri? _parseMacWebloc(
    String content, {
    required Set<String> trustedNextcloudHosts,
  }) {
    final match = _weblocUrlRegex.firstMatch(content);
    if (match == null) return null;
    final raw = _decodeBasicXmlEntities(match.group(1)!.trim());
    final uri = Uri.tryParse(raw);
    if (uri != null &&
        isTrustedCloudWorkspaceUri(
          uri,
          trustedNextcloudHosts: trustedNextcloudHosts,
        )) {
      return uri;
    }
    return null;
  }

  static Uri? _parseLinkHtml(
    String content, {
    required Set<String> trustedNextcloudHosts,
  }) {
    for (final regex in [
      _metaRefreshRegex,
      _metaRefreshAltRegex,
      _anchorHrefRegex,
    ]) {
      final match = regex.firstMatch(content);
      if (match == null) continue;
      final raw = _decodeBasicXmlEntities(
        _stripOuterQuotes(match.group(1)!.trim()),
      );
      final uri = Uri.tryParse(raw);
      if (uri != null &&
          isTrustedCloudWorkspaceUri(
            uri,
            trustedNextcloudHosts: trustedNextcloudHosts,
          )) {
        return uri;
      }
    }
    return null;
  }

  static String _stripOuterQuotes(String raw) {
    if (raw.length >= 2 &&
        ((raw.startsWith('"') && raw.endsWith('"')) ||
            (raw.startsWith("'") && raw.endsWith("'")))) {
      return raw.substring(1, raw.length - 1).trim();
    }
    return raw;
  }

  static String _decodeBasicXmlEntities(String raw) {
    return raw
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');
  }
}

/// Lightweight provenance record linking a local file downloaded via UnifyCloud
/// back to its source cloud document for native web-app opening.
class LocalCloudDocRecord {
  const LocalCloudDocRecord({
    required this.localPath,
    required this.remote,
    required this.remoteType,
    required this.remotePath,
    this.fileId,
    this.remoteDriveId,
    this.webUrl,
    required this.updatedAt,
  });

  factory LocalCloudDocRecord.fromJson(Map<String, dynamic> json) {
    return LocalCloudDocRecord(
      localPath: json['local_path'] as String? ?? '',
      remote: json['remote'] as String? ?? '',
      remoteType: (json['remote_type'] as String? ?? '').trim().toLowerCase(),
      remotePath: json['remote_path'] as String? ?? '',
      fileId: _nonEmpty(json['file_id'] as String?),
      remoteDriveId: _nonEmpty(json['remote_drive_id'] as String?),
      webUrl: _nonEmpty(json['web_url'] as String?),
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  final String localPath;
  final String remote;
  final String remoteType;
  final String remotePath;
  final String? fileId;
  final String? remoteDriveId;
  final String? webUrl;
  final DateTime updatedAt;

  static String? _nonEmpty(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  String get baseRemote => SharedRemoteKey.baseRemote(remote);

  LocalCloudDocRecord copyWith({
    String? webUrl,
    DateTime? updatedAt,
  }) {
    return LocalCloudDocRecord(
      localPath: localPath,
      remote: remote,
      remoteType: remoteType,
      remotePath: remotePath,
      fileId: fileId,
      remoteDriveId: remoteDriveId,
      webUrl: webUrl ?? this.webUrl,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'local_path': localPath,
        'remote': remote,
        'remote_type': remoteType,
        'remote_path': remotePath,
        if (fileId != null) 'file_id': fileId,
        if (remoteDriveId != null) 'remote_drive_id': remoteDriveId,
        if (webUrl != null) 'web_url': webUrl,
        'updated_at': updatedAt.toUtc().toIso8601String(),
      };
}

/// Provider exposing the bounded local download provenance ledger for native web apps.
final localCloudDocRegistryProvider = NotifierProvider<
    LocalCloudDocRegistryNotifier, Map<String, LocalCloudDocRecord>>(
  LocalCloudDocRegistryNotifier.new,
);

/// Bounded LRU registry mapping UnifyCloud-downloaded Google Drive & OneDrive
/// local file paths back to their live cloud document identifiers/URLs.
class LocalCloudDocRegistryNotifier
    extends Notifier<Map<String, LocalCloudDocRecord>> {
  LocalCloudDocRegistryNotifier([this._initialRecords]);

  static const String storageKey = 'unifycloud_local_cloud_docs_v1';
  static const int maxEntries = 300;

  final Map<String, LocalCloudDocRecord>? _initialRecords;
  bool _hasLocalChanges = false;
  Future<void> _persistQueue = Future<void>.value();

  FlutterSecureStorage get _storage => ref.read(settingsStorageProvider);

  /// Canonicalizes a local filesystem path for reliable cross-view matching.
  static String normalizeLocalPath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return '';
    return p.normalize(trimmed);
  }

  static String? _tryResolveSymlinks(String normalizedPath) {
    if (normalizedPath.isEmpty) return null;
    try {
      final f = File(normalizedPath);
      if (f.existsSync()) {
        final resolved = p.normalize(f.resolveSymbolicLinksSync());
        if (resolved != normalizedPath) return resolved;
      }
    } catch (_) {}
    return null;
  }

  @override
  Map<String, LocalCloudDocRecord> build() {
    _hasLocalChanges = false;
    if (_initialRecords != null) {
      return Map<String, LocalCloudDocRecord>.unmodifiable(_initialRecords);
    }
    scheduleMicrotask(_loadFromStorage);
    return const {};
  }

  Future<void> _loadFromStorage() async {
    try {
      final rawJson = await _storage.read(key: storageKey);
      if (!ref.mounted || _hasLocalChanges) return;
      if (rawJson == null || rawJson.trim().isEmpty) return;

      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return;
      final loaded = <String, LocalCloudDocRecord>{};
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final record = LocalCloudDocRecord.fromJson(item);
          final key = normalizeLocalPath(record.localPath);
          if (key.isNotEmpty &&
              record.remote.isNotEmpty &&
              (record.remoteType == 'drive' ||
                  record.remoteType == 'onedrive')) {
            loaded[key] = record;
          }
        }
      }
      state = Map<String, LocalCloudDocRecord>.unmodifiable(loaded);
    } catch (_) {
      // Fallback to empty map on parse/storage error.
    }
  }

  Future<void> _persist(Map<String, LocalCloudDocRecord> next) {
    _hasLocalChanges = true;
    state = Map<String, LocalCloudDocRecord>.unmodifiable(next);
    final completer = Completer<void>();
    _persistQueue = _persistQueue.then((_) async {
      try {
        final payload = jsonEncode(
          next.values.map((r) => r.toJson()).toList(growable: false),
        );
        await _storage.write(key: storageKey, value: payload);
      } catch (_) {
      } finally {
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });
    return completer.future;
  }

  /// Records a downloaded Google Drive / OneDrive document's provenance.
  /// Strictly ignores Crypt E2E vaults and unsupported providers.
  Future<void> recordDownload({
    required String localPath,
    required String remote,
    required String remoteType,
    required String remotePath,
    String? fileId,
    String? remoteDriveId,
    String? webUrl,
  }) async {
    final normalizedType = remoteType.trim().toLowerCase();
    if (normalizedType != 'drive' && normalizedType != 'onedrive') return;

    final key = normalizeLocalPath(localPath);
    final cleanRemote = remote.trim();
    if (key.isEmpty || cleanRemote.isEmpty) return;

    final next = Map<String, LocalCloudDocRecord>.from(state);
    next.remove(key);
    next[key] = LocalCloudDocRecord(
      localPath: key,
      remote: cleanRemote,
      remoteType: normalizedType,
      remotePath: remotePath.trim(),
      fileId: fileId?.trim().isNotEmpty == true ? fileId!.trim() : null,
      remoteDriveId: remoteDriveId?.trim().isNotEmpty == true
          ? remoteDriveId!.trim()
          : null,
      webUrl: webUrl?.trim().isNotEmpty == true ? webUrl!.trim() : null,
      updatedAt: DateTime.now().toUtc(),
    );

    if (next.length > maxEntries) {
      final sorted = next.entries.toList()
        ..sort((a, b) => a.value.updatedAt.compareTo(b.value.updatedAt));
      final excess = next.length - maxEntries;
      for (var i = 0; i < excess; i++) {
        next.remove(sorted[i].key);
      }
    }

    await _persist(next);
  }

  /// Looks up a provenance record for [localPath].
  ///
  /// Uses a pure O(1) normalized-path lookup by default so UI menu checks never
  /// trigger synchronous disk syscalls; pass [resolveSymlinks] = `true` during
  /// explicit open/registration paths when symlink canonicalization is desired.
  LocalCloudDocRecord? findForLocalPath(
    String localPath, {
    bool resolveSymlinks = false,
  }) {
    final key = normalizeLocalPath(localPath);
    if (key.isEmpty) return null;
    final exact = state[key];
    if (exact != null) return exact;
    if (resolveSymlinks) {
      final resolved = _tryResolveSymlinks(key);
      if (resolved != null) {
        return state[resolved];
      }
    }
    return null;
  }

  /// Caches a resolved [webUrl] on an existing provenance record for instant future opens.
  Future<void> cacheWebUrl(String localPath, String webUrl) async {
    final cleanUrl = webUrl.trim();
    if (cleanUrl.isEmpty) return;
    final existing = findForLocalPath(localPath, resolveSymlinks: true);
    if (existing == null || existing.webUrl == cleanUrl) return;
    final next = Map<String, LocalCloudDocRecord>.from(state);
    next[existing.localPath] = existing.copyWith(
      webUrl: cleanUrl,
      updatedAt: DateTime.now().toUtc(),
    );
    await _persist(next);
  }

  /// Removes all recorded download provenance belonging to disconnected [remote].
  Future<void> removeByRemote(String remote) async {
    final base = SharedRemoteKey.baseRemote(remote);
    if (base.isEmpty) return;
    final next = Map<String, LocalCloudDocRecord>.from(state)
      ..removeWhere((_, record) => record.baseRemote == base);
    if (next.length != state.length) {
      await _persist(next);
    }
  }

  /// Clears all download provenance records (e.g. during Clear All Credentials).
  Future<void> clearAll() async {
    _hasLocalChanges = true;
    state = const {};
    final completer = Completer<void>();
    _persistQueue = _persistQueue.then((_) async {
      try {
        await _storage.delete(key: storageKey);
      } catch (_) {
      } finally {
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });
    return completer.future;
  }
}
