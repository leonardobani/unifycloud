import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Utility methods for safely launching web and mailto URLs across desktop and mobile platforms.
class UrlUtils {
  static const Duration _processTimeout = Duration(seconds: 5);
  static const MethodChannel _deepLinksChannel =
      MethodChannel('dev.leonardobani.unifycloud/deep_links');

  static bool _containsControlChars(String s) =>
      s.contains('\r') || s.contains('\n') || s.contains('\x00');

  static bool _isValidEmailAddress(String raw) {
    if (raw.isEmpty || _containsControlChars(raw)) return false;
    if (RegExp(r'\s').hasMatch(raw)) return false;
    final atIndex = raw.indexOf('@');
    if (atIndex <= 0 || atIndex != raw.lastIndexOf('@')) return false;
    final local = raw.substring(0, atIndex);
    final domain = raw.substring(atIndex + 1);
    if (local.isEmpty || domain.length < 3) return false;
    if (domain.startsWith('.') ||
        domain.endsWith('.') ||
        domain.contains('..') ||
        !domain.contains('.')) {
      return false;
    }
    return !RegExp(r'[<>",;:()\[\]\\]').hasMatch(raw);
  }

  /// Returns true only for safe HTTP/HTTPS web URLs with a valid host/authority
  /// and no ASCII control characters (raw or percent-encoded in path/query/fragment).
  static bool isValidWebUrl(Uri url) {
    final scheme = url.scheme.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') ||
        !url.hasAuthority ||
        url.host.isEmpty) {
      return false;
    }
    if (_containsControlChars(url.toString()) ||
        _containsControlChars(url.host) ||
        _containsControlChars(url.userInfo)) {
      return false;
    }
    try {
      if (url.pathSegments.any(_containsControlChars)) return false;
      for (final entry in url.queryParametersAll.entries) {
        if (_containsControlChars(entry.key) ||
            entry.value.any(_containsControlChars)) {
          return false;
        }
      }
      if (url.fragment.isNotEmpty &&
          _containsControlChars(Uri.decodeComponent(url.fragment))) {
        return false;
      }
    } catch (_) {
      return false;
    }
    return true;
  }

  /// Returns true only for safe HTTPS web URLs with a valid host/authority.
  static bool isValidHttpsUrl(Uri url) {
    return isValidWebUrl(url) && url.scheme.toLowerCase() == 'https';
  }

  /// Builds an RFC 6068 compliant `mailto:` URI using percent-encoding (`%20` for
  /// spaces, `%0A` for newlines) so desktop and mobile email clients do not render
  /// literal `+` characters in the subject or body.
  static Uri buildMailtoUri({
    required String to,
    String? subject,
    String? body,
  }) {
    final recipient = to.trim();
    final cleanSubject = subject
        ?.replaceAll(RegExp(r'[\r\n\x00]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final cleanBody = body?.replaceAll('\x00', '').trim();

    final queryParts = <String>[
      if (cleanSubject != null && cleanSubject.isNotEmpty)
        'subject=${Uri.encodeComponent(cleanSubject)}',
      if (cleanBody != null && cleanBody.isNotEmpty)
        'body=${Uri.encodeComponent(cleanBody)}',
    ];

    return Uri(
      scheme: 'mailto',
      path: recipient,
      query: queryParts.isEmpty ? null : queryParts.join('&'),
    );
  }

  /// Returns true only for safe `mailto:` URIs with a valid recipient email
  /// address and no header-injection control characters.
  static bool isValidMailtoUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'mailto' || uri.hasAuthority) {
      return false;
    }
    if (_containsControlChars(uri.toString())) {
      return false;
    }
    if (!_isValidEmailAddress(uri.path)) {
      return false;
    }
    try {
      if (uri.query.isNotEmpty) {
        for (final pair in uri.query.split('&')) {
          if (pair.isEmpty) continue;
          final eq = pair.indexOf('=');
          final rawKey = eq >= 0 ? pair.substring(0, eq) : pair;
          final rawVal = eq >= 0 ? pair.substring(eq + 1) : '';
          final key = Uri.decodeComponent(rawKey);
          final val = Uri.decodeComponent(rawVal);
          if (key.isEmpty || _containsControlChars(key)) {
            return false;
          }
          if (key.toLowerCase() == 'body') {
            if (val.contains('\x00')) return false;
          } else {
            if (_containsControlChars(val)) return false;
          }
        }
      }
      if (uri.fragment.isNotEmpty &&
          _containsControlChars(Uri.decodeComponent(uri.fragment))) {
        return false;
      }
    } catch (_) {
      return false;
    }
    return true;
  }

  /// Safely encodes [value] as a GVariant single-quoted string literal for `gdbus`.
  static String _escapeGVariantString(String value) {
    final escaped = value
        .replaceAll(r'\', r'\\')
        .replaceAll("'", r"\'");
    return "'$escaped'";
  }

  static Future<bool> _runWithTimeout(
    String executable,
    List<String> arguments,
  ) async {
    try {
      final res = await Process.run(executable, arguments)
          .timeout(_processTimeout);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _launchExternalUri(
    Uri url, {
    required bool tryAndroidExternalBrowser,
  }) async {
    final urlStr = url.toString();

    // 1. On Linux, prioritize native D-Bus Portal and command-line launchers
    if (!kIsWeb && Platform.isLinux) {
      // Direct Freedesktop D-Bus Portal via busctl (typed argv, immune to GVariant quoting)
      if (await _runWithTimeout('busctl', [
        '--user',
        'call',
        'org.freedesktop.portal.Desktop',
        '/org/freedesktop/portal/desktop',
        'org.freedesktop.portal.OpenURI',
        'OpenURI',
        'ssa{sv}',
        '',
        urlStr,
        '0',
      ])) {
        return true;
      }

      // Direct Freedesktop D-Bus Portal via gdbus (with properly escaped GVariant string)
      if (await _runWithTimeout('gdbus', [
        'call',
        '--session',
        '--dest',
        'org.freedesktop.portal.Desktop',
        '--object-path',
        '/org/freedesktop/portal/desktop',
        '--method',
        'org.freedesktop.portal.OpenURI.OpenURI',
        "''",
        _escapeGVariantString(urlStr),
        '{}',
      ])) {
        return true;
      }

      // Try gio open
      if (await _runWithTimeout('gio', ['open', urlStr])) return true;

      // Try /usr/bin/gio directly
      if (await _runWithTimeout('/usr/bin/gio', ['open', urlStr])) return true;

      // Try /usr/bin/xdg-open (bypassing any wrapper scripts in /usr/local/bin)
      if (await _runWithTimeout('/usr/bin/xdg-open', [urlStr])) return true;

      // Try xdg-open in PATH
      if (await _runWithTimeout('xdg-open', [urlStr])) return true;

      // flatpak-spawn (for sandboxed desktop environments)
      if (await _runWithTimeout('flatpak-spawn', [
        '--host',
        'xdg-open',
        urlStr,
      ])) {
        return true;
      }
    } else if (!kIsWeb && Platform.isMacOS) {
      if (await _runWithTimeout('open', [urlStr])) return true;
    }

    // 1.5 On Android, launch web URLs explicitly in an external browser / non-UnifyCloud app so
    //     "Open in Browser / Web App" never loops back into UnifyCloud even if the user
    //     assigned UnifyCloud as default handler for Drive/OneDrive URLs.
    if (tryAndroidExternalBrowser && !kIsWeb && Platform.isAndroid) {
      try {
        final opened = await _deepLinksChannel
            .invokeMethod<bool>('openInExternalBrowser', urlStr);
        if (opened == true) return true;
      } catch (_) {}
    }

    // 2. Standard url_launcher across mobile (Android, iOS), Windows (Win32 ShellExecuteW),
    //    and Linux/macOS fallback. Running launchUrl before explorer.exe on Windows avoids
    //    duplicate browser tabs because explorer.exe often returns exit code 1 on success.
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {}

    try {
      if (await launchUrl(url)) {
        return true;
      }
    } catch (_) {}

    // 3. Windows last-resort fallback if url_launcher did not succeed (detached)
    if (!kIsWeb && Platform.isWindows) {
      try {
        await Process.start(
          'explorer.exe',
          [urlStr],
          mode: ProcessStartMode.detached,
        );
        return true;
      } catch (_) {}
    }

    return false;
  }

  /// Safely attempts to open a URL in the default system browser.
  /// On Linux, prioritizes Freedesktop D-Bus portal calls (`busctl` / `gdbus`) to bypass
  /// `gtk_show_uri_on_window`, preventing "Gdk-WARNING: Server is missing xdg_foreign support"
  /// and ensuring URLs open seamlessly on Wayland, Flatpak, Distrobox, and COSMIC desktop environments.
  static Future<bool> openWebUrl(Uri url) async {
    if (!isValidWebUrl(url)) {
      return false;
    }
    return _launchExternalUri(url, tryAndroidExternalBrowser: true);
  }

  /// Safely attempts to open a `mailto:` URI in the default system email client.
  static Future<bool> openMailtoUri(Uri uri) async {
    if (!isValidMailtoUri(uri)) {
      return false;
    }
    return _launchExternalUri(uri, tryAndroidExternalBrowser: false);
  }
}
