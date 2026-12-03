import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Riverpod provider for [DesktopAutostartService].
final desktopAutostartServiceProvider =
    Provider<DesktopAutostartService>((ref) {
  return DesktopAutostartService();
});

/// Service managing FreeDesktop (XDG Autostart) on Linux desktop systems.
class DesktopAutostartService {
  DesktopAutostartService({
    this.customAutostartDirPath,
    this.customExecutablePath,
  });

  final String? customAutostartDirPath;
  final String? customExecutablePath;

  /// Whether autostart configuration is supported on current platform.
  bool get isSupported {
    if (kIsWeb) return false;
    return Platform.isLinux;
  }

  /// Path to XDG autostart directory (`$XDG_CONFIG_HOME/autostart` or `~/.config/autostart`).
  String get autostartDirectoryPath {
    final custom = customAutostartDirPath;
    if (custom != null) return custom;
    final xdgConfig = Platform.environment['XDG_CONFIG_HOME']?.trim() ?? '';
    if (xdgConfig.isNotEmpty) {
      return p.join(xdgConfig, 'autostart');
    }
    final home = Platform.environment['HOME']?.trim() ?? '';
    if (home.isEmpty) {
      throw StateError('Neither XDG_CONFIG_HOME nor HOME is set');
    }
    return p.join(home, '.config', 'autostart');
  }

  /// Path to the .desktop entry file in autostart directory.
  File get desktopEntryFile {
    return File(
      p.join(autostartDirectoryPath, 'dev.leonardobani.unifycloud.desktop'),
    );
  }

  String get executablePath {
    final custom = customExecutablePath;
    if (custom != null) return custom;
    return Platform.resolvedExecutable;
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

  /// Checks if the autostart .desktop file is present.
  Future<bool> isAutostartEnabled() async {
    if (!isSupported) return false;
    try {
      return await desktopEntryFile.exists();
    } catch (e) {
      debugPrint('[DesktopAutostartService] Error checking autostart: $e');
      return false;
    }
  }

  /// Enables or disables autostart on system boot/login.
  Future<bool> setAutostartEnabled(bool enabled) async {
    if (!isSupported) return false;

    try {
      final file = desktopEntryFile;
      if (enabled) {
        final escapedExec = escapeDesktopExecArg(executablePath);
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
Icon=dev.leonardobani.unifycloud
Terminal=false
Categories=Utility;Network;FileManager;
StartupNotify=false
X-GNOME-Autostart-enabled=true
''';
        await file.writeAsString(content);
        return true;
      } else {
        if (await file.exists()) {
          await file.delete();
        }
        return true;
      }
    } catch (e) {
      debugPrint('[DesktopAutostartService] Error setting autostart: $e');
      return false;
    }
  }
}
