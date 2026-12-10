import 'dart:async';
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
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/quick_peek_pdf_service.dart';
import 'package:unifycloud/src/services/quick_peek_video_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/thumbnail_service.dart';
import 'package:unifycloud/src/ui/screens/pdf_quick_peek_screen.dart';
import 'package:unifycloud/src/ui/screens/photo_quick_peek_screen.dart';
import 'package:unifycloud/src/ui/screens/settings/sections/files_settings_section.dart';
import 'package:unifycloud/src/ui/widgets/resolved_link_sheet.dart';

final Uint8List _valid1x1Png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakeMediaRcloneService extends Fake implements RcloneService {
  final List<Map<String, dynamic>> startedStreams = [];
  final List<String> stoppedStreams = [];
  int _streamSeq = 0;
  int _jobSeq = 0;

  @override
  Future<MediaStreamInfo> startMediaStream(Map<String, dynamic> payload) async {
    startedStreams.add(payload);
    final id = 'stream_${++_streamSeq}';
    return MediaStreamInfo(
      streamId: id,
      url: 'http://127.0.0.1:41234/stream/token/$id.mp4',
      size: (payload['size'] as int?) ?? 4096,
      mimeType: (payload['mime_type'] as String?) ?? 'video/mp4',
      supportsRange: true,
    );
  }

  @override
  Future<bool> stopMediaStream(String streamId) async {
    stoppedStreams.add(streamId);
    return true;
  }

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    final outFile = File(dstPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(_valid1x1Png);
    return TransferJob(
      id: 'job_${++_jobSeq}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      status: TransferStatus.completed,
    );
  }

  @override
  Future<TransferJob> startSharedTransfer(SharedTransferRequest request) async {
    final outFile = File(request.dstPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(_valid1x1Png);
    return TransferJob(
      id: 'sjob_${++_jobSeq}',
      srcRemote: request.remote,
      srcPath: request.itemPath ?? request.itemName,
      dstRemote: request.dstRemote,
      dstPath: request.dstPath,
      status: TransferStatus.completed,
    );
  }

  @override
  Future<List<TransferJob>> getAllTransfers() async => const [];

  @override
  Future<ThumbnailFetchResult> getThumbnail({
    required String remote,
    required String filePath,
    String? fileId,
    int maxSize = 256,
    bool allowRangeFallback = true,
  }) async {
    return ThumbnailFetchResult(
      bytes: _valid1x1Png,
      mimeType: 'image/png',
      source: 'drive',
    );
  }
}

class _FakeVideoPlatform implements QuickPeekVideoPlatform {
  final _eventsController = StreamController<Map<String, dynamic>>.broadcast();
  final List<String> createdUris = [];
  final List<int> disposedPlayers = [];
  final List<String> actions = [];
  bool throwUnavailable = false;
  bool emitReady = true;
  int _nextId = 1;

  @override
  Stream<Map<String, dynamic>> get events => _eventsController.stream;

  @override
  Future<({int playerId, int textureId})> create({
    required String uri,
    bool autoPlay = true,
  }) async {
    if (throwUnavailable) {
      throw PlatformException(code: 'UNAVAILABLE', message: 'No codec');
    }
    createdUris.add(uri);
    final pid = _nextId++;
    if (emitReady) {
      scheduleMicrotask(() {
        if (!_eventsController.isClosed) {
          _eventsController.add({
            'playerId': pid,
            'state': autoPlay ? 'playing' : 'ready',
            'positionMs': 15000,
            'durationMs': 120000,
            'bufferedMs': 60000,
            'width': 1920,
            'height': 1080,
          });
        }
      });
    }
    return (playerId: pid, textureId: 100 + pid);
  }

  @override
  Future<void> play(int playerId) async => actions.add('play:$playerId');

  @override
  Future<void> pause(int playerId) async => actions.add('pause:$playerId');

  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      actions.add('seek:${position.inSeconds}');

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      actions.add('vol:$volume');

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      actions.add('speed:$speed');

  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      actions.add('loop:$looping');

  @override
  Future<void> disposePlayer(int playerId) async {
    disposedPlayers.add(playerId);
  }

  void close() => _eventsController.close();
}

class _FakePdfBackend implements QuickPeekPdfBackend {
  int pageCount = 8;
  bool throwPassword = false;
  bool returnNullRender = false;
  int renderCalls = 0;
  int closeCalls = 0;

  @override
  Future<QuickPeekPdfDocument> openDocument(String path) async {
    if (throwPassword) {
      throw const QuickPeekPdfPasswordRequiredException();
    }
    return QuickPeekPdfDocument(
      docId: 42,
      pageCount: pageCount,
      pageSizes: List.generate(
        pageCount,
        (_) => (width: 612.0, height: 792.0),
        growable: false,
      ),
      localPath: path,
    );
  }

  @override
  Future<Uint8List?> renderPage({
    required QuickPeekPdfDocument doc,
    required int pageIndex,
    required int targetWidthPx,
  }) async {
    renderCalls++;
    if (returnNullRender) return null;
    return _valid1x1Png;
  }

  @override
  Future<void> closeDocument(QuickPeekPdfDocument doc) async {
    closeCalls++;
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

class _TestApp extends StatelessWidget {
  const _TestApp({required this.child, this.overrides = const []});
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

Future<void> _pumpWithIo(WidgetTester tester, {int maxSteps = 20}) async {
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
    tempDir = await Directory.systemTemp.createTemp('video_pdf_qp_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('QuickPeekMediaType settings & classification', () {
    test('AppSettings persists quickPeekEnabledTypes and migrates legacy photo_quick_peek_enabled', () {
      const defaults = AppSettings();
      expect(defaults.photoQuickPeekEnabled, isTrue);
      expect(defaults.videoQuickPeekEnabled, isTrue);
      expect(defaults.pdfQuickPeekEnabled, isTrue);

      final pdfOnly = defaults.copyWith(
        quickPeekEnabledTypes: const {QuickPeekMediaType.pdfs},
      );
      final restored = AppSettings.fromJson(pdfOnly.toJson());
      expect(restored.quickPeekEnabledTypes, {QuickPeekMediaType.pdfs});
      expect(restored.photoQuickPeekEnabled, isFalse);
      expect(restored.videoQuickPeekEnabled, isFalse);
      expect(restored.pdfQuickPeekEnabled, isTrue);

      final legacyOff = AppSettings.fromJson(const {
        'photo_quick_peek_enabled': false,
      });
      expect(legacyOff.photoQuickPeekEnabled, isFalse);
      expect(legacyOff.videoQuickPeekEnabled, isTrue);
      expect(legacyOff.pdfQuickPeekEnabled, isTrue);
    });

    test('classifyQuickPeekMedia distinguishes photos, videos, pdfs, and unsupported files', () {
      const mp4 = CloudItem(name: 'clip.mp4', path: 'clip.mp4', isDir: false, size: 1000);
      const pdf = CloudItem(name: 'book.pdf', path: 'book.pdf', isDir: false, size: 1000);
      const zip = CloudItem(name: 'arch.zip', path: 'arch.zip', isDir: false, size: 1000);

      expect(FileOpenerService.classifyQuickPeekMedia(mp4), QuickPeekMediaType.videos);
      expect(FileOpenerService.classifyQuickPeekMedia(pdf), QuickPeekMediaType.pdfs);
      expect(FileOpenerService.classifyQuickPeekMedia(zip), isNull);
    });
  });

  group('QuickPeekPdfSession LRU cache', () {
    test('evicts oldest rendered pages beyond maxCachedPages', () async {
      final backend = _FakePdfBackend()..pageCount = 10;
      final doc = await backend.openDocument('/tmp/a.pdf');
      final session = QuickPeekPdfSession(
        backend: backend,
        document: doc,
        maxCachedPages: 3,
      );

      for (var i = 0; i < 5; i++) {
        await session.renderPage(i, targetWidthPx: 1024);
      }
      expect(session.cachedPageCount, 3);
      expect(backend.renderCalls, 5);

      // Page 4 is still cached -> 0 new backend calls
      await session.renderPage(4, targetWidthPx: 1024);
      expect(backend.renderCalls, 5);

      await session.close();
      expect(backend.closeCalls, 1);
    });
  });

  group('Video & PDF QuickPeek Widget Tests', () {
    List<Override> buildOverrides({
      required _FakeMediaRcloneService rclone,
      required _FakeVideoPlatform videoPlatform,
      required _FakePdfBackend pdfBackend,
      AppSettings settings = const AppSettings(),
    }) {
      final cacheDir = Directory(p.join(tempDir.path, 'cache'))..createSync();
      final vaultDir = Directory(p.join(tempDir.path, 'vault'))..createSync();
      return [
        rcloneServiceProvider.overrideWithValue(rclone),
        quickPeekVideoPlatformProvider.overrideWithValue(videoPlatform),
        quickPeekPdfBackendProvider.overrideWithValue(pdfBackend),
        settingsProvider.overrideWith(() => SettingsNotifier(settings)),
        favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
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
            isMeteredNetworkOverride: () async => true,
          );
        }),
      ];
    }

    testWidgets('Video QuickPeek streams via Go proxy, supports play/pause/mute/loop, and revokes stream on dispose', (tester) async {
      final rclone = _FakeMediaRcloneService();
      final videoPlatform = _FakeVideoPlatform();
      final pdfBackend = _FakePdfBackend();
      addTearDown(videoPlatform.close);

      final videoEntry = PhotoQuickPeekEntry.fromCloudItem(
        item: const CloudItem(
          name: 'vacation.mp4',
          path: 'Trips/vacation.mp4',
          isDir: false,
          size: 20 * 1024 * 1024,
        ),
        remote: 'MyDrive',
        remoteType: 'drive',
      );

      await tester.pumpWidget(
        _TestApp(
          overrides: buildOverrides(
            rclone: rclone,
            videoPlatform: videoPlatform,
            pdfBackend: pdfBackend,
          ),
          child: PhotoQuickPeekScreen(entries: [videoEntry]),
        ),
      );
      await _pumpWithIo(tester);
      await tester.pump(const Duration(milliseconds: 50));

      expect(rclone.startedStreams.length, 1);
      expect(videoPlatform.createdUris.length, 1);
      expect(find.byKey(const ValueKey('quick_peek_video_play_pause')), findsOneWidget);
      expect(find.byKey(const ValueKey('quick_peek_video_slider')), findsOneWidget);
      // Photo-only rotate button is hidden for video pages
      expect(find.byKey(const ValueKey('quick_peek_rotate_button')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('quick_peek_video_play_pause')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('quick_peek_video_play_pause')));
      await tester.tap(find.byKey(const ValueKey('quick_peek_video_mute')));
      await tester.tap(find.byKey(const ValueKey('quick_peek_video_loop')));
      await tester.pump();
      expect(videoPlatform.actions, contains('play:1'));
      expect(videoPlatform.actions, contains('pause:1'));
      expect(videoPlatform.actions, contains('vol:0.0'));
      expect(videoPlatform.actions, contains('loop:true'));

      // Disposing QuickPeek revokes Go stream and disposes native player
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(videoPlatform.disposedPlayers, [1]);
      expect(rclone.stoppedStreams, ['stream_1']);
    });

    testWidgets('PdfQuickPeekScreen renders multi-page PDF, supports page jump, rail, rotate, and password card', (tester) async {
      final rclone = _FakeMediaRcloneService();
      final videoPlatform = _FakeVideoPlatform();
      final pdfBackend = _FakePdfBackend()..pageCount = 5;
      addTearDown(videoPlatform.close);

      final pdfEntry = PhotoQuickPeekEntry.fromCloudItem(
        item: const CloudItem(
          name: 'handbook.pdf',
          path: 'Docs/handbook.pdf',
          isDir: false,
          size: 12000,
        ),
        remote: 'MyDrive',
        remoteType: 'drive',
      );

      await tester.pumpWidget(
        _TestApp(
          overrides: buildOverrides(
            rclone: rclone,
            videoPlatform: videoPlatform,
            pdfBackend: pdfBackend,
          ),
          child: PdfQuickPeekScreen(entry: pdfEntry),
        ),
      );
      await _pumpWithIo(tester);
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('quick_peek_pdf_page_list')), findsOneWidget);
      expect(find.byKey(const ValueKey('quick_peek_pdf_rail')), findsOneWidget);
      expect(find.byKey(const ValueKey('quick_peek_pdf_page_pill')), findsOneWidget);

      // Jump to page 4 via dialog
      await tester.tap(find.byKey(const ValueKey('quick_peek_pdf_page_pill')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('quick_peek_pdf_jump_input')),
        '4',
      );
      await tester.tap(find.byKey(const ValueKey('quick_peek_pdf_jump_confirm')));
      await tester.pumpAndSettle();
      expect(find.text('4 / 5'), findsOneWidget);

      // Password-protected PDF renders dedicated fallback card
      pdfBackend.throwPassword = true;
      await tester.pumpWidget(
        _TestApp(
          overrides: buildOverrides(
            rclone: rclone,
            videoPlatform: videoPlatform,
            pdfBackend: pdfBackend,
          ),
          child: PdfQuickPeekScreen(
            key: const ValueKey('pw_pdf'),
            entry: pdfEntry,
          ),
        ),
      );
      await _pumpWithIo(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('quick_peek_pdf_password_card')), findsOneWidget);
    });

    testWidgets('FilesSettingsSection toggles Photos, Videos, and PDFs independently and ResolvedLinkSheet shows QuickPeek for Videos and PDFs', (tester) async {
      final rclone = _FakeMediaRcloneService();
      final videoPlatform = _FakeVideoPlatform();
      final pdfBackend = _FakePdfBackend();
      addTearDown(videoPlatform.close);
      late WidgetRef capturedRef;

      await tester.pumpWidget(
        _TestApp(
          overrides: buildOverrides(
            rclone: rclone,
            videoPlatform: videoPlatform,
            pdfBackend: pdfBackend,
          ),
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

      final videosChip = find.byKey(const ValueKey('settings_quick_peek_chip_videos'));
      final pdfsChip = find.byKey(const ValueKey('settings_quick_peek_chip_pdfs'));
      await tester.ensureVisible(videosChip);
      await tester.pumpAndSettle();
      await tester.tap(videosChip);
      await tester.tap(pdfsChip);
      await tester.pumpAndSettle();

      expect(capturedRef.read(settingsProvider).videoQuickPeekEnabled, isFalse);
      expect(capturedRef.read(settingsProvider).pdfQuickPeekEnabled, isFalse);
      expect(capturedRef.read(settingsProvider).photoQuickPeekEnabled, isTrue);

      // ResolvedLinkSheet shows QuickPeek button for resolved video & PDF links
      const sharedVideo = SharedItem(
        remote: 'MyDrive',
        remoteType: 'drive',
        id: 'vid_1',
        name: 'demo.mp4',
        path: 'demo.mp4',
        isDir: false,
        size: 1024,
      );
      await tester.pumpWidget(
        _TestApp(
          overrides: buildOverrides(
            rclone: rclone,
            videoPlatform: videoPlatform,
            pdfBackend: pdfBackend,
          ),
          child: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: ElevatedButton(
                onPressed: () =>
                    ResolvedLinkSheet.show(ctx, ref, item: sharedVideo),
                child: const Text('OpenSheet'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenSheet'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('resolved_link_quick_peek')), findsOneWidget);
    });

    testWidgets('PdfQuickPeekScreen shows retryable page error instead of infinite spinner when page render fails', (tester) async {
      final rclone = _FakeMediaRcloneService();
      final videoPlatform = _FakeVideoPlatform();
      final pdfBackend = _FakePdfBackend()
        ..pageCount = 1
        ..returnNullRender = true;
      addTearDown(videoPlatform.close);

      final pdfEntry = PhotoQuickPeekEntry.fromCloudItem(
        item: const CloudItem(
          name: 'broken_page.pdf',
          path: 'Docs/broken_page.pdf',
          isDir: false,
          size: 4096,
        ),
        remote: 'MyDrive',
        remoteType: 'drive',
      );

      await tester.pumpWidget(
        _TestApp(
          overrides: buildOverrides(
            rclone: rclone,
            videoPlatform: videoPlatform,
            pdfBackend: pdfBackend,
          ),
          child: PdfQuickPeekScreen(entry: pdfEntry),
        ),
      );
      await _pumpWithIo(tester);
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('quick_peek_pdf_page_error_0')), findsOneWidget);
    });

    test('QuickPeekVideoController captures early playing event and enforces startup stall timeout', () async {
      final rclone = _FakeMediaRcloneService();
      final opener = FileOpenerService(rcloneService: rclone);
      final fastPlatform = _FakeVideoPlatform();
      addTearDown(fastPlatform.close);

      final entry = PhotoQuickPeekEntry.fromCloudItem(
        item: const CloudItem(
          name: 'fast.mp4',
          path: 'Videos/fast.mp4',
          isDir: false,
          size: 1024,
        ),
        remote: 'MyDrive',
        remoteType: 'drive',
      );

      final fastCtrl = QuickPeekVideoController(
        entry: entry,
        rcloneService: rclone,
        fileOpenerService: opener,
        platform: fastPlatform,
      );
      addTearDown(fastCtrl.dispose);

      await fastCtrl.initialize();
      await Future<void>.delayed(Duration.zero);
      expect(fastCtrl.value.status, QuickPeekVideoStatus.playing);
      expect(fastCtrl.value.isBuffering, isFalse);

      // Stalled backend triggers error state instead of spinning forever
      final stalledPlatform = _FakeVideoPlatform()..emitReady = false;
      addTearDown(stalledPlatform.close);
      final stalledCtrl = QuickPeekVideoController(
        entry: entry,
        rcloneService: rclone,
        fileOpenerService: opener,
        platform: stalledPlatform,
        startupStallTimeout: const Duration(milliseconds: 40),
      );
      addTearDown(stalledCtrl.dispose);

      await stalledCtrl.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(stalledCtrl.value.status, QuickPeekVideoStatus.error);
      expect(stalledCtrl.value.errorMessage, isNotEmpty);
    });

    test('NativeQuickPeekPdfBackend Linux CLI opens and renders real multi-page PDF with special characters', () async {
      if (!Platform.isLinux || !await File('/usr/bin/gs').exists()) {
        return;
      }
      final tmpDir = await Directory.systemTemp.createTemp('uc_pdf_cli_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });
      final pdfPath = '${tmpDir.path}/report (2026) final.pdf';
      final gen = await Process.run('/usr/bin/gs', [
        '-q',
        '-o',
        pdfPath,
        '-sDEVICE=pdfwrite',
        '-c',
        '<</PageSize [842 595]>> setpagedevice showpage '
            '<</PageSize [595 842]>> setpagedevice showpage',
      ]);
      expect(gen.exitCode, 0);

      final backend = NativeQuickPeekPdfBackend();
      final doc = await backend.openLinuxCliDocument(pdfPath);
      expect(doc.isCliBackend, isTrue);
      expect(doc.pageCount, 2);
      expect(doc.pageSizes.length, 2);
      expect(doc.pageSizes[0].width, closeTo(842.0, 2.0));
      expect(doc.pageSizes[0].height, closeTo(595.0, 2.0));
      expect(doc.pageSizes[1].width, closeTo(595.0, 2.0));
      expect(doc.pageSizes[1].height, closeTo(842.0, 2.0));

      final pngBytes = await backend.renderPage(
        doc: doc,
        pageIndex: 0,
        targetWidthPx: 400,
      );
      expect(pngBytes, isNotNull);
      expect(pngBytes!.length, greaterThan(100));
      // PNG magic header
      expect(pngBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    });
  });
}
