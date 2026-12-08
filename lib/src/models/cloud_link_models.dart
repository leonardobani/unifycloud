import 'cloud_models.dart';
import 'shared_models.dart';

/// Cloud provider detected from a pasted or OS-dispatched URL.
enum CloudLinkProvider {
  drive,
  onedrive,
  dropbox,
  nextcloud,
  unknown;

  static CloudLinkProvider fromBackendString(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'drive':
        return CloudLinkProvider.drive;
      case 'onedrive':
        return CloudLinkProvider.onedrive;
      case 'dropbox':
        return CloudLinkProvider.dropbox;
      case 'webdav':
      case 'nextcloud':
      case 'owncloud':
        return CloudLinkProvider.nextcloud;
      default:
        return CloudLinkProvider.unknown;
    }
  }

  /// Matching rclone remote `type` string for filtering connected accounts.
  String? get rcloneType {
    switch (this) {
      case CloudLinkProvider.drive:
        return 'drive';
      case CloudLinkProvider.onedrive:
        return 'onedrive';
      case CloudLinkProvider.dropbox:
        return 'dropbox';
      case CloudLinkProvider.nextcloud:
        return 'webdav';
      case CloudLinkProvider.unknown:
        return null;
    }
  }

  /// Provider key passed to `AddCloudScreen(initialProvider: ...)` when prompting to connect.
  String? get addCloudProviderKey {
    switch (this) {
      case CloudLinkProvider.drive:
        return 'drive';
      case CloudLinkProvider.onedrive:
        return 'onedrive';
      case CloudLinkProvider.dropbox:
        return 'dropbox';
      case CloudLinkProvider.nextcloud:
        return 'nextcloud';
      case CloudLinkProvider.unknown:
        return null;
    }
  }
}

/// Immediate pure-Dart preview of a pasted or shared link prior to calling Go FFI.
class CloudLinkPreview {
  const CloudLinkPreview({
    required this.normalizedUrl,
    required this.provider,
    this.isValid = true,
  });

  final String normalizedUrl;
  final CloudLinkProvider provider;
  final bool isValid;

  bool get isSupported => isValid && provider != CloudLinkProvider.unknown;
}

/// Pure-Dart URL extractor and provider detector used by both the manual Paste dialog
/// and incoming OS intents / share-sheet snippets.
class CloudLinkParser {
  static final RegExp _urlExtractRe = RegExp(
    r'''https?://[^\s<>"']+''',
    caseSensitive: false,
  );
  static final RegExp _trailingPunctRe = RegExp(r'[.,;)\]}]+$');

  /// Extracts the first `http://` or `https://` URL from arbitrary text (e.g. an Android
  /// `ACTION_SEND` share message such as `"Check this out: https://drive.google.com/..."`).
  static String? extractUrl(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return null;
    final match = _urlExtractRe.firstMatch(trimmed);
    if (match == null) return null;
    final cleaned = match.group(0)!.replaceAll(_trailingPunctRe, '').trim();
    final parsed = Uri.tryParse(cleaned);
    if (parsed == null ||
        !parsed.hasAuthority ||
        parsed.host.trim().isEmpty ||
        (parsed.scheme.toLowerCase() != 'http' &&
            parsed.scheme.toLowerCase() != 'https')) {
      return null;
    }
    return cleaned;
  }

  /// Classifies [rawText] against known cloud providers and connected Nextcloud remotes.
  static CloudLinkPreview? parse(
    String rawText, {
    List<CloudRemote> connectedRemotes = const [],
  }) {
    final extracted = extractUrl(rawText);
    if (extracted == null) return null;

    final uri = Uri.tryParse(extracted);
    if (uri == null || uri.host.isEmpty) return null;
    final host = uri.host.toLowerCase();
    final lowerPath = uri.path.toLowerCase();

    if (host == 'drive.google.com' || host == 'docs.google.com') {
      return CloudLinkPreview(
        normalizedUrl: extracted,
        provider: CloudLinkProvider.drive,
      );
    }

    if (host == '1drv.ms' ||
        host == 'onedrive.live.com' ||
        host == 'www.onedrive.live.com' ||
        host.endsWith('.sharepoint.com') ||
        host.endsWith('.sharepoint-df.com')) {
      return CloudLinkPreview(
        normalizedUrl: extracted,
        provider: CloudLinkProvider.onedrive,
      );
    }

    if ((host == 'dropbox.com' || host == 'www.dropbox.com') &&
        (lowerPath.startsWith('/s/') ||
            lowerPath.startsWith('/sh/') ||
            lowerPath.startsWith('/scl/fi/') ||
            lowerPath.startsWith('/scl/fo/') ||
            lowerPath.startsWith('/home/'))) {
      return CloudLinkPreview(
        normalizedUrl: extracted,
        provider: CloudLinkProvider.dropbox,
      );
    }

    // Check if the URL matches a Nextcloud / ownCloud path pattern on a connected webdav remote.
    if ((lowerPath.contains('/apps/files') ||
            RegExp(r'^/f/[0-9]+(?:/|$)').hasMatch(lowerPath)) &&
        connectedRemotes.any(
          (r) => r.type.toLowerCase() == 'webdav' && r.supportsShared,
        )) {
      return CloudLinkPreview(
        normalizedUrl: extracted,
        provider: CloudLinkProvider.nextcloud,
      );
    }

    return CloudLinkPreview(
      normalizedUrl: extracted,
      provider: CloudLinkProvider.unknown,
    );
  }
}

/// Resolution kind returned by Go's `ResolveCloudLink` FFI function.
enum CloudLinkResolutionKind {
  sharedItem,
  nativeFolder,
  error;

  static CloudLinkResolutionKind fromString(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'shared_item':
        return CloudLinkResolutionKind.sharedItem;
      case 'native_folder':
        return CloudLinkResolutionKind.nativeFolder;
      default:
        return CloudLinkResolutionKind.error;
    }
  }
}

/// Structured result returned by Go's `ResolveCloudLink`.
class CloudLinkResolutionResult {
  const CloudLinkResolutionResult({
    required this.provider,
    required this.kind,
    this.errorCode,
    this.errorMessage,
    this.remote,
    this.nativePath,
    this.item,
    this.resourceKey,
  });

  factory CloudLinkResolutionResult.fromJson(Map<String, dynamic> json) {
    final rawItem = json['item'];
    return CloudLinkResolutionResult(
      provider: CloudLinkProvider.fromBackendString(json['provider'] as String?),
      kind: CloudLinkResolutionKind.fromString(json['kind'] as String?),
      errorCode: _nonEmpty(json['error_code'] as String?),
      errorMessage: _nonEmpty(json['error_message'] as String?),
      remote: _nonEmpty(json['remote'] as String?),
      nativePath: json['native_path'] as String?,
      item: rawItem is Map<String, dynamic>
          ? SharedItem.fromJson(rawItem)
          : null,
      resourceKey: _nonEmpty(json['resource_key'] as String?),
    );
  }

  static String? _nonEmpty(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  final CloudLinkProvider provider;
  final CloudLinkResolutionKind kind;
  final String? errorCode;
  final String? errorMessage;
  final String? remote;
  final String? nativePath;
  final SharedItem? item;
  final String? resourceKey;

  bool get isSuccess => kind != CloudLinkResolutionKind.error;
}
