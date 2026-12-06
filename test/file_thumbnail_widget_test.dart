import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/app_localizations.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/thumbnail_service.dart';
import 'package:unifycloud/src/ui/screens/settings/sections/storage_settings_section.dart';
import 'package:unifycloud/src/ui/screens/settings/settings_section.dart';
import 'package:unifycloud/src/ui/widgets/file_thumbnail.dart';
import 'package:unifycloud/src/ui/widgets/file_type_icon.dart';

final Uint8List _validPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7+8b8AAAAASUVORK5CYII=',
);

class _MemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }
}

class _StubRcloneService implements RcloneService {
  int calls = 0;

  @override
  Future<ThumbnailFetchResult> getThumbnail({
    required String remote,
    required String filePath,
    String? fileId,
    int maxSize = 256,
    bool allowRangeFallback = true,
  }) async {
    calls++;
    return ThumbnailFetchResult(
      bytes: _validPng,
      mimeType: 'image/png',
      source: 'drive',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('uc_thumb_widget_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('FileThumbnail renders loaded PDF preview with badge and falls back when Off',
      (tester) async {
    final stubRclone = _StubRcloneService();
    final opener = FileOpenerService(
      rcloneService: stubRclone,
      getTempDir: () async => tempDir,
    );
    final thumbService = ThumbnailService(
      rcloneService: stubRclone,
      fileOpenerService: opener,
      getCacheBaseDir: () async => tempDir,
      isMeteredNetworkOverride: () async => false,
    );
    final storage = _MemorySecureStorage();

    final container = ProviderContainer(
      overrides: [
        settingsStorageProvider.overrideWithValue(storage),
        settingsProvider.overrideWith(
          () => SettingsNotifier(const AppSettings()),
        ),
        thumbnailServiceProvider.overrideWithValue(thumbService),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 140,
              height: 120,
              child: FileThumbnail(
                remote: 'gdrive',
                remoteType: 'drive',
                style: FileThumbnailStyle.grid,
                item: CloudItem(
                  name: 'contract.pdf',
                  path: 'Docs/contract.pdf',
                  isDir: false,
                  size: 204800,
                  id: 'pdf_1',
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    expect(stubRclone.calls, 1);

    // Toggle thumbnails OFF -> immediately switches back to FileTypeIcon.
    await container
        .read(settingsProvider.notifier)
        .setThumbnailMode(ThumbnailMode.off);
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNothing);
    expect(find.byType(FileTypeIcon), findsOneWidget);
  });

  testWidgets('StorageSettingsSection updates ThumbnailMode and indexes search entry',
      (tester) async {
    final stubRclone = _StubRcloneService();
    final opener = FileOpenerService(
      rcloneService: stubRclone,
      getTempDir: () async => tempDir,
    );
    final thumbService = ThumbnailService(
      rcloneService: stubRclone,
      fileOpenerService: opener,
      getCacheBaseDir: () async => tempDir,
    );
    final storage = _MemorySecureStorage();

    final container = ProviderContainer(
      overrides: [
        settingsStorageProvider.overrideWithValue(storage),
        settingsProvider.overrideWith(
          () => SettingsNotifier(const AppSettings()),
        ),
        fileOpenerServiceProvider.overrideWithValue(opener),
        thumbnailServiceProvider.overrideWithValue(thumbService),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: Scaffold(
            body: SingleChildScrollView(
              child: StorageSettingsSection(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dropdown = find.byKey(const ValueKey('settings_thumbnails_dropdown'));
    expect(dropdown, findsOneWidget);
    expect(
      container.read(settingsProvider).thumbnailMode,
      ThumbnailMode.wifiAndLocal,
    );

    // Switch to Off via dropdown.
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off').last);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).thumbnailMode, ThumbnailMode.off);

    // Verify Settings search index includes file_thumbnails under storage.
    final l10n = lookupAppLocalizations(const Locale('en'));
    final entries = buildSettingsSearchEntries(l10n, isDesktopOverride: true);
    final thumbEntry =
        entries.where((e) => e.id == 'file_thumbnails').firstOrNull;
    expect(thumbEntry, isNotNull);
    expect(thumbEntry!.section, SettingsSection.storage);
    expect(thumbEntry.keywords, contains('miniature'));
  });
}
