import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/thumbnail_service.dart';

// Valid 1x1 PNG bytes for deterministic image payloads in tests.
final Uint8List _samplePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7+8b8AAAAASUVORK5CYII=',
);

class _FakeRcloneService implements RcloneService {
  _FakeRcloneService({this.handler});

  final Future<ThumbnailFetchResult> Function(
    String remote,
    String filePath,
    String? fileId,
    int maxSize,
    bool allowRangeFallback,
  )? handler;

  int getThumbnailCalls = 0;

  @override
  Future<ThumbnailFetchResult> getThumbnail({
    required String remote,
    required String filePath,
    String? fileId,
    int maxSize = 256,
    bool allowRangeFallback = true,
  }) async {
    getThumbnailCalls++;
    if (handler != null) {
      return handler!(remote, filePath, fileId, maxSize, allowRangeFallback);
    }
    return ThumbnailFetchResult(
      bytes: _samplePngBytes,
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
    tempDir = await Directory.systemTemp.createTemp('uc_thumb_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('AppSettings ThumbnailMode serialization', () {
    test('defaults to wifiAndLocal and round-trips through JSON', () {
      const defaults = AppSettings();
      expect(defaults.thumbnailMode, ThumbnailMode.wifiAndLocal);

      for (final mode in ThumbnailMode.values) {
        final updated = defaults.copyWith(thumbnailMode: mode);
        final decoded = AppSettings.fromJson(updated.toJson());
        expect(decoded.thumbnailMode, mode);
        expect(decoded, updated);
        expect(decoded.hashCode, updated.hashCode);
      }
    });

    test('falls back safely to wifiAndLocal for unknown JSON value', () {
      final decoded = AppSettings.fromJson(const {'thumbnail_mode': 'invalid'});
      expect(decoded.thumbnailMode, ThumbnailMode.wifiAndLocal);
    });
  });

  group('ThumbnailService classification & provider gating', () {
    test('classifies photos, PDFs, Office docs, videos, and unsupported files',
        () {
      expect(
        ThumbnailService.classifyFile(
          const CloudItem(
            name: 'vacation.JPG',
            path: 'vacation.JPG',
            isDir: false,
            size: 100,
          ),
        ),
        ThumbnailFileKind.image,
      );
      expect(
        ThumbnailService.classifyFile(
          const CloudItem(
            name: 'report.pdf',
            path: 'report.pdf',
            isDir: false,
            size: 100,
          ),
        ),
        ThumbnailFileKind.pdf,
      );
      expect(
        ThumbnailService.classifyFile(
          const CloudItem(
            name: 'slides.pptx',
            path: 'slides.pptx',
            isDir: false,
            size: 100,
          ),
        ),
        ThumbnailFileKind.officeDoc,
      );
      expect(
        ThumbnailService.classifyFile(
          const CloudItem(
            name: 'clip.mp4',
            path: 'clip.mp4',
            isDir: false,
            size: 100,
          ),
        ),
        ThumbnailFileKind.video,
      );
      expect(
        ThumbnailService.classifyFile(
          const CloudItem(
            name: 'archive.zip',
            path: 'archive.zip',
            isDir: false,
            size: 100,
          ),
        ),
        ThumbnailFileKind.unsupported,
      );
      expect(
        ThumbnailService.classifyFile(
          const CloudItem(
            name: 'Photos',
            path: 'Photos',
            isDir: true,
            size: 0,
          ),
        ),
        ThumbnailFileKind.unsupported,
      );
    });

    test('pre-filters remote capabilities and always blocks Crypt vaults', () {
      const largePng = CloudItem(
        name: 'big.png',
        path: 'big.png',
        isDir: false,
        size: 5 * 1024 * 1024,
      );
      const smallPng = CloudItem(
        name: 'icon.png',
        path: 'icon.png',
        isDir: false,
        size: 32 * 1024,
      );
      const largeJpg = CloudItem(
        name: 'photo.jpg',
        path: 'photo.jpg',
        isDir: false,
        size: 4 * 1024 * 1024,
      );
      const pdf = CloudItem(
        name: 'manual.pdf',
        path: 'manual.pdf',
        isDir: false,
        size: 2 * 1024 * 1024,
      );

      // Crypt is ALWAYS blocked.
      expect(
        ThumbnailService.canFetchRemoteThumbnail(
          remoteType: 'crypt',
          item: largeJpg,
          kind: ThumbnailFileKind.image,
        ),
        isFalse,
      );

      // Drive & OneDrive support images & PDFs server-side.
      expect(
        ThumbnailService.canFetchRemoteThumbnail(
          remoteType: 'drive',
          item: pdf,
          kind: ThumbnailFileKind.pdf,
        ),
        isTrue,
      );
      expect(
        ThumbnailService.canFetchRemoteThumbnail(
          remoteType: 'onedrive',
          item: pdf,
          kind: ThumbnailFileKind.pdf,
        ),
        isTrue,
      );

      // Dropbox supports images only (no full-PDF get_preview downloads).
      expect(
        ThumbnailService.canFetchRemoteThumbnail(
          remoteType: 'dropbox',
          item: largeJpg,
          kind: ThumbnailFileKind.image,
        ),
        isTrue,
      );
      expect(
        ThumbnailService.canFetchRemoteThumbnail(
          remoteType: 'dropbox',
          item: pdf,
          kind: ThumbnailFileKind.pdf,
        ),
        isFalse,
      );

      // S3/SFTP hybrid: large JPEG (64KB EXIF) + small PNG allowed; large PNG & PDF skipped.
      expect(
        ThumbnailService.canFetchRemoteThumbnail(
          remoteType: 's3',
          item: largeJpg,
          kind: ThumbnailFileKind.image,
        ),
        isTrue,
      );
      expect(
        ThumbnailService.canFetchRemoteThumbnail(
          remoteType: 's3',
          item: smallPng,
          kind: ThumbnailFileKind.image,
        ),
        isTrue,
      );
      expect(
        ThumbnailService.canFetchRemoteThumbnail(
          remoteType: 's3',
          item: largePng,
          kind: ThumbnailFileKind.image,
        ),
        isFalse,
      );
      expect(
        ThumbnailService.canFetchRemoteThumbnail(
          remoteType: 'sftp',
          item: pdf,
          kind: ThumbnailFileKind.pdf,
        ),
        isFalse,
      );
    });
  });

  group('ThumbnailService runtime behavior & caching', () {
    test('respects Off, Wi-Fi & local only (metered gating), and Always modes',
        () async {
      final fakeRclone = _FakeRcloneService();
      final opener = FileOpenerService(
        rcloneService: fakeRclone,
        getTempDir: () async => tempDir,
      );
      var metered = true;
      var now = DateTime.utc(2026, 12, 6, 18);

      final service = ThumbnailService(
        rcloneService: fakeRclone,
        fileOpenerService: opener,
        getCacheBaseDir: () async => tempDir,
        isMeteredNetworkOverride: () async => metered,
        clock: () => now,
      );

      const photo = CloudItem(
        name: 'sunset.jpg',
        path: 'Photos/sunset.jpg',
        isDir: false,
        size: 1024000,
        id: 'file_1',
      );

      // 1. Off mode -> 0 calls.
      final offResult = await service
          .requestThumbnail(
            remote: 'gdrive',
            remoteType: 'drive',
            item: photo,
            modeOverride: ThumbnailMode.off,
          )
          .future;
      expect(offResult, isNull);
      expect(fakeRclone.getThumbnailCalls, 0);

      // 2. wifiAndLocal while metered -> paused with 0 FFI calls and NOT negatively cached.
      final meteredResult = await service
          .requestThumbnail(
            remote: 'gdrive',
            remoteType: 'drive',
            item: photo,
            modeOverride: ThumbnailMode.wifiAndLocal,
          )
          .future;
      expect(meteredResult, isNull);
      expect(fakeRclone.getThumbnailCalls, 0);

      // 3. Always mode while metered -> allowed.
      final alwaysResult = await service
          .requestThumbnail(
            remote: 'gdrive',
            remoteType: 'drive',
            item: photo,
            modeOverride: ThumbnailMode.always,
          )
          .future;
      expect(alwaysResult, isNotNull);
      expect(alwaysResult!.bytes, _samplePngBytes);
      expect(fakeRclone.getThumbnailCalls, 1);

      // 4. Clear RAM only -> disk cache hit works even on metered wifiAndLocal with 0 network calls!
      await Future<void>.delayed(const Duration(milliseconds: 50));
      service.clearMemoryCache();
      now = now.add(const Duration(seconds: 10));
      final diskResult = await service
          .requestThumbnail(
            remote: 'gdrive',
            remoteType: 'drive',
            item: photo,
            modeOverride: ThumbnailMode.wifiAndLocal,
          )
          .future;
      expect(diskResult, isNotNull);
      expect(diskResult!.source, 'disk_cache');
      expect(fakeRclone.getThumbnailCalls, 1);

      // 5. Switch back to unmetered Wi-Fi for a new file -> loads cleanly.
      metered = false;
      now = now.add(const Duration(seconds: 10));
      const pdf = CloudItem(
        name: 'doc.pdf',
        path: 'Docs/doc.pdf',
        isDir: false,
        size: 500000,
        id: 'file_2',
      );
      final wifiResult = await service
          .requestThumbnail(
            remote: 'gdrive',
            remoteType: 'drive',
            item: pdf,
            modeOverride: ThumbnailMode.wifiAndLocal,
          )
          .future;
      expect(wifiResult, isNotNull);
      expect(fakeRclone.getThumbnailCalls, 2);
    });

    test('reuses local files & already-cached cloud previews with 0 FFI calls',
        () async {
      final fakeRclone = _FakeRcloneService();
      final opener = FileOpenerService(
        rcloneService: fakeRclone,
        getTempDir: () async => tempDir,
      );
      var pdfRenderCalls = 0;

      final service = ThumbnailService(
        rcloneService: fakeRclone,
        fileOpenerService: opener,
        getCacheBaseDir: () async => tempDir,
        isMeteredNetworkOverride: () async => true, // Even on mobile data!
        renderLocalPdfOverride: (path, maxSize) async {
          pdfRenderCalls++;
          return _samplePngBytes;
        },
      );

      // 1. Local disk image.
      final localImg = File(p.join(tempDir.path, 'local_cat.png'));
      await localImg.writeAsBytes(_samplePngBytes);
      final localImgRes = await service
          .requestThumbnail(
            remote: 'local',
            remoteType: 'local',
            item: CloudItem(
              name: 'local_cat.png',
              path: localImg.path,
              isDir: false,
              size: _samplePngBytes.length,
            ),
            modeOverride: ThumbnailMode.wifiAndLocal,
          )
          .future;
      expect(localImgRes, isNotNull);
      expect(localImgRes!.localFilePath, localImg.path);
      expect(localImgRes.source, 'local_file');
      expect(fakeRclone.getThumbnailCalls, 0);

      // 2. Local disk PDF.
      final localPdf = File(p.join(tempDir.path, 'notes.pdf'));
      await localPdf.writeAsBytes(utf8.encode('%PDF-1.7 dummy'));
      final localPdfRes = await service
          .requestThumbnail(
            remote: 'local',
            remoteType: 'local',
            item: CloudItem(
              name: 'notes.pdf',
              path: localPdf.path,
              isDir: false,
              size: localPdf.lengthSync(),
            ),
            modeOverride: ThumbnailMode.wifiAndLocal,
          )
          .future;
      expect(localPdfRes, isNotNull);
      expect(localPdfRes!.source, 'local_pdf');
      expect(pdfRenderCalls, 1);
      expect(fakeRclone.getThumbnailCalls, 0);

      // 3. Already-cached cloud preview for a Dropbox PDF (otherwise unsupported remotely!).
      const dbxPdf = CloudItem(
        name: 'brochure.pdf',
        path: 'Work/brochure.pdf',
        isDir: false,
        size: 14,
      );
      final cachedPreviewFile = await opener.getCachedFile(
        remote: 'my_dropbox',
        item: dbxPdf,
        fullSrcPath: 'Work/brochure.pdf',
        isCryptVaultOverride: false,
      );
      await cachedPreviewFile.writeAsBytes(utf8.encode('%PDF-1.7 dummy'));

      final previewHit = await service
          .requestThumbnail(
            remote: 'my_dropbox',
            remoteType: 'dropbox',
            item: dbxPdf,
            modeOverride: ThumbnailMode.wifiAndLocal,
          )
          .future;
      expect(previewHit, isNotNull);
      expect(previewHit!.source, 'preview_cache_pdf');
      expect(pdfRenderCalls, 2);
      expect(fakeRclone.getThumbnailCalls, 0);
    });

    test('Crypt vaults make 0 FFI calls and write 0 bytes to disk', () async {
      final fakeRclone = _FakeRcloneService();
      final opener = FileOpenerService(
        rcloneService: fakeRclone,
        getTempDir: () async => tempDir,
      );
      final service = ThumbnailService(
        rcloneService: fakeRclone,
        fileOpenerService: opener,
        getCacheBaseDir: () async => tempDir,
      );

      final res = await service
          .requestThumbnail(
            remote: 'secret_vault',
            remoteType: 'crypt',
            item: const CloudItem(
              name: 'private.jpg',
              path: 'private.jpg',
              isDir: false,
              size: 10000,
            ),
            modeOverride: ThumbnailMode.always,
          )
          .future;
      expect(res, isNull);
      expect(fakeRclone.getThumbnailCalls, 0);
      final thumbDir = Directory(
        p.join(tempDir.path, FileOpenerService.thumbnailCacheFolderName),
      );
      expect(thumbDir.existsSync(), isFalse);
    });

    test('cancelling a queued request prevents FFI fetch', () async {
      final blocker = Completer<ThumbnailFetchResult>();
      final calledPaths = <String>[];
      final fakeRclone = _FakeRcloneService(
        handler: (remote, filePath, fileId, maxSize, allowRangeFallback) async {
          calledPaths.add(filePath);
          if (filePath == 'img1.jpg') {
            return blocker.future;
          }
          return ThumbnailFetchResult(
            bytes: _samplePngBytes,
            mimeType: 'image/png',
            source: 'drive',
          );
        },
      );
      final opener = FileOpenerService(
        rcloneService: fakeRclone,
        getTempDir: () async => tempDir,
      );
      final service = ThumbnailService(
        rcloneService: fakeRclone,
        fileOpenerService: opener,
        getCacheBaseDir: () async => tempDir,
        maxConcurrent: 1,
      );

      final h1 = service.requestThumbnail(
        remote: 'gdrive',
        remoteType: 'drive',
        item: const CloudItem(name: 'img1.jpg', path: 'img1.jpg', isDir: false, size: 100),
      );
      final h2 = service.requestThumbnail(
        remote: 'gdrive',
        remoteType: 'drive',
        item: const CloudItem(name: 'img2.jpg', path: 'img2.jpg', isDir: false, size: 100),
      );

      // Cancel img2 before img1 finishes (while img2 is still pending in queue).
      h2.cancel();
      expect(await h2.future, isNull);

      blocker.complete(
        ThumbnailFetchResult(
          bytes: _samplePngBytes,
          mimeType: 'image/png',
          source: 'drive',
        ),
      );
      final r1 = await h1.future;
      expect(r1, isNotNull);
      expect(calledPaths, ['img1.jpg']);
    });

    test('evicts RAM LRU entries and wipes disk cache on clearRegularPreviews & invalidateRemote',
        () async {
      final fakeRclone = _FakeRcloneService();
      final opener = FileOpenerService(
        rcloneService: fakeRclone,
        getTempDir: () async => tempDir,
      );
      final service = ThumbnailService(
        rcloneService: fakeRclone,
        fileOpenerService: opener,
        getCacheBaseDir: () async => tempDir,
        maxMemoryEntries: 2,
      );

      const items = [
        CloudItem(name: 'a.jpg', path: 'a.jpg', isDir: false, size: 10),
        CloudItem(name: 'b.jpg', path: 'b.jpg', isDir: false, size: 10),
        CloudItem(name: 'c.jpg', path: 'c.jpg', isDir: false, size: 10),
      ];

      for (final item in items) {
        await service
            .requestThumbnail(
              remote: 'gdrive',
              remoteType: 'drive',
              item: item,
              modeOverride: ThumbnailMode.always,
            )
            .future;
      }

      // Allow fire-and-forget disk writes to settle.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // LRU capacity = 2 -> a.jpg evicted from RAM, b.jpg & c.jpg remain in RAM.
      expect(
        service.getCachedSync(
          remote: 'gdrive',
          remoteType: 'drive',
          item: items[0],
        ),
        isNull,
      );
      expect(
        service.getCachedSync(
          remote: 'gdrive',
          remoteType: 'drive',
          item: items[2],
        ),
        isNotNull,
      );

      // Disk cache directory exists and holds thumbnails.
      final thumbRoot = Directory(
        p.join(tempDir.path, FileOpenerService.thumbnailCacheFolderName),
      );
      expect(thumbRoot.existsSync(), isTrue);

      // invalidateRemote wipes gdrive from RAM & disk.
      await service.invalidateRemote('gdrive');
      expect(
        service.getCachedSync(
          remote: 'gdrive',
          remoteType: 'drive',
          item: items[2],
        ),
        isNull,
      );
      expect(Directory(p.join(thumbRoot.path, 'gdrive')).existsSync(), isFalse);

      // Re-populate and verify FileOpenerService.clearRegularPreviews deletes thumbnail disk dir too.
      await service
          .requestThumbnail(
            remote: 'gdrive',
            remoteType: 'drive',
            item: items[0],
            modeOverride: ThumbnailMode.always,
          )
          .future;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(thumbRoot.existsSync(), isTrue);

      await opener.clearRegularPreviews();
      expect(thumbRoot.existsSync(), isFalse);
    });
  });
}
