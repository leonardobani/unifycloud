import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/device_mount.dart';
import 'package:unifycloud/src/models/search_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/clipboard_provider.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/search_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/screens/main_scaffold.dart';
import 'package:unifycloud/src/ui/screens/settings_screen.dart';
import 'package:unifycloud/src/ui/screens/sync_rules_screen.dart';
import 'package:unifycloud/src/ui/widgets/expandable_error_box.dart';

class _FakeSearchRcloneService implements RcloneService {
  final List<SearchRequest> startedRequests = [];
  final List<String> cancelledJobIds = [];
  final List<String> clearedJobIds = [];
  final List<({String remote, String path})> deletedFiles = [];

  int _jobSeq = 0;
  int pollCountForCurrentJob = 0;
  bool stayRunningUntilCancelled = false;
  bool throwOnStart = false;
  bool throwOnPoll = false;
  bool throwOnCancel = false;
  Completer<SearchJobSnapshot>? delayedStartCompleter;
  List<SearchJobSnapshot> scriptedPolls = [];

  @override
  Future<SearchJobSnapshot> startSearch(SearchRequest request) async {
    startedRequests.add(request);
    pollCountForCurrentJob = 0;
    if (throwOnStart) {
      throw Exception('Search backend start failed');
    }
    if (delayedStartCompleter != null) {
      return delayedStartCompleter!.future;
    }
    final id = 'search_fake_${++_jobSeq}';
    return SearchJobSnapshot(
      jobId: id,
      status: SearchStatus.running,
    );
  }

  @override
  Future<SearchJobSnapshot> getSearchStatus(String jobId) async {
    if (throwOnPoll) {
      throw Exception('Poll RPC timed out');
    }
    if (scriptedPolls.isNotEmpty) {
      final idx = pollCountForCurrentJob < scriptedPolls.length
          ? pollCountForCurrentJob
          : scriptedPolls.length - 1;
      pollCountForCurrentJob++;
      return scriptedPolls[idx].copyWith(jobId: jobId);
    }

    if (stayRunningUntilCancelled) {
      return SearchJobSnapshot(
        jobId: jobId,
        status: cancelledJobIds.contains(jobId)
            ? SearchStatus.cancelled
            : SearchStatus.running,
        scannedFiles: 42,
        scannedDirs: 5,
        currentRemote: 'GoogleDrive',
        results: const [
          CloudItem(
            name: 'partial.txt',
            path: 'Work/partial.txt',
            isDir: false,
            size: 128,
            remote: 'GoogleDrive',
          ),
        ],
      );
    }

    return SearchJobSnapshot(
      jobId: jobId,
      status: SearchStatus.completed,
      scannedFiles: 12,
      scannedDirs: 3,
      results: [
        CloudItem(
          name: 'Q4_Report.pdf',
          path: 'Finance/2026/Q4_Report.pdf',
          isDir: false,
          size: 4096,
          modTime: DateTime(2026, 10, 15, 9, 30),
          remote: 'GoogleDrive',
        ),
        const CloudItem(
          name: '.hidden_secret',
          path: '.hidden_secret',
          isDir: false,
          size: 64,
          remote: 'GoogleDrive',
        ),
        const CloudItem(
          name: 'Design',
          path: 'Projects/Design',
          isDir: true,
          size: 0,
          remote: 'WorkDropbox',
        ),
      ],
    );
  }

  @override
  Future<bool> cancelSearch(String jobId) async {
    cancelledJobIds.add(jobId);
    if (throwOnCancel) {
      throw Exception('Cancel RPC failed');
    }
    return true;
  }

  @override
  Future<void> clearSearch(String jobId) async {
    clearedJobIds.add(jobId);
  }

  @override
  Future<void> deleteFile({
    required String remote,
    required String filePath,
  }) async {
    deletedFiles.add((remote: remote, path: filePath));
  }

  @override
  Future<List<TransferJob>> getAllTransfers() async => [];

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async {
    return const [
      CloudItem(
        name: 'Q4_Report.pdf',
        path: 'Finance/2026/Q4_Report.pdf',
        isDir: false,
        size: 4096,
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCloudAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _FakeCloudAccountsNotifier(this._initial);
  final CloudAccountsState _initial;

  @override
  CloudAccountsState build() => _initial;

  @override
  Future<void> loadRemotes() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsNotifier extends Notifier<AppSettings>
    implements SettingsNotifier {
  _FakeSettingsNotifier(this._initial);
  final AppSettings _initial;

  @override
  AppSettings build() => _initial;

  @override
  Future<void> setShowHiddenFiles(bool show) async {
    state = state.copyWith(showHiddenFiles: show);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SlowFakeFileOpenerService extends FileOpenerService {
  _SlowFakeFileOpenerService({
    required super.rcloneService,
    required this.completer,
  });

  final Completer<void> completer;
  final List<CloudItem> openedItems = [];

  @override
  Future<void> openCloudItem({
    BuildContext? context,
    required CloudItem item,
    String? remote,
    String? currentPath,
    bool forceLocal = false,
  }) {
    openedItems.add(item);
    return completer.future;
  }
}

class _FakeExplorerNotifier extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _FakeExplorerNotifier(this._initial);
  final FileExplorerState _initial;

  @override
  FileExplorerState build() => _initial;

  @override
  void setSearching(bool isSearching) {
    state = state.copyWith(
      isSearching: isSearching,
      searchQuery: isSearching ? state.searchQuery : '',
    );
  }

  @override
  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  @override
  Future<void> openRemote(String remote, {String path = ''}) async {
    state = state.copyWith(currentRemote: remote, currentPath: path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

GoRouter _buildFullRouter() {
  final rootKey = GlobalKey<NavigatorState>();
  final homeKey = GlobalKey<NavigatorState>();
  final explorerKey = GlobalKey<NavigatorState>();
  final syncKey = GlobalKey<NavigatorState>();

  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: '/',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => MainScaffold(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            navigatorKey: homeKey,
            routes: [
              GoRoute(
                path: '/',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: HomeScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: explorerKey,
            routes: [
              GoRoute(
                path: '/explorer',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: FileExplorerScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: syncKey,
            routes: [
              GoRoute(
                path: '/sync',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: SyncRulesScreen()),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        parentNavigatorKey: rootKey,
        builder: (context, state) => const SettingsScreen(),
      ),
    ],
  );
}

void main() {
  group('SearchModels & Presets Unit Tests', () {
    test('SearchStatus.fromString maps all known statuses and defaults unknown to running', () {
      expect(SearchStatus.fromString('running'), SearchStatus.running);
      expect(SearchStatus.fromString('completed'), SearchStatus.completed);
      expect(SearchStatus.fromString('FAILED'), SearchStatus.failed);
      expect(SearchStatus.fromString('Cancelled'), SearchStatus.cancelled);
      expect(SearchStatus.fromString('unexpected'), SearchStatus.running);
      expect(SearchStatus.fromString(null), SearchStatus.running);

      expect(SearchStatus.running.isActive, isTrue);
      expect(SearchStatus.running.isTerminal, isFalse);
      expect(SearchStatus.completed.isTerminal, isTrue);
      expect(SearchStatus.failed.isTerminal, isTrue);
      expect(SearchStatus.cancelled.isTerminal, isTrue);
    });

    test('SearchRequest.toJson conditionally omits empty/null fields and converts timestamps to UTC', () {
      const minimal = SearchRequest(query: 'report');
      final minJson = minimal.toJson();
      expect(minJson.containsKey('base_path'), isFalse);
      expect(minJson.containsKey('extensions'), isFalse);
      expect(minJson.containsKey('modified_after'), isFalse);
      expect(minJson.containsKey('modified_before'), isFalse);
      expect(minJson['remotes'], isEmpty);
      expect(minJson['query'], 'report');
      expect(minJson['min_size'], -1);
      expect(minJson['max_size'], -1);
      expect(minJson['max_depth'], 0);
      expect(minJson['include_dirs'], isTrue);
      expect(minJson['max_results'], 500);

      final after = DateTime.utc(2026, 2, 15);
      final before = DateTime.utc(2026, 12, 31, 23, 59);
      final full = SearchRequest(
        remotes: const ['GoogleDrive'],
        basePath: 'Finance/2026',
        query: 'tax',
        extensions: const ['.pdf'],
        minSize: 1024,
        maxSize: 4096,
        modifiedAfter: after,
        modifiedBefore: before,
        maxDepth: 2,
        includeDirs: false,
        maxResults: 100,
      );
      final fullJson = full.toJson();
      expect(fullJson['base_path'], 'Finance/2026');
      expect(fullJson['extensions'], ['.pdf']);
      expect(fullJson['modified_after'], after.toIso8601String());
      expect(fullJson['modified_before'], before.toIso8601String());
      expect(fullJson['max_depth'], 2);
      expect(fullJson['include_dirs'], isFalse);
      expect(fullJson['max_results'], 100);
    });

    test('SearchJobSnapshot.fromJson and copyWith parse nested items, warnings and error accurately', () {
      final snap = SearchJobSnapshot.fromJson({
        'job_id': 'job_123',
        'status': 'completed',
        'scanned_files': 50,
        'scanned_dirs': 10,
        'current_remote': 'Dropbox',
        'truncated': true,
        'warnings': ['quota limit near'],
        'error': 'partial timeout',
        'results': [
          {
            'name': 'notes.md',
            'path': 'Docs/notes.md',
            'is_dir': false,
            'size': 2048,
            'mod_time': '2026-05-01T12:00:00Z',
            'remote': 'Dropbox',
          },
        ],
      });

      expect(snap.jobId, 'job_123');
      expect(snap.status, SearchStatus.completed);
      expect(snap.scannedFiles, 50);
      expect(snap.scannedDirs, 10);
      expect(snap.currentRemote, 'Dropbox');
      expect(snap.truncated, isTrue);
      expect(snap.warnings, ['quota limit near']);
      expect(snap.error, 'partial timeout');
      expect(snap.results, hasLength(1));
      expect(snap.results.first.name, 'notes.md');
      expect(snap.results.first.path, 'Docs/notes.md');
      expect(snap.results.first.isDir, isFalse);
      expect(snap.results.first.size, 2048);
      expect(snap.results.first.remote, 'Dropbox');
      expect(snap.results.first.modTime, DateTime.utc(2026, 5, 1, 12));

      final copied = snap.copyWith(jobId: 'job_456', truncated: false);
      expect(copied.jobId, 'job_456');
      expect(copied.truncated, isFalse);
      expect(copied.results, hasLength(1));
      expect(copied.warnings, ['quota limit near']);
    });

    test('SearchFileTypePreset and SearchSizePreset define expected extensions and byte bounds', () {
      expect(SearchFileTypePreset.all.extensions, isEmpty);
      expect(SearchFileTypePreset.custom.extensions, isEmpty);
      expect(SearchFileTypePreset.documents.extensions, contains('.pdf'));
      expect(SearchFileTypePreset.images.extensions, contains('.png'));
      expect(SearchFileTypePreset.videos.extensions, contains('.mp4'));
      expect(SearchFileTypePreset.audio.extensions, contains('.mp3'));
      expect(SearchFileTypePreset.archives.extensions, contains('.zip'));

      expect(SearchSizePreset.any.minBytes, -1);
      expect(SearchSizePreset.any.maxBytes, -1);
      expect(SearchSizePreset.under1Mb.minBytes, -1);
      expect(SearchSizePreset.under1Mb.maxBytes, 1024 * 1024);
      expect(SearchSizePreset.from1To100Mb.minBytes, 1024 * 1024);
      expect(SearchSizePreset.from1To100Mb.maxBytes, 100 * 1024 * 1024);
      expect(SearchSizePreset.over100Mb.minBytes, 100 * 1024 * 1024);
      expect(SearchSizePreset.over100Mb.maxBytes, -1);
      expect(SearchSizePreset.over1Gb.minBytes, 1024 * 1024 * 1024);
      expect(SearchSizePreset.over1Gb.maxBytes, -1);
    });
  });

  group('SearchNotifier State & Edge-Case Tests', () {
    test('Tracks settings showHiddenFiles reactively and filters dot-files cleanly', () async {
      final fakeService = _FakeSearchRcloneService();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeService),
          settingsProvider.overrideWith(
            () => _FakeSettingsNotifier(const AppSettings()),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(searchProvider.notifier);
      notifier.setQuery('Q4');
      await notifier.startSearch();

      // Default showHiddenFiles = false hides .hidden_secret
      expect(container.read(searchProvider).results, hasLength(3));
      expect(container.read(searchProvider).visibleResults, hasLength(2));

      // Enabling showHiddenFiles in settings updates searchProvider reactively
      await container.read(settingsProvider.notifier).setShowHiddenFiles(true);
      expect(container.read(searchProvider).showHiddenFiles, isTrue);
      expect(container.read(searchProvider).visibleResults, hasLength(3));
    });

    test('Validates hasActiveFilters, basePath clearing, effectiveIncludeDirs, and empty search guard', () async {
      final fakeService = _FakeSearchRcloneService();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeService),
          settingsProvider.overrideWith(
            () => _FakeSettingsNotifier(const AppSettings()),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(searchProvider.notifier);
      expect(container.read(searchProvider).hasActiveFilters, isFalse);

      // Whitespace-only query with no filters clears without calling startSearch
      notifier.setQuery('   ');
      await notifier.startSearch();
      expect(fakeService.startedRequests, isEmpty);
      expect(container.read(searchProvider).status, isNull);

      // Selected remote sets basePath, selecting null clears basePath
      notifier.setSelectedRemote('GoogleDrive', basePath: 'Docs/2026');
      expect(container.read(searchProvider).selectedRemote, 'GoogleDrive');
      expect(container.read(searchProvider).basePath, 'Docs/2026');
      expect(container.read(searchProvider).hasActiveFilters, isTrue);

      notifier.setSelectedRemote(null);
      expect(container.read(searchProvider).selectedRemote, isNull);
      expect(container.read(searchProvider).basePath, '');

      // Extension filter forces effectiveIncludeDirs = false
      notifier.setIncludeDirs(true);
      notifier.setFileTypePreset(SearchFileTypePreset.documents);
      await notifier.startSearch();
      expect(fakeService.startedRequests.last.extensions, contains('.pdf'));
      expect(fakeService.startedRequests.last.includeDirs, isFalse);

      // Pending global search open flag
      notifier.requestOpenGlobalSearch(remote: 'WorkDropbox');
      expect(container.read(searchProvider).pendingGlobalSearchOpen, isTrue);
      expect(container.read(searchProvider).selectedRemote, 'WorkDropbox');
      notifier.consumeOpenRequest();
      expect(container.read(searchProvider).pendingGlobalSearchOpen, isFalse);
    });

    test('Handles start/poll errors, stopSearch edge cases, stale generation, and dispose cleanup', () async {
      final fakeService = _FakeSearchRcloneService()..throwOnStart = true;
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeService),
          settingsProvider.overrideWith(
            () => _FakeSettingsNotifier(const AppSettings()),
          ),
        ],
      );

      final notifier = container.read(searchProvider.notifier);
      // stopSearch with no active job is a safe no-op
      await notifier.stopSearch();
      expect(container.read(searchProvider).isStarting, isFalse);

      // startSearch error transitions status to failed
      await notifier.startSearch(queryOverride: 'fail_start');
      expect(container.read(searchProvider).status, SearchStatus.failed);
      expect(container.read(searchProvider).error, contains('start failed'));

      // Poll error transitions status to failed
      fakeService
        ..throwOnStart = false
        ..throwOnPoll = true;
      await notifier.startSearch(queryOverride: 'fail_poll');
      expect(container.read(searchProvider).status, SearchStatus.failed);
      expect(container.read(searchProvider).error, contains('Poll RPC'));

      // stopSearch when cancel throws preserves existing partial results and sets cancelled
      fakeService
        ..throwOnPoll = false
        ..stayRunningUntilCancelled = true
        ..throwOnCancel = true;
      await notifier.startSearch(queryOverride: 'cancel_err');
      expect(container.read(searchProvider).results, hasLength(1));
      await notifier.stopSearch();
      expect(container.read(searchProvider).status, SearchStatus.cancelled);
      expect(container.read(searchProvider).results, hasLength(1));

      // Stale generation guard: in-flight startSearch superseded by clearSearch
      fakeService.throwOnCancel = false;
      final slowCompleter = Completer<SearchJobSnapshot>();
      fakeService.delayedStartCompleter = slowCompleter;
      final startFuture = notifier.startSearch(queryOverride: 'stale');
      await Future<void>.delayed(Duration.zero);
      await notifier.clearSearch();
      slowCompleter.complete(
        const SearchJobSnapshot(jobId: 'late_job', status: SearchStatus.running),
      );
      await startFuture;
      expect(fakeService.cancelledJobIds, contains('late_job'));
      expect(fakeService.clearedJobIds, contains('late_job'));
      expect(container.read(searchProvider).activeJobId, isNull);

      // Active running job gets cancelled & cleared on container dispose
      fakeService.delayedStartCompleter = null;
      await notifier.startSearch(queryOverride: 'running_on_dispose');
      final runningJobId = container.read(searchProvider).activeJobId!;
      container.dispose();
      expect(fakeService.cancelledJobIds, contains(runningJobId));
      expect(fakeService.clearedJobIds, contains(runningJobId));
    });
  });

  group('Home & Global Search Widget Integration Tests', () {
    testWidgets(
      'HomeScreen search trigger & Settings navigation layout work end-to-end',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeService = _FakeSearchRcloneService();
        final router = _buildFullRouter();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeService),
              cloudAccountsProvider.overrideWith(
                () => _FakeCloudAccountsNotifier(
                  const CloudAccountsState(
                    remotes: [
                      CloudRemote(
                        name: 'GoogleDrive',
                        type: 'drive',
                        quota: StorageQuota(total: 1000, used: 200, free: 800),
                      ),
                    ],
                  ),
                ),
              ),
              deviceMountsProvider.overrideWith(
                () => _FakeDeviceMountsNotifier(const []),
              ),
              favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(RefreshIndicator), findsNothing);
        final refreshFinder = find.byIcon(Icons.refresh);
        final settingsFinder = find.byKey(const ValueKey('home_settings_button'));
        expect(refreshFinder, findsOneWidget);
        expect(settingsFinder, findsOneWidget);
        expect(
          tester.getTopLeft(settingsFinder).dx,
          greaterThan(tester.getTopLeft(refreshFinder).dx),
        );

        await tester.tap(settingsFinder);
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);
      },
    );

    testWidgets(
      'GlobalSearchView filter popups, custom extensions dialog, truncated banner, warnings, and failure retry work',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 750));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeService = _FakeSearchRcloneService()
          ..scriptedPolls = [
            const SearchJobSnapshot(
              jobId: '',
              status: SearchStatus.completed,
              scannedFiles: 500,
              scannedDirs: 25,
              truncated: true,
              warnings: ['Rate limit on OneDrive'],
              results: [
                CloudItem(
                  name: 'Design',
                  path: 'Projects/Design',
                  isDir: true,
                  size: 0,
                  remote: 'GoogleDrive',
                ),
              ],
            ),
          ];

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeService),
              cloudAccountsProvider.overrideWith(
                () => _FakeCloudAccountsNotifier(
                  const CloudAccountsState(
                    remotes: [CloudRemote(name: 'GoogleDrive', type: 'drive')],
                  ),
                ),
              ),
              fileExplorerProvider.overrideWith(
                () => _FakeExplorerNotifier(
                  const FileExplorerState(currentRemote: 'GoogleDrive'),
                ),
              ),
              settingsProvider.overrideWith(
                () => _FakeSettingsNotifier(
                  const AppSettings(
                    dualPaneEnabled: false,
                    quickPeekEnabledTypes: {},
                  ),
                ),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const MaterialApp(
                  supportedLocales: AppLocalizations.supportedLocales,
                  localizationsDelegates: appLocalizationsDelegates,
                  home: FileExplorerScreen(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.search).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('search_scope_global')));
        await tester.pumpAndSettle();

        final l10n =
            AppLocalizations.of(tester.element(find.byType(FileExplorerScreen)))!;

        Future<void> tapFilterChip(Key key) async {
          final chip = find.descendant(
            of: find.byKey(key),
            matching: find.byType(Chip),
          );
          await tester.ensureVisible(chip);
          await tester.pumpAndSettle();
          await tester.tap(chip);
          await tester.pumpAndSettle();
        }

        // Select cloud scope via multi-select dialog -> size -> depth -> custom extensions dialog
        await tapFilterChip(const ValueKey('global_search_cloud_filter'));
        await tester.tap(find.text('GoogleDrive').last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, l10n.apply));
        await tester.pumpAndSettle();

        await tapFilterChip(const ValueKey('global_search_size_filter'));
        await tester.tap(find.text(l10n.size1To100Mb).last);
        await tester.pumpAndSettle();

        await tapFilterChip(const ValueKey('global_search_depth_filter'));
        await tester.tap(find.text(l10n.depthLevel(2)).last);
        await tester.pumpAndSettle();

        await tapFilterChip(const ValueKey('global_search_type_filter'));
        await tester.tap(find.text(l10n.fileTypeCustom).last);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, 'rs, .TOML; go');
        await tester.tap(find.widgetWithText(FilledButton, l10n.confirm));
        await tester.pumpAndSettle();

        expect(
          fakeService.startedRequests.last.extensions,
          ['.rs', '.toml', '.go'],
        );
        expect(fakeService.startedRequests.last.remotes, ['GoogleDrive']);
        expect(fakeService.startedRequests.last.maxDepth, 2);

        // Truncated banner & expandable warnings tile
        expect(find.byType(MaterialBanner), findsOneWidget);
        expect(find.byType(ExpansionTile), findsOneWidget);
        await tester.tap(find.byType(ExpansionTile));
        await tester.pumpAndSettle();
        expect(find.text('Rate limit on OneDrive'), findsOneWidget);

        // Toggle includeDirs chip triggers search
        final includeDirsChip = find.byKey(
          const ValueKey('global_search_include_dirs_chip'),
        );
        await tester.ensureVisible(includeDirsChip);
        await tester.pumpAndSettle();
        await tester.tap(includeDirsChip);
        await tester.pumpAndSettle();
        expect(container.read(searchProvider).includeDirs, isFalse);

        // Search failure shows ExpandableErrorBox + Retry recovers
        fakeService.throwOnStart = true;
        await tester.tap(find.byKey(const ValueKey('global_search_submit_button')));
        await tester.pumpAndSettle();
        expect(find.byType(ExpandableErrorBox), findsOneWidget);

        fakeService.throwOnStart = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Design'), findsOneWidget);

        // Tapping a directory result navigates explorer into Projects/Design and closes search
        await tester.tap(find.text('Design'));
        await tester.pumpAndSettle();
        expect(container.read(fileExplorerProvider).currentPath, 'Projects/Design');
        expect(container.read(fileExplorerProvider).isSearching, isFalse);
      },
    );

    testWidgets(
      'Popup actions cover Copy, Cut, Open containing folder, Open, and Delete with confirmation dialog',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 750));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final openCompleter = Completer<void>()..complete();
        final fakeService = _FakeSearchRcloneService();
        final fakeOpener = _SlowFakeFileOpenerService(
          rcloneService: fakeService,
          completer: openCompleter,
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeService),
              fileOpenerServiceProvider.overrideWithValue(fakeOpener),
              cloudAccountsProvider.overrideWith(
                () => _FakeCloudAccountsNotifier(
                  const CloudAccountsState(
                    remotes: [
                      CloudRemote(name: 'GoogleDrive', type: 'drive'),
                      CloudRemote(name: 'WorkDropbox', type: 'dropbox'),
                    ],
                  ),
                ),
              ),
              fileExplorerProvider.overrideWith(
                () => _FakeExplorerNotifier(
                  const FileExplorerState(currentRemote: 'GoogleDrive'),
                ),
              ),
              settingsProvider.overrideWith(
                () => _FakeSettingsNotifier(
                  const AppSettings(
                    dualPaneEnabled: false,
                    quickPeekEnabledTypes: {},
                  ),
                ),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const MaterialApp(
                  supportedLocales: AppLocalizations.supportedLocales,
                  localizationsDelegates: appLocalizationsDelegates,
                  home: FileExplorerScreen(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.search).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('search_scope_global')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('explorer_search_field')),
          'Q4_Report',
        );
        await tester.tap(find.byKey(const ValueKey('global_search_submit_button')));
        await tester.pumpAndSettle();

        final l10n =
            AppLocalizations.of(tester.element(find.byType(FileExplorerScreen)))!;

        // Cut sets clipboard with isCut = true
        await tester.tap(find.byTooltip('Options for Q4_Report.pdf'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.cut));
        await tester.pumpAndSettle();
        expect(container.read(clipboardProvider).hasItem, isTrue);
        expect(container.read(clipboardProvider).isCut, isTrue);
        expect(container.read(clipboardProvider).sourceRemote, 'GoogleDrive');

        // Popup 'Open' delegates to FileOpenerService
        await tester.tap(find.byTooltip('Options for Q4_Report.pdf'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(fakeOpener.openedItems.map((e) => e.name), ['Q4_Report.pdf']);

        // Confirm delete dialog: Cancel keeps item, Delete removes it
        await tester.tap(find.byTooltip('Options for Q4_Report.pdf'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(fakeService.deletedFiles, isEmpty);
        expect(find.text('Q4_Report.pdf'), findsOneWidget);

        await tester.tap(find.byTooltip('Options for Q4_Report.pdf'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(
          fakeService.deletedFiles,
          contains((remote: 'GoogleDrive', path: 'Finance/2026/Q4_Report.pdf')),
        );
        expect(find.text('Q4_Report.pdf'), findsNothing);

        // Open containing folder icon navigates & clears search mode
        await tester.tap(find.byTooltip('Open folder in Explorer'));
        await tester.pumpAndSettle();
        expect(container.read(fileExplorerProvider).currentRemote, 'WorkDropbox');
        expect(container.read(fileExplorerProvider).currentPath, 'Projects');
        expect(container.read(fileExplorerProvider).isSearching, isFalse);
      },
    );

    testWidgets(
      'Tapping a remote file in Global Search shows AlertDialog CircularProgressIndicator while opening and dismisses on completion',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final openCompleter = Completer<void>();
        final fakeService = _FakeSearchRcloneService()
          ..scriptedPolls = [
            const SearchJobSnapshot(
              jobId: '',
              status: SearchStatus.completed,
              scannedFiles: 3,
              scannedDirs: 1,
              results: [
                CloudItem(
                  name: 'manual.pdf',
                  path: 'Docs/manual.pdf',
                  isDir: false,
                  size: 1024,
                  remote: 'GoogleDrive',
                ),
              ],
            ),
          ];
        final fakeOpener = _SlowFakeFileOpenerService(
          rcloneService: fakeService,
          completer: openCompleter,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeService),
              fileOpenerServiceProvider.overrideWithValue(fakeOpener),
              cloudAccountsProvider.overrideWith(
                () => _FakeCloudAccountsNotifier(
                  const CloudAccountsState(
                    remotes: [CloudRemote(name: 'GoogleDrive', type: 'drive')],
                  ),
                ),
              ),
              fileExplorerProvider.overrideWith(
                () => _FakeExplorerNotifier(
                  const FileExplorerState(currentRemote: 'GoogleDrive'),
                ),
              ),
              settingsProvider.overrideWith(
                () => _FakeSettingsNotifier(
                  const AppSettings(
                    dualPaneEnabled: false,
                    quickPeekEnabledTypes: {},
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: FileExplorerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.search).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('search_scope_global')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('explorer_search_field')),
          'manual',
        );
        await tester.tap(find.byKey(const ValueKey('global_search_submit_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('manual.pdf'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final dialogSpinner = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(CircularProgressIndicator),
        );
        expect(dialogSpinner, findsOneWidget);

        openCompleter.complete();
        await tester.pumpAndSettle();
        expect(dialogSpinner, findsNothing);
      },
    );

    testWidgets(
      'GlobalSearchView supports multi-select drives including Device Disks and shows friendly labels',
      (tester) async {
        final fakeService = _FakeSearchRcloneService();
        const ssdMount = DeviceMount(
          id: '/run/media/system/SSD500',
          remoteName: '${kDeviceMountRemotePrefix}ssd500',
          label: 'SSD500',
          mountPath: '/run/media/system/SSD500',
          kind: DeviceMountKind.ssd,
        );
        fakeService.scriptedPolls = const [
          SearchJobSnapshot(
            jobId: 'search_multi',
            status: SearchStatus.completed,
            scannedFiles: 12,
            scannedDirs: 3,
            results: [
              CloudItem(
                name: 'project.zip',
                path: 'Backups/project.zip',
                isDir: false,
                size: 4096,
                remote: '${kDeviceMountRemotePrefix}ssd500',
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeService),
              cloudAccountsProvider.overrideWith(
                () => _FakeCloudAccountsNotifier(
                  const CloudAccountsState(
                    remotes: [
                      CloudRemote(name: 'GoogleDrive', type: 'drive'),
                    ],
                  ),
                ),
              ),
              deviceMountsProvider.overrideWith(
                () => _FakeDeviceMountsNotifier([ssdMount]),
              ),
              settingsProvider.overrideWith(
                () => SettingsNotifier(
                  const AppSettings(dualPaneMode: DualPaneMode.off),
                ),
              ),
            ],
            child: const MaterialApp(
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: FileExplorerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = AppLocalizations.of(tester.element(find.byType(FileExplorerScreen)))!;

        // Open Search -> switch to Global Search
        await tester.tap(find.byIcon(Icons.search).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('search_scope_global')));
        await tester.pumpAndSettle();

        // Open drive selector dialog and select BOTH GoogleDrive and SSD500
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('global_search_cloud_filter')),
            matching: find.byType(Chip),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(l10n.deviceDisksSection), findsOneWidget);
        await tester.tap(find.text('GoogleDrive').last);
        await tester.tap(find.text('SSD500').last);
        await tester.tap(find.widgetWithText(FilledButton, l10n.apply));
        await tester.pumpAndSettle();

        // Chip reflects multi-selection count ("2 drives")
        expect(find.text(l10n.selectedDrivesCount(2)), findsOneWidget);

        // Submit search and verify both cloud & mount IDs are sent
        await tester.enterText(
          find.byKey(const ValueKey('explorer_search_field')),
          'project',
        );
        await tester.tap(find.byKey(const ValueKey('global_search_submit_button')));
        await tester.pumpAndSettle();

        expect(
          fakeService.startedRequests.last.remotes,
          containsAll(['GoogleDrive', '${kDeviceMountRemotePrefix}ssd500']),
        );
        // Result badge displays friendly "SSD500" label instead of raw mount ID
        expect(find.text('SSD500'), findsOneWidget);
        expect(find.text('${kDeviceMountRemotePrefix}ssd500'), findsNothing);
      },
    );
  });
}

class _FakeDeviceMountsNotifier extends Notifier<DeviceMountsState>
    implements DeviceMountsNotifier {
  _FakeDeviceMountsNotifier(this._mounts);
  final List<DeviceMount> _mounts;

  @override
  DeviceMountsState build() => DeviceMountsState(mounts: _mounts);

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
