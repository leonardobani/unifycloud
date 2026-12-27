import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/device_mount.dart';
import 'package:unifycloud/src/models/favorite_item.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';
import 'package:unifycloud/src/ui/screens/add_cloud_screen.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/widgets/commander_action_bar.dart';
import 'package:unifycloud/src/ui/widgets/file_type_icon.dart';
import 'package:unifycloud/src/ui/widgets/unify_cloud_logo.dart';

class _ExternalOpenSettingsNotifier extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(
        quickPeekEnabledTypes: {},
        dualPaneMode: DualPaneMode.off,
      );
}

class _LandscapeDualPaneSettingsNotifier extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(
        quickPeekEnabledTypes: {},
        dualPaneMode: DualPaneMode.landscapeOnly,
      );
}

class _ControllableMountsNotifier extends Notifier<DeviceMountsState>
    implements DeviceMountsNotifier {
  _ControllableMountsNotifier(this._initial);
  final DeviceMountsState _initial;
  int refreshCalls = 0;

  @override
  DeviceMountsState build() => _initial;

  void updateState(DeviceMountsState next) {
    state = next;
  }

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
    await ref.read(favoritesProvider.notifier).removeByRemote(name);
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
              _ExternalOpenSettingsNotifier.new,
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

      expect(find.byType(UnifyCloudLogo), findsNothing);
      expect(find.text(l10n.appTitle), findsOneWidget);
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
            settingsProvider.overrideWith(_ExternalOpenSettingsNotifier.new),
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
            settingsProvider.overrideWith(_ExternalOpenSettingsNotifier.new),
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

    testWidgets(
        'FileExplorerScreen isolates Left/Right loading states in landscape Dual-Pane and collapses below 600px width floor',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsRecorder(
                const CloudAccountsState(
                  remotes: [
                    CloudRemote(name: 'GoogleDrive', type: 'drive'),
                    CloudRemote(name: 'Nextcloud', type: 'webdav'),
                  ],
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
            secondaryFileExplorerProvider.overrideWith(
              () => _ExplorerRecorder(
                const FileExplorerState(
                  currentRemote: 'Nextcloud',
                  items: [
                    CloudItem(
                      name: 'ready.txt',
                      path: 'ready.txt',
                      isDir: false,
                      size: 128,
                    ),
                  ],
                ),
              ),
            ),
            settingsProvider.overrideWith(
              _LandscapeDualPaneSettingsNotifier.new,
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

      // 800x600 landscape (>= 600px): Commander Mode active, Left loading, Right settled
      expect(find.byType(CommanderActionBar), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Loading files from GoogleDrive...'), findsOneWidget);
      expect(find.text('ready.txt'), findsOneWidget);

      // Resize to 520x400 (still landscape, but < 600px safe width floor) -> collapses to single pane
      await tester.binding.setSurfaceSize(const Size(520, 400));
      await tester.pump();
      expect(find.byType(CommanderActionBar), findsNothing);
      expect(find.text('ready.txt'), findsNothing);
      expect(find.text('Loading files from GoogleDrive...'), findsOneWidget);
    });

    testWidgets(
        'HomeScreen Device Disks refresh button transitions cleanly across loading, empty, and populated mount states',
        (tester) async {
      final mountsNotifier = _ControllableMountsNotifier(
        const DeviceMountsState(isLoading: true),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsRecorder(const CloudAccountsState()),
            ),
            deviceMountsProvider.overrideWith(() => mountsNotifier),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: HomeScreen(),
          ),
        ),
      );
      await tester.pump();
      // Scroll lazy ListView down so _DeviceDisksSection is built inside the 800x600 viewport
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pump();

      final refreshBtnFinder =
          find.byKey(const ValueKey('home_refresh_device_disks_button'));
      expect(refreshBtnFinder, findsOneWidget);
      // While loading: button shows inline spinner and does not display empty-state card yet
      expect(
        find.descendant(
          of: refreshBtnFinder,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      // Transition to settled empty state -> pumpAndSettle completes cleanly and tap triggers refresh()
      mountsNotifier.updateState(const DeviceMountsState());
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: refreshBtnFinder,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );

      await tester.ensureVisible(refreshBtnFinder);
      await tester.pumpAndSettle();
      await tester.tap(refreshBtnFinder);
      await tester.pumpAndSettle();
      expect(mountsNotifier.refreshCalls, 1);

      // Transition to populated mount card
      mountsNotifier.updateState(
        const DeviceMountsState(
          mounts: [
            DeviceMount(
              id: 'nvme_data',
              remoteName: '__mount_nvme_data',
              label: 'NVMe Scratch',
              mountPath: '/mnt/nvme_scratch',
              kind: DeviceMountKind.ssd,
              quota: StorageQuota(total: 1000, used: 250, free: 750),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Device Disks (1)'), findsOneWidget);
      expect(find.text('NVMe Scratch'), findsOneWidget);
    });

    test(
        'Real CloudAccountsNotifier.deleteRemote prunes favorites, search overrides, and resets viewing panes',
        () async {
      final deletedInBackend = <String>[];
      final fakeRclone = _DeleteLifecycleFakeRclone(deletedInBackend);
      final fakeSecure = _NoopSecureConfigService();
      final memStorage = _InMemoryFlutterSecureStorage();

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          secureConfigServiceProvider.overrideWithValue(fakeSecure),
          settingsStorageProvider.overrideWithValue(memStorage),
          favoritesProvider.overrideWith(
            () => _FavoritesRecorder([
              FavoriteItem(
                remote: 'SecretVault',
                path: 'Private/tax.pdf',
                name: 'tax.pdf',
                isDir: false,
                pinnedAt: DateTime.utc(2026, 12, 2),
              ),
              FavoriteItem(
                remote: 'MyDrive',
                path: 'Docs/keep.pdf',
                name: 'keep.pdf',
                isDir: false,
                pinnedAt: DateTime.utc(2026, 12, 3),
              ),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Seed per-drive + shared search overrides for SecretVault and open it in primary pane
      await container
          .read(settingsProvider.notifier)
          .setDefaultSearchScope(
        driveOverrides: {
          'SecretVault': true,
          '__uc_shared__:SecretVault': false,
          'MyDrive': true,
        },
      );
      await container
          .read(fileExplorerProvider.notifier)
          .openRemote('SecretVault');
      await container
          .read(secondaryFileExplorerProvider.notifier)
          .openRemote('MyDrive');

      expect(
        container
            .read(settingsProvider)
            .searchDefaultDriveOverrides['SecretVault'],
        isTrue,
      );
      expect(
        container.read(fileExplorerProvider).currentRemote,
        'SecretVault',
      );

      await container
          .read(cloudAccountsProvider.notifier)
          .deleteRemote('SecretVault');

      expect(deletedInBackend, ['SecretVault']);
      expect(
        container.read(favoritesProvider).map((f) => f.remote).toList(),
        ['MyDrive'],
      );
      final remainingOverrides =
          container.read(settingsProvider).searchDefaultDriveOverrides;
      expect(remainingOverrides.containsKey('SecretVault'), isFalse);
      expect(
        remainingOverrides.containsKey('__uc_shared__:SecretVault'),
        isFalse,
      );
      expect(remainingOverrides['MyDrive'], isTrue);
      expect(container.read(fileExplorerProvider).currentRemote, isNull);
      expect(
        container.read(secondaryFileExplorerProvider).currentRemote,
        'MyDrive',
      );
    });
  });
}

class _DeleteLifecycleFakeRclone extends Fake implements RcloneService {
  _DeleteLifecycleFakeRclone(this.deleted);
  final List<String> deleted;

  @override
  Future<void> deleteRemote(String remoteName) async {
    deleted.add(remoteName);
  }

  @override
  Future<String> exportConfigInMemory() async => '';

  @override
  Future<List<CloudRemote>> listRemotes() async => const [
        CloudRemote(name: 'MyDrive', type: 'drive'),
      ];

  @override
  Future<StorageQuota> getRemoteAbout(String remote) async =>
      const StorageQuota();

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async =>
      const [];
}

class _NoopSecureConfigService extends Fake implements SecureConfigService {
  @override
  Future<String?> loadEncryptedConfig() async => null;

  @override
  Future<void> saveEncryptedConfig(String configContent) async {}
}

class _InMemoryFlutterSecureStorage extends Fake
    implements FlutterSecureStorage {
  final Map<String, String> _map = {};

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
      _map[key];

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
      _map.remove(key);
    } else {
      _map[key] = value;
    }
  }
}
