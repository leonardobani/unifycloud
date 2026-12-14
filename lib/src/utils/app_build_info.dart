import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Resolves the current build / distribution method shown next to the app
/// version in Settings -> About (for example `2.1.0 (flatpak)` or `2.1.0 (v8a)`).
class AppBuildInfo {
  AppBuildInfo._();

  static const String _definedBuildMethod =
      String.fromEnvironment('UC_BUILD_METHOD');

  /// Returns a concise build method tag such as `flatpak`, `v8a`, `v7a`,
  /// `x86_64`, `appimage`, `snap`, `linux-x64`, `windows-x64`, `macos-arm64`,
  /// `ios`, or `web`.
  ///
  /// Priority:
  /// 1. Compile-time `--dart-define=UC_BUILD_METHOD=<tag>` (when non-empty).
  /// 2. Runtime container/ABI detection via environment variables,
  ///    `/.flatpak-info`, and `Abi.current()`.
  static String detectBuildMethod({
    String? overrideDefinedMethod,
    bool? isWebOverride,
    Map<String, String>? environmentOverride,
    bool Function(String path)? fileExistsOverride,
    Abi? abiOverride,
  }) {
    final defined = (overrideDefinedMethod ?? _definedBuildMethod).trim();
    if (defined.isNotEmpty) {
      return defined;
    }

    final isWeb = isWebOverride ?? kIsWeb;
    if (isWeb) {
      return 'web';
    }

    final abi = abiOverride ?? Abi.current();
    final env = environmentOverride ?? Platform.environment;
    final fileExists = fileExistsOverride ?? (path) => File(path).existsSync();

    // Linux packaging channels (Flatpak, AppImage, Snap, or native ABI)
    if (_isLinuxAbi(abi)) {
      final flatpakId = env['FLATPAK_ID'];
      if ((flatpakId != null && flatpakId.trim().isNotEmpty) ||
          fileExists('/.flatpak-info')) {
        return 'flatpak';
      }
      final appImage = env['APPIMAGE'];
      if (appImage != null && appImage.trim().isNotEmpty) {
        return 'appimage';
      }
      final snap = env['SNAP'];
      if (snap != null && snap.trim().isNotEmpty) {
        return 'snap';
      }
      return switch (abi) {
        Abi.linuxArm64 => 'linux-arm64',
        Abi.linuxArm => 'linux-arm',
        Abi.linuxIA32 => 'linux-x86',
        _ => 'linux-x64',
      };
    }

    // Android ABIs
    switch (abi) {
      case Abi.androidArm64:
        return 'v8a';
      case Abi.androidArm:
        return 'v7a';
      case Abi.androidX64:
        return 'x86_64';
      case Abi.androidIA32:
        return 'x86';
      case Abi.windowsX64:
        return 'windows-x64';
      case Abi.windowsArm64:
        return 'windows-arm64';
      case Abi.windowsIA32:
        return 'windows-x86';
      case Abi.macosArm64:
        return 'macos-arm64';
      case Abi.macosX64:
        return 'macos-x64';
      case Abi.iosArm64:
      case Abi.iosX64:
        return 'ios';
      default:
        return abi.toString();
    }
  }

  static bool _isLinuxAbi(Abi abi) =>
      abi == Abi.linuxX64 ||
      abi == Abi.linuxArm64 ||
      abi == Abi.linuxArm ||
      abi == Abi.linuxIA32 ||
      abi == Abi.linuxRiscv64 ||
      abi == Abi.linuxRiscv32;

  /// Appends `(<buildMethod>)` to [baseVersionLabel], e.g. `App Version: 2.1.0 (flatpak)`.
  static String formatVersionWithBuildMethod(
    String baseVersionLabel, {
    String? buildMethod,
  }) {
    final method = (buildMethod ?? detectBuildMethod()).trim();
    if (method.isEmpty) return baseVersionLabel;
    return '$baseVersionLabel ($method)';
  }
}
