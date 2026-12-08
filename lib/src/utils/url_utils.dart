import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Utility methods for safely launching web URLs across desktop and mobile platforms.
class UrlUtils {
  static const Duration _processTimeout = Duration(seconds: 5);
  static const MethodChannel _deepLinksChannel =
      MethodChannel('dev.leonardobani.unifycloud/deep_links');

  static bool _containsControlChars(String s) =>
      s.contains('\r') || s.contains('\n') || s.contains('\x00');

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

  /// Safely attempts to open a URL in the default system browser.
  /// On Linux, prioritizes Freedesktop D-Bus portal calls (`busctl` / `gdbus`) to bypass
  /// `gtk_show_uri_on_window`, preventing "Gdk-WARNING: Server is missing xdg_foreign support"
  /// and ensuring URLs open seamlessly on Wayland, Flatpak, Distrobox, and COSMIC desktop environments.
  static Future<bool> openWebUrl(Uri url) async {
    if (!isValidWebUrl(url)) {
      return false;
    }
    final urlStr = url.toString();

    // 1. On Linux, prioritize native D-Bus Portal and command-line launchers
    if (Platform.isLinux) {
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
    } else if (Platform.isMacOS) {
      if (await _runWithTimeout('open', [urlStr])) return true;
    }

    // 1.5 On Android, launch explicitly in an external browser / non-UnifyCloud app so
    //     "Open in Browser / Web App" never loops back into UnifyCloud even if the user
    //     assigned UnifyCloud as default handler for Drive/OneDrive URLs.
    if (Platform.isAndroid) {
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
    if (Platform.isWindows) {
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
}
