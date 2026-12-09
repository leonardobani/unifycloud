import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/quick_peek_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/shared_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/quick_peek_loader.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/thumbnail_service.dart';
import 'package:unifycloud/src/ui/screens/photo_quick_peek_screen.dart';
import 'package:unifycloud/src/ui/screens/settings/sections/files_settings_section.dart';
import 'package:unifycloud/src/ui/widgets/resolved_link_sheet.dart';

/// Valid 1x1 red PNG image bytes that Flutter's image codec decodes natively.
final Uint8List _valid1x1Png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakeQuickPeekRcloneService extends Fake implements RcloneService {
  final List<({String remote, String filePath, int maxSize})> thumbnailCalls =
      [];
  final List<({String srcRemote, String srcPath, String dstPath})>
      transferCalls = [];
  final List<({String remote, String filePath})> deleteCalls = [];
  int _jobCounter = 0;
  bool returnThumbnailBytes = true;
  String thumbnailSource = 'drive';

  @override
  Future<ThumbnailFetchResult> getThumbnail({
    required String remote,
    required String filePath,
    String? fileId,
    int maxSize = 256,
    bool allowRangeFallback = true,
  }) async {
    thumbnailCalls.add((remote: remote, filePath: filePath, maxSize: maxSize));
    if (!returnThumbnailBytes) {
      return const ThumbnailFetchResult();
    }
    return ThumbnailFetchResult(
      bytes: _valid1x1Png,
      mimeType: 'image/png',
      source: thumbnailSource,
    );
  }

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    transferCalls.add((
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstPath: dstPath,
    ));
    final outFile = File(dstPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(_valid1x1Png);
    return TransferJob(
      id: 'job_${++_jobCounter}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      status: TransferStatus.completed,
    );
  }

  @override
  Future<TransferJob> startSharedTransfer(SharedTransferRequest request) async {
    final srcPath = request.itemPath ?? request.itemName;
    transferCalls.add((
      srcRemote: request.remote,
      srcPath: srcPath,
      dstPath: request.dstPath,
    ));
    final outFile = File(request.dstPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(_valid1x1Png);
    return TransferJob(
      id: 'shared_job_${++_jobCounter}',
      srcRemote: request.remote,
      srcPath: srcPath,
      dstRemote: request.dstRemote,
      dstPath: request.dstPath,
      status: TransferStatus.completed,
    );
  }

  @override
  Future<TransferJob?> getTransferProgress(String jobId) async {
    return TransferJob(
      id: jobId,
      srcRemote: 'gdrive',
      srcPath: 'photo.png',
      dstRemote: '',
      dstPath: '',
      status: TransferStatus.completed,
    );
  }

  @override
  Future<bool> cancelTransfer(String jobId) async => true;

  @override
  Future<List<TransferJob>> getAllTransfers() async => const [];

  @override
  Future<void> deleteFile({
    required String remote,
    required String filePath,
  }) async {
    deleteCalls.add((remote: remote, filePath: filePath));
  }

  @override
  Future<String> createPublicLink({
    required String remote,
    required String filePath,
    bool unlink = false,
  }) async {
    return 'https://example.com/share/$filePath';
  }
}

class _FakeAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _FakeAccountsNotifier(this._initial);
  final CloudAccountsState _initial;

  @override
  CloudAccountsState build() => _initial;

  @override
  Future<void> loadRemotes() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMountsNotifier extends Notifier<DeviceMountsState>
    implements DeviceMountsNotifier {
  @override
  DeviceMountsState build() => const DeviceMountsState();

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyTransferNotifier extends TransferNotifier {
  final List<({String srcRemote, String srcPath})> downloadedFiles = [];
  final List<SharedItem> downloadedShared = [];

  @override
  Future<TransferJob> downloadFile({
    required String srcRemote,
    required String srcPath,
    String? customTargetDir,
    String? fileId,
    String? remoteDriveId,
    String? mimeType,
    String? webUrl,
  }) async {
    downloadedFiles.add((srcRemote: srcRemote, srcPath: srcPath));
    return TransferJob(
      id: 'dl_normal_1',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: '',
      dstPath: '/Downloads/${p.basename(srcPath)}',
      status: TransferStatus.running,
    );
  }

  @override
  Future<TransferJob> downloadSharedItem(
    SharedItem item, {
    String? customTargetDir,
  }) async {
    downloadedShared.add(item);
    return TransferJob(
      id: 'dl_shared_1',
      srcRemote: item.remote,
      srcPath: item.effectiveStoragePath,
      dstRemote: '',
      dstPath: '/Downloads/${item.effectiveDownloadName}',
      status: TransferStatus.running,
    );
  }
}

class _TestApp extends StatelessWidget {
  const _TestApp({
    required this.child,
    this.overrides = const [],
  });

  final Widget child;
  final List<Override> overrides;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );
  }
}

/// Pumps both real OS I/O (file/image codecs) and FakeAsync widget frames
/// until no [CircularProgressIndicator] remains or [maxSteps] elapses.
Future<void> _pumpWithRealIo(WidgetTester tester, {int maxSteps = 20}) async {
  for (var i = 0; i < maxSteps; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty && i >= 2) {
      break;
    }
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('quick_peek_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('QuickPeek settings & eligibility', () {
    test('AppSettings defaults and JSON round-trip for QuickPeek preferences', () {
      const defaults = AppSettings();
      expect(defaults.photoQuickPeekEnabled, isTrue);
      expect(defaults.quickPeekQualityMode, QuickPeekQualityMode.original);

      final modified = defaults.copyWith(
        photoQuickPeekEnabled: false,
        quickPeekQualityMode: QuickPeekQualityMode.hdPreview,
      );
      final roundTripped = AppSettings.fromJson(modified.toJson());
      expect(roundTripped.photoQuickPeekEnabled, isFalse);
      expect(roundTripped.quickPeekQualityMode, QuickPeekQualityMode.hdPreview);
      expect(roundTripped, equals(modified));
    });

    test('isQuickPeekSupported & isQuickPeekSupportedShared classify formats safely', () {
      const jpg = CloudItem(name: 'holiday.jpg', path: 'holiday.jpg', isDir: false, size: 1024);
      const webp = CloudItem(name: 'meme.WEBP', path: 'meme.WEBP', isDir: false, size: 500);
      const heic = CloudItem(name: 'iphone.heic', path: 'iphone.heic', isDir: false, size: 4096);
      const pdf = CloudItem(name: 'doc.pdf', path: 'doc.pdf', isDir: false, size: 2048);
      const svg = CloudItem(name: 'logo.svg', path: 'logo.svg', isDir: false, size: 512);
      const folder = CloudItem(name: 'Photos', path: 'Photos', isDir: true, size: 0);

      expect(FileOpenerService.isQuickPeekSupported(jpg, remoteType: 'drive'), isTrue);
      expect(FileOpenerService.isQuickPeekSupported(jpg, remoteType: 'crypt'), isTrue);
      expect(FileOpenerService.isQuickPeekSupported(webp, remoteType: 'local'), isTrue);

      // Cloud HEIC is viewable via server-side JPEG preview only on supported clouds
      expect(FileOpenerService.isQuickPeekSupported(heic, remoteType: 'drive'), isTrue);
      expect(FileOpenerService.isQuickPeekSupported(heic, remoteType: 'onedrive'), isTrue);
      expect(FileOpenerService.isQuickPeekSupported(heic, remoteType: 'dropbox'), isTrue);
      expect(FileOpenerService.isQuickPeekSupported(heic, remoteType: 'local'), isFalse);
      expect(FileOpenerService.isQuickPeekSupported(heic, remoteType: 'crypt'), isFalse);
      expect(FileOpenerService.isQuickPeekSupported(heic, remoteType: 's3'), isFalse);

      expect(FileOpenerService.isQuickPeekSupported(pdf, remoteType: 'drive'), isFalse);
      expect(FileOpenerService.isQuickPeekSupported(svg, remoteType: 'drive'), isFalse);
      expect(FileOpenerService.isQuickPeekSupported(folder, remoteType: 'drive'), isFalse);

      const sharedPhoto = SharedItem(
        remote: 'gdrive',
        remoteType: 'drive',
        id: 'file_1',
        name: 'team.png',
        path: 'team.png',
        isDir: false,
        size: 1200,
      );
      const sharedUnmountedDropbox = SharedItem(
        remote: 'dbx',
        remoteType: 'dropbox',
        id: 'id_2',
        name: 'link_only.jpg',
        path: '',
        isDir: false,
        size: 1200,
      );
      expect(FileOpenerService.isQuickPeekSupportedShared(sharedPhoto), isTrue);
      expect(
        FileOpenerService.isQuickPeekSupportedShared(sharedUnmountedDropbox),
        isFalse,
      );
    });
  });

  group('FileOpenerService.fetchPreviewFile & QuickPeekLoader', () {
    test('fetchPreviewFile reuses cache for regular clouds and isolates Crypt vaults in 0700 temp', () async {
      final rclone = _FakeQuickPeekRcloneService();
      final cacheDir = Directory(p.join(tempDir.path, 'cache'))..createSync();
      final vaultDir = Directory(p.join(tempDir.path, 'vault'))..createSync();

      final container = ProviderContainer(
        overrides: [
          cloudAccountsProvider.overrideWith(
            () => _FakeAccountsNotifier(
              const CloudAccountsState(
                remotes: [
                  CloudRemote(name: 'gdrive', type: 'drive'),
                  CloudRemote(name: 'secret_vault', type: 'crypt'),
                ],
              ),
            ),
          ),
          deviceMountsProvider.overrideWith(_FakeMountsNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      final opener = FileOpenerService(
        rcloneService: rclone,
        ref: container.read(Provider<Ref>((ref) => ref)),
        getTempDir: () async => cacheDir,
        getVaultTempDir: () async => vaultDir,
        openFile: (_) async => OpenResult(),
      );

      final cloudPhoto = CloudItem(
        name: 'beach.png',
        path: 'Trips/beach.png',
        isDir: false,
        size: _valid1x1Png.length,
      );

      // First fetch downloads once into regular cache.
      final first = await opener.fetchPreviewFile(
        item: cloudPhoto,
        remote: 'gdrive',
      );
      expect(first, isNotNull);
      expect(first!.existsSync(), isTrue);
      expect(p.isWithin(cacheDir.path, first.path), isTrue);
      expect(rclone.transferCalls.length, 1);

      // Second fetch reuses cached file with 0 additional transfers.
      final second = await opener.fetchPreviewFile(
        item: cloudPhoto,
        remote: 'gdrive',
      );
      expect(second?.path, first.path);
      expect(rclone.transferCalls.length, 1);

      // Crypt vault photo decrypts strictly into vaultDir, never regular cache.
      final vaultPhoto = CloudItem(
        name: 'passport.png',
        path: 'Docs/passport.png',
        isDir: false,
        size: _valid1x1Png.length,
      );
      final vaultFile = await opener.fetchPreviewFile(
        item: vaultPhoto,
        remote: 'secret_vault',
      );
      expect(vaultFile, isNotNull);
      expect(vaultFile!.existsSync(), isTrue);
      expect(p.isWithin(vaultDir.path, vaultFile.path), isTrue);
      expect(p.isWithin(cacheDir.path, vaultFile.path), isFalse);

      await opener.clearVaultPreviews();
      expect(vaultFile.existsSync(), isFalse);
    });

    test('QuickPeekLoader respects original vs hdPreview quality modes, HEIC server preview, and Crypt vault cleanup', () async {
      final rclone = _FakeQuickPeekRcloneService();
      final cacheDir = Directory(p.join(tempDir.path, 'cache2'))..createSync();
      final vaultDir = Directory(p.join(tempDir.path, 'vault2'))..createSync();

      final container = ProviderContainer(
        overrides: [
          cloudAccountsProvider.overrideWith(
            () => _FakeAccountsNotifier(
              const CloudAccountsState(
                remotes: [
                  CloudRemote(name: 'gdrive', type: 'drive'),
                  CloudRemote(name: 'vault', type: 'crypt'),
                ],
              ),
            ),
          ),
          deviceMountsProvider.overrideWith(_FakeMountsNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      final ref = container.read(Provider<Ref>((ref) => ref));
      final opener = FileOpenerService(
        rcloneService: rclone,
        ref: ref,
        getTempDir: () async => cacheDir,
        getVaultTempDir: () async => vaultDir,
        openFile: (_) async => OpenResult(),
      );
      final thumbService = ThumbnailService(
        rcloneService: rclone,
        fileOpenerService: opener,
        ref: ref,
        getCacheBaseDir: () async => cacheDir,
        isMeteredNetworkOverride: () async => false,
      );
      addTearDown(thumbService.dispose);

      final bigPhoto = PhotoQuickPeekEntry.fromCloudItem(
        item: const CloudItem(
          name: 'dslr.jpg',
          path: 'Photos/dslr.jpg',
          isDir: false,
          size: 8 * 1024 * 1024, // 8 MB
          id: 'id_dslr',
        ),
        remote: 'gdrive',
        remoteType: 'drive',
      );

      // 1. Data Saver (hdPreview) mode loads 1600 px server preview first, then upgrades on demand.
      final hdLoader = QuickPeekLoader(
        rcloneService: rclone,
        fileOpenerService: opener,
        thumbnailService: thumbService,
        qualityMode: QuickPeekQualityMode.hdPreview,
      );
      final hdResult = await hdLoader.loadEntry(bigPhoto);
      expect(hdResult?.stage, PhotoQuickPeekStage.hdPreview);
      expect(hdResult?.canUpgradeToOriginal, isTrue);
      expect(rclone.thumbnailCalls.last.maxSize, 1600);
      expect(rclone.transferCalls, isEmpty);

      final upgraded = await hdLoader.loadEntry(bigPhoto, forceOriginal: true);
      expect(upgraded?.stage, PhotoQuickPeekStage.fullOriginal);
      expect(rclone.transferCalls.length, 1);
      await hdLoader.dispose();
      expect(hdLoader.hdCacheEntryCount, 0);

      // 2. Original mode (default) loads full original immediately for JPG, and 1600 px JPEG for cloud HEIC.
      rclone.thumbnailCalls.clear();
      rclone.transferCalls.clear();
      final origLoader = QuickPeekLoader(
        rcloneService: rclone,
        fileOpenerService: opener,
        thumbnailService: thumbService,
        qualityMode: QuickPeekQualityMode.original,
      );
      final freshJpg = PhotoQuickPeekEntry.fromCloudItem(
        item: const CloudItem(
          name: 'fresh.jpg',
          path: 'Photos/fresh.jpg',
          isDir: false,
          size: 5 * 1024 * 1024,
        ),
        remote: 'gdrive',
        remoteType: 'drive',
      );
      final origResult = await origLoader.loadEntry(freshJpg);
      expect(origResult?.stage, PhotoQuickPeekStage.fullOriginal);
      expect(rclone.transferCalls.length, 1);
      expect(rclone.thumbnailCalls, isEmpty);

      final heicEntry = PhotoQuickPeekEntry.fromCloudItem(
        item: const CloudItem(
          name: 'shot.heic',
          path: 'Photos/shot.heic',
          isDir: false,
          size: 4 * 1024 * 1024,
          id: 'id_heic',
        ),
        remote: 'gdrive',
        remoteType: 'drive',
      );
      final heicResult = await origLoader.loadEntry(heicEntry);
      expect(heicResult?.stage, PhotoQuickPeekStage.hdPreview);
      expect(heicResult?.canUpgradeToOriginal, isFalse);
      expect(rclone.thumbnailCalls.last.maxSize, 1600);

      // 3. Crypt vault photo skips remote thumbnail API and wipes vault previews on dispose.
      rclone.thumbnailCalls.clear();
      final vaultEntry = PhotoQuickPeekEntry.fromCloudItem(
        item: CloudItem(
          name: 'private.png',
          path: 'private.png',
          isDir: false,
          size: _valid1x1Png.length,
        ),
        remote: 'vault',
        remoteType: 'crypt',
      );
      final vaultRes = await origLoader.loadEntry(vaultEntry);
      expect(vaultRes?.stage, PhotoQuickPeekStage.fullOriginal);
      expect(rclone.thumbnailCalls, isEmpty);
      expect(vaultRes!.localFile!.existsSync(), isTrue);

      await origLoader.dispose();
      expect(vaultRes.localFile!.existsSync(), isFalse);
    });
  });

  group('PhotoQuickPeekScreen widget & UI flows', () {
    Future<({
      _FakeQuickPeekRcloneService rclone,
      _SpyTransferNotifier transferNotifier,
      List<Override> overrides,
      File localPhoto1,
      File localPhoto2,
      File localPhoto3,
    })> buildWidgetHarness({
      AppSettings initialSettings = const AppSettings(),
    }) async {
      final rclone = _FakeQuickPeekRcloneService();
      final cacheDir = Directory(p.join(tempDir.path, 'ui_cache'))..createSync();
      final vaultDir = Directory(p.join(tempDir.path, 'ui_vault'))..createSync();
      final p1 = File(p.join(tempDir.path, 'img_1.png'))..writeAsBytesSync(_valid1x1Png);
      final p2 = File(p.join(tempDir.path, 'img_2.png'))..writeAsBytesSync(_valid1x1Png);
      final p3 = File(p.join(tempDir.path, 'img_3.png'))..writeAsBytesSync(_valid1x1Png);

      final transferNotifier = _SpyTransferNotifier();
      final overrides = <Override>[
        rcloneServiceProvider.overrideWithValue(rclone),
        settingsProvider.overrideWith(() => SettingsNotifier(initialSettings)),
        favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
        transferProvider.overrideWith(() => transferNotifier),
        cloudAccountsProvider.overrideWith(
          () => _FakeAccountsNotifier(
            const CloudAccountsState(
              remotes: [
                CloudRemote(name: 'MyDrive', type: 'drive'),
                CloudRemote(name: 'MyVault', type: 'crypt'),
              ],
            ),
          ),
        ),
        deviceMountsProvider.overrideWith(_FakeMountsNotifier.new),
        fileOpenerServiceProvider.overrideWith((ref) {
          return FileOpenerService(
            rcloneService: rclone,
            ref: ref,
            getTempDir: () async => cacheDir,
            getVaultTempDir: () async => vaultDir,
            openFile: (_) async => OpenResult(),
          );
        }),
        thumbnailServiceProvider.overrideWith((ref) {
          return ThumbnailService(
            rcloneService: rclone,
            fileOpenerService: ref.watch(fileOpenerServiceProvider),
            ref: ref,
            getCacheBaseDir: () async => cacheDir,
            isMeteredNetworkOverride: () async => true, // avoid bg prefetch noise in widget tests
          );
        }),
      ];

      return (
        rclone: rclone,
        transferNotifier: transferNotifier,
        overrides: overrides,
        localPhoto1: p1,
        localPhoto2: p2,
        localPhoto3: p3,
      );
    }

    testWidgets('multi-photo folder carousel supports filmstrip jump, keyboard nav, rotate, info, pin, download, and delete', (tester) async {
      final h = await buildWidgetHarness();
      final deletedNames = <String>[];

      final entries = [
        PhotoQuickPeekEntry.fromCloudItem(
          item: CloudItem(
            name: 'photo_1.png',
            path: 'Album/photo_1.png',
            isDir: false,
            size: _valid1x1Png.length,
            mimeType: 'image/png',
          ),
          remote: 'MyDrive',
          remoteType: 'drive',
          displaySourceName: 'MyDrive',
        ),
        PhotoQuickPeekEntry.fromCloudItem(
          item: CloudItem(
            name: 'photo_2.png',
            path: 'Album/photo_2.png',
            isDir: false,
            size: _valid1x1Png.length,
            mimeType: 'image/png',
          ),
          remote: 'MyDrive',
          remoteType: 'drive',
          displaySourceName: 'MyDrive',
        ),
        PhotoQuickPeekEntry.fromCloudItem(
          item: CloudItem(
            name: 'photo_3.png',
            path: 'Album/photo_3.png',
            isDir: false,
            size: _valid1x1Png.length,
            mimeType: 'image/png',
          ),
          remote: 'MyDrive',
          remoteType: 'drive',
          displaySourceName: 'MyDrive',
        ),
      ];

      await tester.pumpWidget(
        _TestApp(
          overrides: h.overrides,
          child: PhotoQuickPeekScreen(
            entries: entries,
            onDeleteEntry: (e) async => deletedNames.add(e.item.name),
          ),
        ),
      );
      await _pumpWithRealIo(tester);
      await tester.pumpAndSettle();

      expect(find.text('photo_1.png'), findsOneWidget);
      expect(find.text('1 / 3 • MyDrive'), findsOneWidget);
      expect(find.byKey(const ValueKey('quick_peek_filmstrip')), findsOneWidget);

      // Jump via bottom filmstrip to item 2 (index 2 -> photo_3.png)
      await tester.tap(find.byKey(const ValueKey('quick_peek_filmstrip_item_2')));
      await _pumpWithRealIo(tester);
      await tester.pumpAndSettle();
      expect(find.text('photo_3.png'), findsOneWidget);
      expect(find.text('3 / 3 • MyDrive'), findsOneWidget);

      // Navigate left via desktop ArrowLeft key -> photo_2.png
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await _pumpWithRealIo(tester);
      await tester.pumpAndSettle();
      expect(find.text('photo_2.png'), findsOneWidget);
      expect(find.text('2 / 3 • MyDrive'), findsOneWidget);

      // Rotate 90°
      await tester.tap(find.byKey(const ValueKey('quick_peek_rotate_button')));
      await tester.pumpAndSettle();
      final rotated = tester.widget<AnimatedRotation>(find.byType(AnimatedRotation).first);
      expect(rotated.turns, closeTo(0.25, 0.001));

      // Open Info bottom sheet
      await tester.tap(find.byKey(const ValueKey('quick_peek_info_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick_peek_info_sheet')), findsOneWidget);
      expect(find.text('Album/photo_2.png'), findsOneWidget);
      // Close bottom sheet
      Navigator.of(tester.element(find.byKey(const ValueKey('quick_peek_info_sheet')))).pop();
      await tester.pumpAndSettle();

      // Pin & Download
      await tester.tap(find.byKey(const ValueKey('quick_peek_pin_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_peek_download_button')));
      await tester.pumpAndSettle();
      expect(h.transferNotifier.downloadedFiles.length, 1);
      expect(h.transferNotifier.downloadedFiles.first.srcPath, 'Album/photo_2.png');

      // Delete photo_2.png -> confirms and advances cleanly to remaining 2 photos
      await tester.tap(find.byKey(const ValueKey('quick_peek_delete_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_peek_confirm_delete_button')));
      await _pumpWithRealIo(tester);
      await tester.pumpAndSettle();
      expect(deletedNames, ['photo_2.png']);
      expect(find.text('photo_3.png'), findsOneWidget);
      expect(find.text('2 / 2 • MyDrive'), findsOneWidget);
    });

    testWidgets('single-photo QuickPeek hides filmstrip and exposes Open containing folder', (tester) async {
      final h = await buildWidgetHarness();
      var openedContainingFolder = false;

      final entry = PhotoQuickPeekEntry.fromCloudItem(
        item: CloudItem(
          name: 'found_in_search.png',
          path: 'Deep/Nested/found_in_search.png',
          isDir: false,
          size: _valid1x1Png.length,
        ),
        remote: 'MyDrive',
        remoteType: 'drive',
        displaySourceName: 'MyDrive',
      );

      await tester.pumpWidget(
        _TestApp(
          overrides: h.overrides,
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                PhotoQuickPeekScreen.open(
                  ctx,
                  entries: [entry],
                  onOpenContainingFolder: () => openedContainingFolder = true,
                );
              },
              child: const Text('Launch'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Launch'));
      await _pumpWithRealIo(tester);
      await tester.pumpAndSettle();

      expect(find.text('found_in_search.png'), findsOneWidget);
      expect(find.byKey(const ValueKey('quick_peek_filmstrip')), findsNothing);
      expect(find.text('MyDrive'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('quick_peek_overflow_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open containing folder'));
      await tester.pumpAndSettle();
      expect(openedContainingFolder, isTrue);
    });

    testWidgets('Shared with Me photo hides Delete, shows Copy to My Cloud, and supports HD preview upgrade pill', (tester) async {
      final h = await buildWidgetHarness(
        initialSettings: const AppSettings(
          quickPeekQualityMode: QuickPeekQualityMode.hdPreview,
        ),
      );

      const sharedPhoto = SharedItem(
        remote: 'MyDrive',
        remoteType: 'drive',
        id: 'shared_img_1',
        name: 'shared_sunset.jpg',
        path: 'shared_sunset.jpg',
        isDir: false,
        size: 6 * 1024 * 1024, // > 1.5 MB -> loads HD preview first in Data Saver mode
        sharedBy: 'Alice',
        webUrl: 'https://drive.google.com/file/d/shared_img_1/view',
      );

      await tester.pumpWidget(
        _TestApp(
          overrides: h.overrides,
          child: PhotoQuickPeekScreen(
            entries: [PhotoQuickPeekEntry.fromSharedItem(sharedItem: sharedPhoto)],
          ),
        ),
      );
      await _pumpWithRealIo(tester);
      await tester.pumpAndSettle();

      // Read-only Shared safety guards
      expect(find.byKey(const ValueKey('quick_peek_delete_button')), findsNothing);
      expect(find.byKey(const ValueKey('quick_peek_copy_to_cloud_button')), findsOneWidget);
      expect(find.byKey(const ValueKey('quick_peek_download_button')), findsOneWidget);
      expect(find.byKey(const ValueKey('quick_peek_pin_button')), findsOneWidget);

      // HD Preview pill visible -> tapping upgrades to full original
      expect(find.byKey(const ValueKey('quick_peek_quality_pill')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick_peek_quality_pill')));
      await _pumpWithRealIo(tester);
      await tester.pumpAndSettle();
      expect(h.rclone.transferCalls.length, 1);
      expect(find.byKey(const ValueKey('quick_peek_quality_pill')), findsNothing);
    });

    testWidgets('Crypt E2E vault hides Share Link button and Local disk hides Download & Share', (tester) async {
      final h = await buildWidgetHarness();

      final vaultEntry = PhotoQuickPeekEntry.fromCloudItem(
        item: CloudItem(
          name: 'secret.png',
          path: 'secret.png',
          isDir: false,
          size: _valid1x1Png.length,
        ),
        remote: 'MyVault',
        remoteType: 'crypt',
      );
      await tester.pumpWidget(
        _TestApp(
          overrides: h.overrides,
          child: PhotoQuickPeekScreen(
            key: const ValueKey('vault_viewer'),
            entries: [vaultEntry],
          ),
        ),
      );
      await _pumpWithRealIo(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('quick_peek_share_button')), findsNothing);
      expect(find.byKey(const ValueKey('quick_peek_delete_button')), findsOneWidget);

      final localEntry = PhotoQuickPeekEntry.fromCloudItem(
        item: CloudItem(
          name: 'local_pic.png',
          path: h.localPhoto1.path,
          isDir: false,
          size: _valid1x1Png.length,
        ),
        remote: 'local',
        remoteType: 'local',
        isLocal: true,
      );
      await tester.pumpWidget(
        _TestApp(
          overrides: h.overrides,
          child: PhotoQuickPeekScreen(
            key: const ValueKey('local_viewer'),
            entries: [localEntry],
          ),
        ),
      );
      await _pumpWithRealIo(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('quick_peek_download_button')), findsNothing);
      expect(find.byKey(const ValueKey('quick_peek_share_button')), findsNothing);
      expect(find.byKey(const ValueKey('quick_peek_open_with_button')), findsOneWidget);
    });

    testWidgets('FilesSettingsSection toggles photo QuickPeek and quality dropdown', (tester) async {
      final h = await buildWidgetHarness();
      late WidgetRef capturedRef;

      await tester.pumpWidget(
        _TestApp(
          overrides: h.overrides,
          child: Scaffold(
            body: SingleChildScrollView(
              child: Consumer(
                builder: (ctx, ref, _) {
                  capturedRef = ref;
                  return const FilesSettingsSection();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('settings_quick_peek_chip_photos')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_quick_peek_chip_videos')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_quick_peek_chip_pdfs')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_quick_peek_quality_dropdown')),
        findsOneWidget,
      );
      expect(capturedRef.read(settingsProvider).photoQuickPeekEnabled, isTrue);
      expect(
        capturedRef.read(settingsProvider).quickPeekQualityMode,
        QuickPeekQualityMode.original,
      );

      // Switch quality to Fast HD preview
      final qualityDropdown = find.byKey(
        const ValueKey('settings_quick_peek_quality_dropdown'),
      );
      await tester.ensureVisible(qualityDropdown);
      await tester.pumpAndSettle();
      await tester.tap(qualityDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fast HD preview (Data Saver)').last);
      await tester.pumpAndSettle();
      expect(
        capturedRef.read(settingsProvider).quickPeekQualityMode,
        QuickPeekQualityMode.hdPreview,
      );

      // Disable Photos QuickPeek -> hides quality dropdown cleanly
      final photosChip = find.byKey(
        const ValueKey('settings_quick_peek_chip_photos'),
      );
      await tester.ensureVisible(photosChip);
      await tester.pumpAndSettle();
      await tester.tap(photosChip);
      await tester.pumpAndSettle();
      expect(capturedRef.read(settingsProvider).photoQuickPeekEnabled, isFalse);
      expect(
        find.byKey(const ValueKey('settings_quick_peek_quality_dropdown')),
        findsNothing,
      );
    });

    testWidgets('ResolvedLinkSheet displays 1-tap QuickPeek button for photos and omits it for PDFs', (tester) async {
      final h = await buildWidgetHarness();

      const photoLink = SharedItem(
        remote: 'MyDrive',
        remoteType: 'drive',
        id: 'photo_link_1',
        name: 'vacation.jpg',
        path: 'vacation.jpg',
        isDir: false,
        size: 1024,
      );
      const zipLink = SharedItem(
        remote: 'MyDrive',
        remoteType: 'drive',
        id: 'zip_link_1',
        name: 'archive.zip',
        path: 'archive.zip',
        isDir: false,
        size: 1024,
      );

      await tester.pumpWidget(
        _TestApp(
          overrides: h.overrides,
          child: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: Column(
                children: [
                  ElevatedButton(
                    onPressed: () =>
                        ResolvedLinkSheet.show(ctx, ref, item: photoLink),
                    child: const Text('ShowPhoto'),
                  ),
                  ElevatedButton(
                    onPressed: () =>
                        ResolvedLinkSheet.show(ctx, ref, item: zipLink),
                    child: const Text('ShowZip'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('ShowPhoto'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('resolved_link_quick_peek')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const ValueKey('resolved_link_quick_peek')))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('ShowZip'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('resolved_link_quick_peek')), findsNothing);
      expect(find.byKey(const ValueKey('resolved_link_open_local')), findsOneWidget);
    });
  });
}
