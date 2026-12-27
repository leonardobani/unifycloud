import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Target desktop OS classification used by [DesktopAutostartService].
enum DesktopAutostartPlatform {
  linux,
  windows,
  macos,
  unsupported,
}

/// Result returned by the Linux XDG Background Portal (`org.freedesktop.portal.Background`).
class PortalAutostartResult {
  const PortalAutostartResult({
    required this.supported,
    required this.ok,
    required this.autostart,
    this.background = false,
    this.error,
  });

  final bool supported;
  final bool ok;
  final bool autostart;
  final bool background;
  final String? error;
}

typedef PortalAutostartHandler = Future<PortalAutostartResult> Function({
  required bool autostart,
  required List<String> commandline,
  required String reason,
});

typedef AutostartProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

/// Riverpod provider for [DesktopAutostartService].
final desktopAutostartServiceProvider =
    Provider<DesktopAutostartService>((ref) {
  return DesktopAutostartService();
});

/// Cross-platform desktop autostart service:
/// - **Linux (Flatpak)**: XDG Desktop Background Portal (`org.freedesktop.portal.Background`)
///   over native GDBus MethodChannel, plus host `~/.config/autostart/` verification.
/// - **Linux (Native / AppImage)**: FreeDesktop XDG Autostart `.desktop` entry
///   (resolving `APPIMAGE` when running as an AppImage).
/// - **Windows**: Per-user Registry `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`
///   matching `packaging/windows/unifycloud.iss`.
/// - **macOS**: Per-user `~/Library/LaunchAgents/dev.leonardobani.unifycloud.plist`.
class DesktopAutostartService {
  DesktopAutostartService({
    this.customAutostartDirPath,
    this.customExecutablePath,
    this.environmentOverride,
    this.platformOverride,
    this.flatpakOverride,
    this.portalRequestHandler,
    this.processRunner,
  });

  static const String appId = 'dev.leonardobani.unifycloud';
  static const String legacyDesktopFileName =
      'io.gitlab.leorise25.unifycloud.desktop';
  static const String desktopFileName = '$appId.desktop';
  static const String macOsPlistFileName = '$appId.plist';
  static const String windowsRunRegistryKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const String windowsRunValueName = 'UnifyCloud';
  static const MethodChannel _portalChannel =
      MethodChannel('dev.leonardobani.unifycloud/desktop_autostart');

  final String? customAutostartDirPath;
  final String? customExecutablePath;
  final Map<String, String>? environmentOverride;
  final DesktopAutostartPlatform? platformOverride;
  final bool? flatpakOverride;
  final PortalAutostartHandler? portalRequestHandler;
  final AutostartProcessRunner? processRunner;

  Map<String, String> get _env => environmentOverride ?? Platform.environment;

  bool get _hasTestOverrides =>
      customAutostartDirPath != null ||
      platformOverride != null ||
      flatpakOverride != null ||
      portalRequestHandler != null ||
      processRunner != null;

  DesktopAutostartPlatform get platform {
    if (platformOverride != null) return platformOverride!;
    if (kIsWeb) return DesktopAutostartPlatform.unsupported;
    if (Platform.isLinux) return DesktopAutostartPlatform.linux;
    if (Platform.isWindows) return DesktopAutostartPlatform.windows;
    if (Platform.isMacOS) return DesktopAutostartPlatform.macos;
    return DesktopAutostartPlatform.unsupported;
  }

  /// Whether the app is currently running inside a Linux Flatpak sandbox.
  bool get isFlatpak {
    if (flatpakOverride != null) return flatpakOverride!;
    if (platform != DesktopAutostartPlatform.linux) return false;
    final flatpakId = _env['FLATPAK_ID']?.trim() ?? '';
    if (flatpakId.isNotEmpty) return true;
    try {
      return File('/.flatpak-info').existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Whether autostart configuration is supported on the current desktop OS.
  ///
  /// Guards against `FLUTTER_TEST` when no test overrides are supplied so running
  /// automated tests can never pollute the developer's real `~/.config/autostart/`.
  bool get isSupported {
    if (kIsWeb) return false;
    if (_env.containsKey('FLUTTER_TEST') && !_hasTestOverrides) {
      return false;
    }
    return platform != DesktopAutostartPlatform.unsupported;
  }

  /// Whether the host OS autostart status can be inspected directly on disk/registry.
  ///
  /// Returns `false` inside a Flatpak when the user revoked `--filesystem=home`
  /// via Flatseal so persisted app state is preserved instead of flipped off.
  bool get canVerifyAutostartStatus {
    if (!isSupported) return false;
    if (platform == DesktopAutostartPlatform.linux &&
        isFlatpak &&
        customAutostartDirPath == null) {
      final home = _env['HOME']?.trim() ?? '';
      if (home.isEmpty) return false;
      try {
        return Directory(p.join(home, '.config')).existsSync();
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  /// Path to the XDG autostart directory on Linux or LaunchAgents directory on macOS.
  ///
  /// Inside a Flatpak sandbox, `XDG_CONFIG_HOME` is redirected to `~/.var/app/.../config`,
  /// which the host session does not read at login; therefore Flatpak resolves the
  /// host `$HOME/.config/autostart` directory directly.
  String get autostartDirectoryPath {
    final custom = customAutostartDirPath;
    if (custom != null) return custom;

    if (platform == DesktopAutostartPlatform.macos) {
      final home = _env['HOME']?.trim() ?? '';
      if (home.isEmpty) {
        throw StateError('HOME is not set');
      }
      return p.join(home, 'Library', 'LaunchAgents');
    }

    if (!isFlatpak) {
      final xdgConfig = _env['XDG_CONFIG_HOME']?.trim() ?? '';
      if (xdgConfig.isNotEmpty) {
        return p.join(xdgConfig, 'autostart');
      }
    }

    final home = _env['HOME']?.trim() ?? '';
    if (home.isEmpty) {
      throw StateError('Neither XDG_CONFIG_HOME nor HOME is set');
    }
    return p.join(home, '.config', 'autostart');
  }

  /// Path to the `.desktop` entry file on Linux.
  File get desktopEntryFile {
    return File(p.join(autostartDirectoryPath, desktopFileName));
  }

  /// Path to the LaunchAgent `.plist` file on macOS.
  File get macOsLaunchAgentFile {
    return File(p.join(autostartDirectoryPath, macOsPlistFileName));
  }

  /// Resolves the persistent executable path (handling Linux AppImages and the
  /// split-process tray supervisor binary across Linux, Windows, and macOS).
  String get executablePath {
    final custom = customExecutablePath;
    if (custom != null) return custom;
    if (platform == DesktopAutostartPlatform.linux) {
      final appImage = _env['APPIMAGE']?.trim() ?? '';
      if (appImage.isNotEmpty) {
        return appImage;
      }
    }
    if (platform != DesktopAutostartPlatform.unsupported) {
      final supervisorBin = _env['UNIFYCLOUD_SUPERVISOR_BIN']?.trim() ?? '';
      if (supervisorBin.isNotEmpty) {
        return supervisorBin;
      }
      final resolved = Platform.resolvedExecutable;
      final base = p.basename(resolved);
      final targetSibling =
          platform == DesktopAutostartPlatform.windows &&
                  base.toLowerCase() == 'unifycloud-ui.exe'
              ? 'unifycloud.exe'
              : (base == 'unifycloud-ui' ? 'unifycloud' : null);
      if (targetSibling != null) {
        final sibling = p.join(p.dirname(resolved), targetSibling);
        try {
          if (File(sibling).existsSync()) {
            return sibling;
          }
        } catch (_) {}
      }
      return resolved;
    }
    return Platform.resolvedExecutable;
  }

  /// Returns true when [path] points to the Flutter test harness binary.
  static bool isTestHarnessExecutable(String path) {
    final base = p.basename(path.trim()).toLowerCase();
    return base == 'flutter_tester' || base == 'flutter_tester.exe';
  }

  /// Escapes an executable path for a double-quoted argument in a Freedesktop
  /// `.desktop` `Exec=` key (per the Desktop Entry Specification).
  static String escapeDesktopExecArg(String raw) {
    if (raw.contains('\n') || raw.contains('\r') || raw.contains('\x00')) {
      throw ArgumentError('Executable path contains invalid control characters');
    }
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final ch = raw[i];
      switch (ch) {
        case r'\':
          // Double-escape backslashes per Desktop Entry Spec string + Exec rules
          buf.write(r'\\\\');
        case '"':
          buf.write(r'\"');
        case '`':
          buf.write(r'\`');
        case r'$':
          buf.write(r'\$');
        case '%':
          buf.write('%%');
        default:
          buf.write(ch);
      }
    }
    return buf.toString();
  }

  /// Escapes a string for XML text content inside a macOS `.plist`.
  static String escapeXml(String raw) {
    return raw
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  /// Extracts the unescaped first command token from a `.desktop` `Exec=` value.
  static String? extractExecBinary(String execLine) {
    final trimmed = execLine.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('"')) {
      final buf = StringBuffer();
      var escaped = false;
      for (var i = 1; i < trimmed.length; i++) {
        final ch = trimmed[i];
        if (escaped) {
          buf.write(ch);
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          return buf.toString();
        } else {
          buf.write(ch);
        }
      }
      return buf.isEmpty ? null : buf.toString();
    }
    final spaceIdx = trimmed.indexOf(RegExp(r'\s'));
    return spaceIdx == -1 ? trimmed : trimmed.substring(0, spaceIdx);
  }

  /// Validates whether a Freedesktop `.desktop` file actually enables UnifyCloud autostart.
  ///
  /// Rejects entries with `Hidden=true`, `X-GNOME-Autostart-enabled=false`,
  /// missing `Exec=`, or `Exec=` pointing to `flutter_tester`.
  static bool parseDesktopEntryEnabled(
    String content, {
    bool isFlatpakEntry = false,
    bool verifyBinaryExists = false,
  }) {
    String? execValue;
    var hidden = false;
    var gnomeEnabled = true;

    for (final rawLine in content.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('[')) {
        continue;
      }
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      final key = line.substring(0, eq).trim();
      final val = line.substring(eq + 1).trim();

      if (key == 'Hidden') {
        hidden = val.toLowerCase() == 'true';
      } else if (key == 'X-GNOME-Autostart-enabled') {
        gnomeEnabled = val.toLowerCase() != 'false';
      } else if (key == 'Exec') {
        execValue = val;
      }
    }

    if (hidden || !gnomeEnabled || execValue == null || execValue.isEmpty) {
      return false;
    }

    final binary = extractExecBinary(execValue);
    if (binary == null || binary.isEmpty || isTestHarnessExecutable(binary)) {
      return false;
    }

    if (isFlatpakEntry) {
      // Flatpak portal entries run `flatpak run ... dev.leonardobani.unifycloud ...`
      return execValue.contains('flatpak') && execValue.contains(appId);
    }

    // Reject sandbox-only `/app/...` paths written by pre-portal Flatpak builds
    // if inspected outside Flatpak.
    if (binary.startsWith('/app/')) {
      return false;
    }

    if (verifyBinaryExists && binary.startsWith('/')) {
      try {
        if (!File(binary).existsSync()) {
          return false;
        }
      } catch (_) {}
    }

    return true;
  }

  /// Checks actual OS autostart status, returning `null` when status cannot be
  /// reliably read (e.g., Flatpak where `--filesystem=home` was revoked via Flatseal).
  Future<bool?> checkAutostartStatus() async {
    if (!isSupported) return false;

    try {
      switch (platform) {
        case DesktopAutostartPlatform.linux:
          return await _checkLinuxAutostartStatus();
        case DesktopAutostartPlatform.windows:
          return await _checkWindowsAutostartStatus();
        case DesktopAutostartPlatform.macos:
          return await _checkMacOsAutostartStatus();
        case DesktopAutostartPlatform.unsupported:
          return false;
      }
    } catch (e) {
      debugPrint('[DesktopAutostartService] Error checking autostart: $e');
      return null;
    }
  }

  /// Checks whether autostart is currently enabled on the host OS.
  Future<bool> isAutostartEnabled() async {
    return (await checkAutostartStatus()) ?? false;
  }

  Future<bool?> _checkLinuxAutostartStatus() async {
    final file = desktopEntryFile;
    if (isFlatpak && customAutostartDirPath == null) {
      // If the user removed `--filesystem=home` via Flatseal, we cannot inspect
      // `~/.config/autostart` directly; return null so persisted state is kept.
      final home = _env['HOME']?.trim() ?? '';
      if (home.isEmpty || !Directory(p.join(home, '.config')).existsSync()) {
        return null;
      }
    }

    if (!await file.exists()) {
      return false;
    }

    final content = await file.readAsString();
    return parseDesktopEntryEnabled(
      content,
      isFlatpakEntry: isFlatpak,
      verifyBinaryExists:
          !isFlatpak && customAutostartDirPath == null && customExecutablePath == null,
    );
  }

  Future<bool> _checkWindowsAutostartStatus() async {
    final run = processRunner ?? Process.run;
    final res = await run('reg', [
      'query',
      windowsRunRegistryKey,
      '/v',
      windowsRunValueName,
    ]);
    if (res.exitCode != 0) return false;
    final stdoutStr = res.stdout.toString();
    if (!stdoutStr.contains(windowsRunValueName)) return false;
    if (stdoutStr.toLowerCase().contains('flutter_tester')) return false;
    return true;
  }

  Future<bool> _checkMacOsAutostartStatus() async {
    final file = macOsLaunchAgentFile;
    if (!await file.exists()) return false;
    final content = await file.readAsString();
    if (content.contains('flutter_tester')) return false;
    if (RegExp(r'<key>\s*Disabled\s*</key>\s*<true\s*/>').hasMatch(content)) {
      return false;
    }
    return RegExp(r'<key>\s*RunAtLoad\s*</key>\s*<true\s*/>').hasMatch(content);
  }

  /// Enables or disables automatic launch at OS login.
  ///
  /// Returns `true` only when the OS/portal confirmed the change succeeded.
  Future<bool> setAutostartEnabled(bool enabled) async {
    if (!isSupported) return false;

    try {
      switch (platform) {
        case DesktopAutostartPlatform.linux:
          if (isFlatpak) {
            return await _setFlatpakAutostartEnabled(enabled);
          }
          return await _setNativeLinuxAutostartEnabled(enabled);
        case DesktopAutostartPlatform.windows:
          return await _setWindowsAutostartEnabled(enabled);
        case DesktopAutostartPlatform.macos:
          return await _setMacOsAutostartEnabled(enabled);
        case DesktopAutostartPlatform.unsupported:
          return false;
      }
    } catch (e) {
      debugPrint('[DesktopAutostartService] Error setting autostart: $e');
      return false;
    }
  }

  Future<PortalAutostartResult> _invokeBackgroundPortal({
    required bool autostart,
    required List<String> commandline,
    required String reason,
  }) async {
    final customHandler = portalRequestHandler;
    if (customHandler != null) {
      return customHandler(
        autostart: autostart,
        commandline: commandline,
        reason: reason,
      );
    }

    final raw = await _portalChannel.invokeMapMethod<String, dynamic>(
      'requestBackground',
      <String, dynamic>{
        'autostart': autostart,
        'background': autostart,
        'commandline': commandline,
        'reason': reason,
      },
    );
    if (raw == null) {
      return const PortalAutostartResult(
        supported: false,
        ok: false,
        autostart: false,
        error: 'empty portal reply',
      );
    }
    return PortalAutostartResult(
      supported: raw['supported'] == true,
      ok: raw['ok'] == true,
      autostart: raw['autostart'] == true,
      background: raw['background'] == true,
      error: raw['error']?.toString(),
    );
  }

  Future<bool> _setFlatpakAutostartEnabled(bool enabled) async {
    final result = await _invokeBackgroundPortal(
      autostart: enabled,
      commandline: const ['unifycloud', '--background'],
      reason: 'Start UnifyCloud in the background at login for automatic sync',
    );
    if (!result.ok || result.autostart != enabled) {
      debugPrint(
        '[DesktopAutostartService] Background portal rejected autostart=$enabled '
        '(supported=${result.supported}, ok=${result.ok}, '
        'autostart=${result.autostart}, error=${result.error})',
      );
      return false;
    }

    // Clean up any stale sandbox-internal or legacy autostart `.desktop` files
    // created by pre-portal builds.
    await _cleanupLegacyLinuxAutostartFiles(includeSandboxConfig: true);
    return true;
  }

  Future<bool> _setNativeLinuxAutostartEnabled(bool enabled) async {
    final file = desktopEntryFile;
    if (enabled) {
      final exec = executablePath;
      if (customExecutablePath == null && isTestHarnessExecutable(exec)) {
        debugPrint(
          '[DesktopAutostartService] Refusing to register test harness executable: $exec',
        );
        return false;
      }

      final escapedExec = escapeDesktopExecArg(exec);
      final dir = file.parent;
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final content = '''[Desktop Entry]
Type=Application
Version=1.0
Name=UnifyCloud
GenericName=Cloud Storage Client
Comment=Unified multi-cloud storage and synchronization client
Exec="$escapedExec" --background
Icon=$appId
Terminal=false
Categories=Utility;Network;FileManager;
StartupNotify=false
X-GNOME-Autostart-enabled=true
''';
      await file.writeAsString(content);
      await _cleanupLegacyLinuxAutostartFiles();
      return true;
    } else {
      if (await file.exists()) {
        await file.delete();
      }
      await _cleanupLegacyLinuxAutostartFiles();
      return true;
    }
  }

  Future<void> _cleanupLegacyLinuxAutostartFiles({
    bool includeSandboxConfig = false,
  }) async {
    try {
      final legacyFile =
          File(p.join(autostartDirectoryPath, legacyDesktopFileName));
      if (await legacyFile.exists()) {
        await legacyFile.delete();
      }
    } catch (_) {}

    if (includeSandboxConfig) {
      try {
        final xdgConfig = _env['XDG_CONFIG_HOME']?.trim() ?? '';
        if (xdgConfig.isNotEmpty) {
          for (final name in [desktopFileName, legacyDesktopFileName]) {
            final stale = File(p.join(xdgConfig, 'autostart', name));
            if (stale.path != desktopEntryFile.path && await stale.exists()) {
              await stale.delete();
            }
          }
        }
      } catch (_) {}
    }
  }

  Future<bool> _setWindowsAutostartEnabled(bool enabled) async {
    final run = processRunner ?? Process.run;
    if (enabled) {
      final exec = executablePath;
      if (customExecutablePath == null && isTestHarnessExecutable(exec)) {
        return false;
      }
      if (exec.contains('\r') ||
          exec.contains('\n') ||
          exec.contains('\x00') ||
          exec.contains('"')) {
        throw ArgumentError('Executable path contains invalid characters');
      }
      final cmdValue = '"$exec" --background';
      final res = await run('reg', [
        'add',
        windowsRunRegistryKey,
        '/v',
        windowsRunValueName,
        '/t',
        'REG_SZ',
        '/d',
        cmdValue,
        '/f',
      ]);
      return res.exitCode == 0;
    } else {
      final exists = await _checkWindowsAutostartStatus();
      if (!exists) return true;
      final res = await run('reg', [
        'delete',
        windowsRunRegistryKey,
        '/v',
        windowsRunValueName,
        '/f',
      ]);
      return res.exitCode == 0;
    }
  }

  Future<bool> _setMacOsAutostartEnabled(bool enabled) async {
    final file = macOsLaunchAgentFile;
    if (enabled) {
      final exec = executablePath;
      if (customExecutablePath == null && isTestHarnessExecutable(exec)) {
        return false;
      }
      final dir = file.parent;
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final escapedExec = escapeXml(exec);
      final plist = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$appId</string>
  <key>ProgramArguments</key>
  <array>
    <string>$escapedExec</string>
    <string>--background</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
</dict>
</plist>
''';
      await file.writeAsString(plist);
      return true;
    } else {
      if (await file.exists()) {
        await file.delete();
      }
      return true;
    }
  }
}
