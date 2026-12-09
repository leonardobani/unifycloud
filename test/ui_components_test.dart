import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/favorite_item.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/add_cloud_screen.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/widgets/file_type_icon.dart';
import 'package:unifycloud/src/ui/widgets/unify_cloud_logo.dart';

class _ExternalOpenSettingsNotifier extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(quickPeekEnabledTypes: {});
}

class _CloudAccountsRecorder extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _CloudAccountsRecorder(this._initial);
  final CloudAccountsState _initial;
  int loadRemotesCalls = 0;
  final List<String> deletedRemotes = [];

  @override
  CloudAccountsState build() => _initial;

  @override
  Future<void> loadRemotes() async {
    loadRemotesCalls++;
  }

  @override
  Future<void> deleteRemote(String name) async {
    deletedRemotes.add(name);
    state = state.copyWith(
      remotes: state.remotes.where((r) => r.name != name).toList(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FavoritesRecorder extends FavoritesNotifier {
  _FavoritesRecorder(super.initial);
  final List<String> removedRemotes = [];

  @override
  Future<void> removeByRemote(String remote) async {
    removedRemotes.add(remote);
    await super.removeByRemote(remote);
  }
}

class _ExplorerRecorder extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _ExplorerRecorder(this._initial);
  final FileExplorerState _initial;
  final List<({String remote, String path})> openedRemotes = [];

  @override
  FileExplorerState build() => _initial;

  @override
  Future<void> openRemote(String remote, {String path = ''}) async {
    openedRemotes.add((remote: remote, path: path));
    state = state.copyWith(currentRemote: remote, currentPath: path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFileOpener extends Fake implements FileOpenerService {
  final List<({String? remote, String itemPath})> openCalls = [];

  @override
  Future<void> openCloudItem({
    BuildContext? context,
    required CloudItem item,
    String? remote,
    String? currentPath,
    bool forceLocal = false,
  }) async {
    openCalls.add((remote: remote, itemPath: item.path));
  }
}

class _DummyRclone extends Fake implements RcloneService {}

void main() {
  group('FileTypeIcon Complete Category & Custom Size Tests', () {
    testWidgets('Renders distinct icon and color for every extension category and respects size',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Wrap(
              children: [
                FileTypeIcon(fileName: 'MyFolder', isDir: true, size: 32),
                FileTypeIcon(fileName: 'PHOTO.PNG', isDir: false, size: 28),
                FileTypeIcon(fileName: 'clip.mp4', isDir: false),
                FileTypeIcon(fileName: 'song.flac', isDir: false),
                FileTypeIcon(fileName: 'doc.pdf', isDir: false),
                FileTypeIcon(fileName: 'notes.md', isDir: false),
                FileTypeIcon(fileName: 'budget.xlsx', isDir: false),
                FileTypeIcon(fileName: 'deck.pptx', isDir: false),
                FileTypeIcon(fileName: 'bundle.tar.gz', isDir: false),
                FileTypeIcon(fileName: 'main.dart', isDir: false),
                FileTypeIcon(fileName: 'raw.unknown', isDir: false),
              ],
            ),
          ),
        ),
      );

      final expected = <(IconData, Color?, double)>[
        (Icons.folder_rounded, Colors.amber.shade600, 32),
        (Icons.image_outlined, Colors.teal, 28),
        (Icons.movie_outlined, Colors.purple.shade300, 24),
        (Icons.audiotrack_outlined, Colors.pink.shade300, 24),
        (Icons.picture_as_pdf_outlined, Colors.red.shade400, 24),
        (Icons.article_outlined, Colors.blue.shade400, 24),
        (Icons.table_chart_outlined, Colors.green.shade500, 24),
        (Icons.slideshow_outlined, Colors.orange.shade400, 24),
        (Icons.folder_zip_outlined, Colors.deepOrange.shade300, 24),
        (Icons.code_outlined, Colors.cyan.shade400, 24),
        (Icons.insert_drive_file_outlined, null, 24),
      ];

      for (final (iconData, expectedColor, expectedSize) in expected) {
        final widget = tester.widget<Icon>(find.byIcon(iconData));
        expect(widget.size, expectedSize);
        if (expectedColor != null) {
          expect(widget.color, expectedColor);
        }
      }
    });
  });

  group('HomeScreen Cards, Vaults, Favorites & Disconnect Tests', () {
    testWidgets(
        'HomeScreen renders E2E crypt badge, favorites navigation/unpin/offline guard, Connect Cloud & Delete + removeByRemote',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final accounts = _CloudAccountsRecorder(
        const CloudAccountsState(
          remotes: [
            CloudRemote(
              name: 'MyDrive',
              type: 'drive',
              quota: StorageQuota(total: 1000000, used: 250000, free: 750000),
            ),
            CloudRemote(
              name: 'SecretVault',
              type: 'crypt',
              remote: 'MyDrive:vault',
            ),
          ],
        ),
      );
      final favs = _FavoritesRecorder([
        FavoriteItem(
          remote: 'MyDrive',
          path: 'Docs/budget.pdf',
          name: 'budget.pdf',
          isDir: false,
          size: 1024,
          pinnedAt: DateTime(2026, 11, 27),
        ),
        FavoriteItem(
          remote: 'MyDrive',
          path: 'Projects',
          name: 'Projects',
          isDir: true,
          pinnedAt: DateTime(2026, 11, 27),
        ),
        FavoriteItem(
          remote: 'OfflineCloud',
          path: 'offline.txt',
          name: 'offline.txt',
          isDir: false,
          pinnedAt: DateTime(2026, 11, 27),
        ),
      ]);
      final explorer = _ExplorerRecorder(const FileExplorerState());
      final opener = _FakeFileOpener();

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
          GoRoute(
            path: '/explorer',
            builder: (_, _) => const Scaffold(body: Text('ExplorerDestination')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(_DummyRclone()),
            fileOpenerServiceProvider.overrideWithValue(opener),
            cloudAccountsProvider.overrideWith(() => accounts),
            favoritesProvider.overrideWith(() => favs),
            fileExplorerProvider.overrideWith(() => explorer),
            settingsProvider.overrideWith(
              () => _ExternalOpenSettingsNotifier(),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(HomeScreen)),
      )!;

      expect(find.byType(UnifyCloudLogo), findsOneWidget);
      expect(find.text('E2E'), findsOneWidget);
      expect(find.text(l10n.vaultOnRemote('MYDRIVE:VAULT')), findsOneWidget);

      // Refresh icon triggers loadRemotes
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(accounts.loadRemotesCalls, 1);

      // Connect New Cloud button opens full-screen AddCloudScreen
      await tester.tap(find.text(l10n.connectNewCloud));
      await tester.pumpAndSettle();
      expect(find.byType(AddCloudScreen), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // Card 3-dots -> Create Vault opens AddCloudScreen preconfigured as crypt
      final cardMenus = find.byIcon(Icons.more_vert);
      expect(cardMenus, findsNWidgets(2));
      await tester.tap(cardMenus.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.createVaultHere));
      await tester.pumpAndSettle();
      expect(find.byType(AddCloudScreen), findsOneWidget);
      expect(find.text('MyDrive (drive)'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // Card 3-dots -> Disconnect deletes remote AND removes its favorites
      await tester.tap(cardMenus.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.disconnect));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, l10n.disconnect));
      await tester.pumpAndSettle();
      expect(accounts.deletedRemotes, ['SecretVault']);
      expect(favs.removedRemotes, ['SecretVault']);

      // Disconnected favorite shows remoteNotConnected SnackBar
      await tester.tap(find.text('offline.txt'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.remoteNotConnected('OfflineCloud')), findsOneWidget);

      // Tapping connected file favorite opens it via FileOpenerService
      await tester.tap(find.text('budget.pdf'));
      await tester.pumpAndSettle();
      expect(
        opener.openCalls,
        [(remote: 'MyDrive', itemPath: 'Docs/budget.pdf')],
      );

      // Long-pressing file favorite navigates to containing folder in Explorer
      await tester.longPress(find.text('budget.pdf'));
      await tester.pumpAndSettle();
      expect(explorer.openedRemotes.last, (remote: 'MyDrive', path: 'Docs'));
      expect(find.text('ExplorerDestination'), findsOneWidget);
    });

    testWidgets('FileExplorerScreen renders item cards, 3-dots menu and loading indicator',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsRecorder(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
                ),
              ),
            ),
            fileExplorerProvider.overrideWith(
              () => _ExplorerRecorder(
                const FileExplorerState(
                  currentRemote: 'GoogleDrive',
                  isLoading: true,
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
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Loading files from GoogleDrive...'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsRecorder(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
                ),
              ),
            ),
            fileExplorerProvider.overrideWith(
              () => _ExplorerRecorder(
                FileExplorerState(
                  currentRemote: 'MyDrive',
                  currentPath: 'Docs',
                  items: [
                    const CloudItem(
                      name: 'Subfolder',
                      path: 'Docs/Subfolder',
                      isDir: true,
                      size: 0,
                    ),
                    CloudItem(
                      name: 'report.pdf',
                      path: 'Docs/report.pdf',
                      isDir: false,
                      size: 2048,
                      modTime: DateTime(2026, 9, 14),
                    ),
                  ],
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

      await tester.tap(find.byIcon(Icons.more_vert).at(1));
      await tester.pumpAndSettle();
      expect(find.text('Download to local'), findsOneWidget);
      expect(find.text('Pin to Home'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Cut (Move)'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Copy path'), findsOneWidget);
      expect(find.text('Information'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });
  });
}
