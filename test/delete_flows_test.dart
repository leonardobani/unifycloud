import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/favorite_item.dart';
import 'package:unifycloud/src/models/quick_peek_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/directory_cache_service.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/quick_peek_video_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/screens/photo_quick_peek_screen.dart';

class _RecordingRcloneService extends RcloneService {
  final List<({String remote, String filePath})> deletedFiles = [];
  final List<String> stoppedStreams = [];
  String? failDeletePath;
  List<CloudItem> directoryItems = [];

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
    int priority = ListDirectoryPriority.foreground,
  }) async {
    return List<CloudItem>.from(directoryItems);
  }

  @override
  Future<void> deleteFile({
    required String remote,
    required String filePath,
  }) async {
    if (failDeletePath != null && filePath == failDeletePath) {
      throw Exception('Simulated delete failure for $filePath');
    }
    deletedFiles.add((remote: remote, filePath: filePath));
    directoryItems = directoryItems
        .where((it) => it.path != filePath && 'Docs/${it.name}' != filePath)
        .toList();
  }

  @override
  Future<MediaStreamInfo> startMediaStream(Map<String, dynamic> payload) async {
    return const MediaStreamInfo(
      streamId: 'vid_stream_1',
      url: 'http://127.0.0.1:41234/stream/tok/clip.mp4',
      size: 4096,
      mimeType: 'video/mp4',
      supportsRange: true,
    );
  }

  @override
  Future<bool> stopMediaStream(String streamId) async {
    stoppedStreams.add(streamId);
    return true;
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

class _SeededExplorerNotifier extends FileExplorerNotifier {
  _SeededExplorerNotifier(this._seed);
  final FileExplorerState _seed;

  @override
  FileExplorerState build() => _seed;
}

class _FakeSettingsNotifier extends SettingsNotifier {
  _FakeSettingsNotifier([this._initial = const AppSettings()]);
  final AppSettings _initial;

  @override
  AppSettings build() => _initial;
}

class _EventOrderVideoPlatform implements QuickPeekVideoPlatform {
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final List<String> log;

  _EventOrderVideoPlatform(this.log);

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;

  @override
  Future<({int playerId, int textureId})> create({
    required String uri,
    bool autoPlay = true,
  }) async {
    log.add('video_create');
    scheduleMicrotask(() {
      if (!_events.isClosed) {
        _events.add({
          'playerId': 1,
          'state': 'playing',
          'positionMs': 1000,
          'durationMs': 10000,
          'bufferedMs': 5000,
          'width': 640,
          'height': 360,
        });
      }
    });
    return (playerId: 1, textureId: 77);
  }

  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> disposePlayer(int playerId) async {
    log.add('video_dispose:$playerId');
  }

  void close() => _events.close();
}

void main() {
  group('Delete Button Regression Tests', () {
    testWidgets(
      '3-dots menu Delete deletes ONLY the clicked item (even when nothing or a different item is selected) and prunes pinned favorites',
      (tester) async {
        const itemA = CloudItem(
          name: 'alpha.txt',
          path: 'Docs/alpha.txt',
          isDir: false,
          size: 128,
        );
        const itemB = CloudItem(
          name: 'beta.txt',
          path: 'Docs/beta.txt',
          isDir: false,
          size: 256,
        );

        final rclone = _RecordingRcloneService()
          ..directoryItems = [itemA, itemB];
        final favA = FavoriteItem(
          remote: 'MyDrive',
          path: 'Docs/alpha.txt',
          name: 'alpha.txt',
          isDir: false,
          size: 128,
          pinnedAt: DateTime(2026),
        );
        final favNotifier = FavoritesNotifier([favA]);

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(rclone),
              directoryCacheServiceProvider.overrideWithValue(
                DirectoryCacheService(
                  readRclone: () => rclone,
                  readPrefetchMode: () => NavigationPrefetchMode.off,
                ),
              ),
              favoritesProvider.overrideWith(() => favNotifier),
              settingsProvider.overrideWith(
                () => _FakeSettingsNotifier(
                  const AppSettings(
                    dualPaneEnabled: false,
                  ),
                ),
              ),
              cloudAccountsProvider.overrideWith(
                () => _FakeAccountsNotifier(
                  const CloudAccountsState(
                    remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
                  ),
                ),
              ),
              fileExplorerProvider.overrideWith(
                () => _SeededExplorerNotifier(
                  const FileExplorerState(
                    currentRemote: 'MyDrive',
                    currentPath: 'Docs',
                    items: [itemA, itemB],
                  ),
                ),
              ),
            ],
            child: Consumer(
              builder: (ctx, ref, _) {
                container = ProviderScope.containerOf(ctx);
                return const MaterialApp(
                  locale: Locale('en'),
                  supportedLocales: AppLocalizations.supportedLocales,
                  localizationsDelegates: appLocalizationsDelegates,
                  home: FileExplorerScreen(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap 3-dots menu on alpha.txt -> Delete -> Confirm
        await tester.tap(find.byTooltip('Options for alpha.txt'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        // Must have deleted ONLY alpha.txt (NOT beta.txt!)
        expect(rclone.deletedFiles, [
          (remote: 'MyDrive', filePath: 'Docs/alpha.txt'),
        ]);
        expect(find.text('alpha.txt'), findsNothing);
        expect(find.text('beta.txt'), findsOneWidget);
        // Pinned favorite for alpha.txt was pruned automatically
        expect(container.read(favoritesProvider), isEmpty);
      },
    );

    testWidgets(
      'Right-click Delete deletes item and shows success snackbar',
      (tester) async {
        const itemA = CloudItem(
          name: 'notes.txt',
          path: 'Docs/notes.txt',
          isDir: false,
          size: 64,
        );
        final rclone = _RecordingRcloneService()..directoryItems = [itemA];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(rclone),
              directoryCacheServiceProvider.overrideWithValue(
                DirectoryCacheService(
                  readRclone: () => rclone,
                  readPrefetchMode: () => NavigationPrefetchMode.off,
                ),
              ),
              favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
              settingsProvider.overrideWith(
                () => _FakeSettingsNotifier(
                  const AppSettings(
                    dualPaneEnabled: false,
                    confirmDelete: false,
                  ),
                ),
              ),
              cloudAccountsProvider.overrideWith(
                () => _FakeAccountsNotifier(
                  const CloudAccountsState(
                    remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
                  ),
                ),
              ),
              fileExplorerProvider.overrideWith(
                () => _SeededExplorerNotifier(
                  const FileExplorerState(
                    currentRemote: 'MyDrive',
                    currentPath: 'Docs',
                    items: [itemA],
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              locale: Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: FileExplorerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('notes.txt'), buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();

        expect(rclone.deletedFiles, [
          (remote: 'MyDrive', filePath: 'Docs/notes.txt'),
        ]);
        expect(find.text('notes.txt'), findsNothing);
        expect(find.text('Item deleted'), findsOneWidget);
      },
    );

    test('deleteSelected refreshes listing even on partial batch failure', () async {
      const item1 = CloudItem(
        name: 'one.txt',
        path: 'one.txt',
        isDir: false,
        size: 10,
      );
      const item2 = CloudItem(
        name: 'two.txt',
        path: 'two.txt',
        isDir: false,
        size: 10,
      );
      final rclone = _RecordingRcloneService()
        ..directoryItems = [item1, item2]
        ..failDeletePath = 'Docs/two.txt';

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(rclone),
          directoryCacheServiceProvider.overrideWithValue(
            DirectoryCacheService(
              readRclone: () => rclone,
              readPrefetchMode: () => NavigationPrefetchMode.off,
            ),
          ),
          favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
          settingsProvider.overrideWith(
            () => _FakeSettingsNotifier(
              const AppSettings(errorNotificationsEnabled: false),
            ),
          ),
          fileExplorerProvider.overrideWith(
            () => _SeededExplorerNotifier(
              const FileExplorerState(
                currentRemote: 'MyDrive',
                currentPath: 'Docs',
                items: [item1, item2],
                selectionModeActive: true,
                selectedPaths: {'one.txt', 'two.txt'},
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        () => container.read(fileExplorerProvider.notifier).deleteSelected(),
        throwsException,
      );

      // Item 1 was deleted using canonical resolved path Docs/one.txt and removed from UI
      expect(rclone.deletedFiles, [
        (remote: 'MyDrive', filePath: 'Docs/one.txt'),
      ]);
      expect(
        container.read(fileExplorerProvider).items.map((e) => e.name).toList(),
        ['two.txt'],
      );
    });

    testWidgets(
      'PhotoQuickPeekScreen releases active Video player BEFORE invoking delete',
      (tester) async {
        final orderLog = <String>[];
        final rclone = _RecordingRcloneService();
        final videoPlatform = _EventOrderVideoPlatform(orderLog);
        addTearDown(videoPlatform.close);

        final videoEntry = PhotoQuickPeekEntry.fromCloudItem(
          item: const CloudItem(
            name: 'clip.mp4',
            path: 'Videos/clip.mp4',
            isDir: false,
            size: 4096,
          ),
          remote: 'MyDrive',
          remoteType: 'drive',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(rclone),
              fileOpenerServiceProvider.overrideWithValue(
                FileOpenerService(
                  rcloneService: rclone,
                  getTempDir: () async => Directory.systemTemp,
                ),
              ),
              quickPeekVideoPlatformProvider.overrideWithValue(videoPlatform),
              settingsProvider.overrideWith(
                () => _FakeSettingsNotifier(
                  const AppSettings(confirmDelete: false),
                ),
              ),
              favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
              cloudAccountsProvider.overrideWith(
                () => _FakeAccountsNotifier(
                  const CloudAccountsState(
                    remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: PhotoQuickPeekScreen(
                entries: [videoEntry],
                onDeleteEntry: (entry) async {
                  orderLog.add('delete:${entry.canonicalPath}');
                },
              ),
            ),
          ),
        );
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 20));
        }

        await tester.tap(find.byKey(const ValueKey('quick_peek_delete_button')));
        await tester.pump(const Duration(milliseconds: 50));

        final disposeIdx = orderLog.indexOf('video_dispose:1');
        final deleteIdx = orderLog.indexOf('delete:Videos/clip.mp4');
        expect(disposeIdx, greaterThanOrEqualTo(0));
        expect(deleteIdx, greaterThan(disposeIdx));
      },
    );
  });
}
