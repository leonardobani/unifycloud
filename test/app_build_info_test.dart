import 'dart:ffi';

import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/utils/app_build_info.dart';

void main() {
  group('AppBuildInfo.detectBuildMethod', () {
    test('prefers explicit compile-time UC_BUILD_METHOD override when set', () {
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: 'playstore',
          abiOverride: Abi.androidArm64,
        ),
        'playstore',
      );
      expect(
        AppBuildInfo.formatVersionWithBuildMethod(
          'App Version: 2.1.0',
          buildMethod: 'flatpak',
        ),
        'App Version: 2.1.0 (flatpak)',
      );
    });

    test('detects Linux Flatpak via FLATPAK_ID or /.flatpak-info, AppImage, Snap, and native ABI', () {
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.linuxX64,
          environmentOverride: {'FLATPAK_ID': 'dev.leonardobani.unifycloud'},
          fileExistsOverride: (_) => false,
        ),
        'flatpak',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.linuxX64,
          environmentOverride: const {},
          fileExistsOverride: (p) => p == '/.flatpak-info',
        ),
        'flatpak',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.linuxX64,
          environmentOverride: {'APPIMAGE': '/tmp/UnifyCloud.AppImage'},
          fileExistsOverride: (_) => false,
        ),
        'appimage',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.linuxX64,
          environmentOverride: {'SNAP': '/snap/unifycloud/current'},
          fileExistsOverride: (_) => false,
        ),
        'snap',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.linuxX64,
          environmentOverride: const {},
          fileExistsOverride: (_) => false,
        ),
        'linux-x64',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.linuxArm64,
          environmentOverride: const {},
          fileExistsOverride: (_) => false,
        ),
        'linux-arm64',
      );
    });

    test('detects Android ABIs (v8a, v7a, x86_64, x86) and desktop/mobile fallbacks', () {
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.androidArm64,
          environmentOverride: const {},
          fileExistsOverride: (_) => false,
        ),
        'v8a',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.androidArm,
          environmentOverride: const {},
          fileExistsOverride: (_) => false,
        ),
        'v7a',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.androidX64,
          environmentOverride: const {},
          fileExistsOverride: (_) => false,
        ),
        'x86_64',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.windowsX64,
          environmentOverride: const {},
          fileExistsOverride: (_) => false,
        ),
        'windows-x64',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.macosArm64,
          environmentOverride: const {},
          fileExistsOverride: (_) => false,
        ),
        'macos-arm64',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: false,
          abiOverride: Abi.iosArm64,
          environmentOverride: const {},
          fileExistsOverride: (_) => false,
        ),
        'ios',
      );
      expect(
        AppBuildInfo.detectBuildMethod(
          overrideDefinedMethod: '',
          isWebOverride: true,
        ),
        'web',
      );
    });
  });
}
