import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/quick_peek_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/shared_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/quick_peek_video_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/photo_quick_peek_screen.dart';
import 'package:unifycloud/src/ui/screens/settings/sections/files_settings_section.dart';
import 'package:unifycloud/src/ui/widgets/resolved_link_sheet.dart';

final Uint8List _valid1x1Png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _FakeMediaRcloneService extends RcloneService {
  final List<Map<String, dynamic>> startedStreams = [];
  final List<String> stoppedStreams = [];
  final List<String> deletedPaths = [];
  int _streamSeq = 0;

  @override
  Future<MediaStreamInfo> startMediaStream(Map<String, dynamic> payload) async {
    startedStreams.add(Map<String, dynamic>.from(payload));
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
  Future<void> deleteFile({
    required String remote,
    required String filePath,
  }) async {
    deletedPaths.add('$remote:$filePath');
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

class _FakeAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _FakeAccountsNotifier(this._initial);
  final CloudAccountsState _initial;

  @override
  CloudAccountsState build() => _initial;

  @override
  Future<void> loadRemotes() async {}

  @override
  Future<void> refreshQuotasForRemotes(Set<String> remoteNames) async {}

  @override
  Future<void> deleteRemote(String name) async {}

  @override
  Future<void> addRemote({
    required String name,
    required String type,
    Map<String, String> options = const {},
  }) async {}
}

class _FakeSettingsNotifier extends SettingsNotifier {
  _FakeSettingsNotifier([this._initial = const AppSettings()]);
  final AppSettings _initial;

  @override
  AppSettings build() => _initial;

  @override
  Future<void> setQuickPeekEnabledTypes(Set<QuickPeekMediaType> types) async {
    state = state.copyWith(
      quickPeekEnabledTypes: Set<QuickPeekMediaType>.unmodifiable(types),
    );
  }

  @override
  Future<void> toggleQuickPeekMediaType(
    QuickPeekMediaType type,
    bool enabled,
  ) async {
    final next = Set<QuickPeekMediaType>.from(state.quickPeekEnabledTypes);
    if (enabled) {
      next.add(type);
    } else {
      next.remove(type);
    }
    await setQuickPeekEnabledTypes(next);
  }
}

class _TestApp extends StatelessWidget {
  const _TestApp({required this.overrides, required this.child});
  final List<dynamic> overrides;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: overrides.cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: child,
      ),
    );
  }
}

Future<void> _pumpWithIo(WidgetTester tester, {int steps = 5}) async {
  for (var i = 0; i < steps; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  group('QuickPeekMediaType settings & classification', () {
    test('AppSettings persists quickPeekEnabledTypes, ignores legacy pdfs, and migrates photo_quick_peek_enabled', () {
      const defaults = AppSettings();
      expect(defaults.photoQuickPeekEnabled, isTrue);
      expect(defaults.videoQuickPeekEnabled, isTrue);
      expect(defaults.quickPeekEnabledTypes, {
        QuickPeekMediaType.photos,
        QuickPeekMediaType.videos,
      });

      final custom = defaults.copyWith(
        quickPeekEnabledTypes: const {QuickPeekMediaType.videos},
      );
      final restored = AppSettings.fromJson(custom.toJson());
      expect(restored.quickPeekEnabledTypes, {QuickPeekMediaType.videos});
      expect(restored.photoQuickPeekEnabled, isFalse);
      expect(restored.videoQuickPeekEnabled, isTrue);

      // Legacy persisted list containing 'pdfs' is ignored gracefully
      final fromLegacyPdfs = AppSettings.fromJson(const {
        'quick_peek_enabled_types': ['photos', 'pdfs'],
      });
      expect(fromLegacyPdfs.quickPeekEnabledTypes, {QuickPeekMediaType.photos});

      // Legacy boolean photo_quick_peek_enabled: false keeps photos off and videos on
      final legacyOff = AppSettings.fromJson(const {
        'photo_quick_peek_enabled': false,
      });
      expect(legacyOff.photoQuickPeekEnabled, isFalse);
      expect(legacyOff.videoQuickPeekEnabled, isTrue);
    });

    test('classifyQuickPeekMedia distinguishes photos and videos while returning null for PDFs and unsupported files', () {
      const photo = CloudItem(name: 'a.jpg', path: 'a.jpg', isDir: false, size: 10);
      const video = CloudItem(name: 'clip.mp4', path: 'clip.mp4', isDir: false, size: 100);
      const pdf = CloudItem(name: 'doc.pdf', path: 'doc.pdf', isDir: false, size: 100);
      const zip = CloudItem(name: 'arch.zip', path: 'arch.zip', isDir: false, size: 100);

      expect(FileOpenerService.classifyQuickPeekMedia(photo), QuickPeekMediaType.photos);
      expect(FileOpenerService.classifyQuickPeekMedia(video), QuickPeekMediaType.videos);
      expect(FileOpenerService.classifyQuickPeekMedia(pdf), isNull);
      expect(FileOpenerService.classifyQuickPeekMedia(zip), isNull);
    });
  });

  group('Video QuickPeek Widget & Controller Tests', () {
    List<dynamic> buildOverrides({
      required _FakeMediaRcloneService rclone,
      required _FakeVideoPlatform videoPlatform,
      AppSettings settings = const AppSettings(),
    }) {
      return [
        rcloneServiceProvider.overrideWithValue(rclone),
        fileOpenerServiceProvider.overrideWithValue(
          FileOpenerService(
            rcloneService: rclone,
            getTempDir: () async => Directory.systemTemp,
          ),
        ),
        quickPeekVideoPlatformProvider.overrideWithValue(videoPlatform),
        settingsProvider.overrideWith(() => _FakeSettingsNotifier(settings)),
        favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
        cloudAccountsProvider.overrideWith(
          () => _FakeAccountsNotifier(
            const CloudAccountsState(
              remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
            ),
          ),
        ),
      ];
    }

    testWidgets('Video QuickPeek streams via Go proxy, supports play/pause/mute/loop, and revokes stream on dispose', (tester) async {
      final rclone = _FakeMediaRcloneService();
      final videoPlatform = _FakeVideoPlatform();
      addTearDown(videoPlatform.close);

      final videoEntry = PhotoQuickPeekEntry.fromCloudItem(
        item: const CloudItem(
          name: 'vacation.mp4',
          path: 'Videos/vacation.mp4',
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
      expect(videoPlatform.actions, contains('pause:1'));
      expect(videoPlatform.actions, contains('play:1'));
      expect(videoPlatform.actions, contains('vol:0.0'));
      expect(videoPlatform.actions, contains('loop:true'));

      // Disposing QuickPeek revokes Go stream and disposes native player
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(videoPlatform.disposedPlayers, [1]);
      expect(rclone.stoppedStreams, ['stream_1']);
    });

    testWidgets('FilesSettingsSection toggles Photos and Videos independently (no PDF chip) and ResolvedLinkSheet shows QuickPeek for Videos only', (tester) async {
      final rclone = _FakeMediaRcloneService();
      final videoPlatform = _FakeVideoPlatform();
      addTearDown(videoPlatform.close);
      late WidgetRef capturedRef;

      await tester.pumpWidget(
        _TestApp(
          overrides: buildOverrides(
            rclone: rclone,
            videoPlatform: videoPlatform,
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
      expect(find.byKey(const ValueKey('settings_quick_peek_chip_pdfs')), findsNothing);
      await tester.ensureVisible(videosChip);
      await tester.pumpAndSettle();
      await tester.tap(videosChip);
      await tester.pumpAndSettle();

      expect(capturedRef.read(settingsProvider).videoQuickPeekEnabled, isFalse);
      expect(capturedRef.read(settingsProvider).photoQuickPeekEnabled, isTrue);

      // ResolvedLinkSheet shows QuickPeek button for resolved video links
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
  });
}
