import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/providers/clipboard_provider.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/screens/main_scaffold.dart';
import 'package:unifycloud/src/ui/screens/sync_rules_screen.dart';

class _FakeRcloneService extends Fake implements RcloneService {
  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async {
    return const [
      CloudItem(name: 'Sub', path: 'Sub', isDir: true, size: 0),
      CloudItem(name: 'doc.txt', path: 'doc.txt', isDir: false, size: 128),
    ];
  }
}

class _TestFileExplorerNotifier extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _TestFileExplorerNotifier(this._initial);
  final FileExplorerState _initial;
  int navigateUpCount = 0;

  @override
  FileExplorerState build() => _initial;

  @override
  Future<void> navigateUp() async {
    navigateUpCount++;
    if (state.currentPath.isEmpty) return;
    final parts = state.currentPath.split('/')..removeLast();
    state = state.copyWith(currentPath: parts.join('/'));
  }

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
  void enterSelectionMode() {
    state = state.copyWith(selectionModeActive: true, selectedPaths: const {});
  }

  @override
  void toggleSelection(String path) {
    final next = Set<String>.from(state.selectedPaths);
    if (!next.remove(path)) next.add(path);
    state = state.copyWith(selectedPaths: next);
  }

  @override
  void clearSelection() {
    state = state.copyWith(selectionModeActive: false, selectedPaths: const {});
  }

  @override
  void setViewMode(FileViewMode mode) {
    state = state.copyWith(viewMode: mode);
  }

  @override
  void setSortMode(FileSortMode mode) {
    state = state.copyWith(sortMode: mode);
  }

  @override
  Future<void> openRemote(String remote, {String path = ''}) async {
    state = state.copyWith(
      currentRemote: remote,
      currentPath: path,
      isSearching: false,
      searchQuery: '',
      selectionModeActive: false,
      selectedPaths: const {},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestCloudAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _TestCloudAccountsNotifier(this._initial);
  final CloudAccountsState _initial;

  @override
  CloudAccountsState build() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

GoRouter _buildTestRouter({String initialLocation = '/explorer'}) {
  final rootKey = GlobalKey<NavigatorState>();
  final homeKey = GlobalKey<NavigatorState>();
  final explorerKey = GlobalKey<NavigatorState>();
  final syncKey = GlobalKey<NavigatorState>();

  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation,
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
    ],
  );
}

void main() {
  const sampleItems = [
    CloudItem(name: 'Photos', path: 'Photos', isDir: true, size: 0),
    CloudItem(name: 'notes.txt', path: 'notes.txt', isDir: false, size: 512),
  ];

  group('Explore Back Button, Compact Menu & Long-Press Tests', () {
    test('setSearching and enterSelectionMode manage clean state transitions',
        () async {
      final container = ProviderContainer(
        overrides: [rcloneServiceProvider.overrideWithValue(_FakeRcloneService())],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileExplorerProvider.notifier);
      await notifier.openRemote('Drive');

      notifier.setSearching(true);
      notifier.setSearchQuery('doc');
      expect(container.read(fileExplorerProvider).isSearching, isTrue);
      expect(container.read(fileExplorerProvider).searchQuery, 'doc');

      notifier.setSearching(false);
      expect(container.read(fileExplorerProvider).isSearching, isFalse);
      expect(container.read(fileExplorerProvider).searchQuery, isEmpty);

      notifier.enterSelectionMode();
      expect(container.read(fileExplorerProvider).isSelectionMode, isTrue);
      expect(container.read(fileExplorerProvider).selectedCount, 0);
      notifier.clearSelection();
      expect(container.read(fileExplorerProvider).isSelectionMode, isFalse);
    });

    testWidgets(
        'System back protects root, handles search/selection on primary & secondary panes and nested nav on primary',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final primary = _TestFileExplorerNotifier(
        const FileExplorerState(
          currentRemote: 'Drive',
          currentPath: 'Work/2026',
          items: sampleItems,
          isSearching: true,
          searchQuery: 'notes',
          selectionModeActive: true,
          selectedPaths: {'notes.txt'},
        ),
      );
      final secondary = _TestFileExplorerNotifier(
        const FileExplorerState(
          currentRemote: 'OneDrive',
          currentPath: 'Backup/Sub',
          items: sampleItems,
          isSearching: true,
          searchQuery: 'sub',
          selectionModeActive: true,
          selectedPaths: {'notes.txt'},
        ),
      );
      final router = _buildTestRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fileExplorerProvider.overrideWith(() => primary),
            secondaryFileExplorerProvider.overrideWith(() => secondary),
            cloudAccountsProvider.overrideWith(
              () => _TestCloudAccountsNotifier(
                const CloudAccountsState(
                  remotes: [
                    CloudRemote(name: 'Drive', type: 'drive'),
                    CloudRemote(name: 'OneDrive', type: 'onedrive'),
                  ],
                ),
              ),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1st back closes primary selection first
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(primary.state.isSelectionMode, isFalse);

      // 2nd back closes primary search before touching secondary pane
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(primary.state.isSearching, isFalse);

      // 3rd & 4th back clear secondary selection and secondary search
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(secondary.state.isSelectionMode, isFalse);

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(secondary.state.isSearching, isFalse);

      // 5th & 6th back navigate up nested primary folders to root
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(primary.state.currentPath, 'Work');

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(primary.state.currentPath, '');

      // At primary root, back stays on FileExplorerScreen instead of exiting
      final beforeCount = primary.navigateUpCount + secondary.navigateUpCount;
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(primary.navigateUpCount + secondary.navigateUpCount, beforeCount);
      expect(find.byType(FileExplorerScreen), findsOneWidget);
    });

    testWidgets(
        'System back on Sync tab navigates to Home tab and never exits app from Home',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = _buildTestRouter(initialLocation: '/sync');
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudAccountsProvider.overrideWith(
              () => _TestCloudAccountsNotifier(const CloudAccountsState()),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SyncRulesScreen), findsOneWidget);

      // Back from Sync moves to Home tab instead of exiting
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);

      // Repeated Back on Home is absorbed and never exits the app
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets(
        'Compact width collapses toolbar into overflow menu with select/view actions',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 750));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final explorer = _TestFileExplorerNotifier(
        const FileExplorerState(
          currentRemote: 'Drive',
          items: sampleItems,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fileExplorerProvider.overrideWith(() => explorer),
            cloudAccountsProvider.overrideWith(
              () => _TestCloudAccountsNotifier(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'Drive', type: 'drive')],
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

      final l10n = AppLocalizations.of(
        tester.element(find.byType(FileExplorerScreen)),
      )!;

      // Overflow menu icon visible in compact toolbar
      await tester.tap(find.byTooltip(l10n.moreOptions));
      await tester.pumpAndSettle();
      expect(find.text(l10n.multiSelection), findsOneWidget);
      await tester.tap(find.text(l10n.multiSelection));
      await tester.pumpAndSettle();

      expect(explorer.state.isSelectionMode, isTrue);
    });

    testWidgets(
        'LongPressAction contextMenu, cut, and select behave as configured',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      late _TestFileExplorerNotifier explorer;
      late ProviderContainer container;

      Widget buildApp(LongPressAction action) {
        explorer = _TestFileExplorerNotifier(
          const FileExplorerState(
            currentRemote: 'Drive',
            items: sampleItems,
          ),
        );
        return ProviderScope(
          key: UniqueKey(),
          overrides: [
            settingsProvider.overrideWith(
              () => SettingsNotifier(AppSettings(longPressAction: action)),
            ),
            fileExplorerProvider.overrideWith(() => explorer),
            cloudAccountsProvider.overrideWith(
              () => _TestCloudAccountsNotifier(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'Drive', type: 'drive')],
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
        );
      }

      // contextMenu opens popup
      await tester.pumpWidget(buildApp(LongPressAction.contextMenu));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('notes.txt'));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      // cut copies to clipboard with isCut = true
      await tester.pumpWidget(buildApp(LongPressAction.cut));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('notes.txt'));
      await tester.pumpAndSettle();
      expect(container.read(clipboardProvider).hasItem, isTrue);
      expect(container.read(clipboardProvider).isCut, isTrue);

      // select toggles selection mode
      await tester.pumpWidget(buildApp(LongPressAction.select));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('notes.txt'));
      await tester.pumpAndSettle();
      expect(explorer.state.isSelectionMode, isTrue);
      expect(explorer.state.selectedPaths, contains('notes.txt'));
    });
  });
}
