import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/app_localizations.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/device_mount.dart';
import 'package:unifycloud/src/models/drive_section.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/shared_models.dart';
import 'package:unifycloud/src/models/trash_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/widgets/file_explorer_pane_view.dart';

class _InMemoryStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> data = {};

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
      data[key];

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
      data.remove(key);
    } else {
      data[key] = value;
    }
  }
}

class _FakeCloudAccountsNotifier extends CloudAccountsNotifier {
  _FakeCloudAccountsNotifier(this._initial);
  final CloudAccountsState _initial;
  final List<Set<String>> refreshedQuotaCalls = [];

  @override
  CloudAccountsState build() => _initial;

  @override
  Future<void> loadRemotes({bool fetchQuotas = true}) async {}

  @override
  Future<void> refreshQuotasForRemotes(Iterable<String> remoteNames) async {
    refreshedQuotaCalls.add(remoteNames.toSet());
  }
}

class _FakeDeviceMountsNotifier extends DeviceMountsNotifier {
  _FakeDeviceMountsNotifier([this._mounts = const []]);
  final List<DeviceMount> _mounts;

  @override
  DeviceMountsState build() => DeviceMountsState(mounts: _mounts);

  @override
  Future<void> refresh() async {}
}

class _FakeTrashRcloneService extends Fake implements RcloneService {
  final Map<String, List<CloudItem>> listings = {};
  final Map<String, SharedListResult> sharedListings = {};
  final Map<String, TrashListResult> trashListings = {};

  int listDirectoryCalls = 0;
  int listTrashCalls = 0;
  final List<({String remote, String entryId, String originalPath})> restoreCalls = [];
  final List<({String remote, String entryId})> deleteTrashCalls = [];
  final List<String> emptyTrashCalls = [];
  final List<({String remote, String path})> deleteFileCalls = [];

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
    int priority = ListDirectoryPriority.foreground,
  }) async {
    listDirectoryCalls++;
    return List<CloudItem>.from(listings['$remote:$path'] ?? const []);
  }

  @override
  Future<SharedListResult> listSharedWithMe({
    required String remote,
    String folderId = '',
    String remoteDriveId = '',
    String folderPath = '',
    int priority = ListDirectoryPriority.foreground,
  }) async {
    final base = SharedRemoteKey.baseRemote(remote);
    final key = '$base|$folderId|$remoteDriveId|$folderPath';
    return sharedListings[key] ?? const SharedListResult();
  }

  @override
  Future<TrashListResult> listTrash({
    required String remote,
    int priority = ListDirectoryPriority.foreground,
  }) async {
    listTrashCalls++;
    final base = TrashRemoteKey.baseRemote(remote);
    return trashListings[base] ?? const TrashListResult();
  }

  @override
  Future<void> restoreTrashItem({
    required String remote,
    required String itemId,
    String originalPath = '',
  }) async {
    final base = TrashRemoteKey.baseRemote(remote);
    restoreCalls.add((remote: base, entryId: itemId, originalPath: originalPath));
    final current = trashListings[base];
    if (current != null) {
      trashListings[base] = TrashListResult(
        items: current.items.where((i) => i.id != itemId).toList(),
        supportsEmptyTrash: current.supportsEmptyTrash,
        warning: current.warning,
        webTrashUrl: current.webTrashUrl,
      );
    }
  }

  @override
  Future<void> deleteTrashItem({
    required String remote,
    required String itemId,
  }) async {
    final base = TrashRemoteKey.baseRemote(remote);
    deleteTrashCalls.add((remote: base, entryId: itemId));
    final current = trashListings[base];
    if (current != null) {
      trashListings[base] = TrashListResult(
        items: current.items.where((i) => i.id != itemId).toList(),
        supportsEmptyTrash: current.supportsEmptyTrash,
        warning: current.warning,
        webTrashUrl: current.webTrashUrl,
      );
    }
  }

  @override
  Future<void> emptyTrash({required String remote}) async {
    final base = TrashRemoteKey.baseRemote(remote);
    emptyTrashCalls.add(base);
    final current = trashListings[base];
    if (current != null) {
      trashListings[base] = TrashListResult(
        supportsEmptyTrash: current.supportsEmptyTrash,
        warning: current.warning,
      );
    }
  }

  @override
  Future<void> deleteFile({
    required String remote,
    required String filePath,
  }) async {
    deleteFileCalls.add((remote: remote, path: filePath));
  }
}

void main() {
  const driveRemote = CloudRemote(
    name: 'MyDrive',
    type: 'drive',
    supportsShared: true,
    supportsTrash: true,
    quota: StorageQuota(total: 15000000000, used: 5000000000, free: 10000000000),
  );
  const dropboxRemote = CloudRemote(
    name: 'MyDropbox',
    type: 'dropbox',
    supportsTrash: true,
    quota: StorageQuota(total: 2000000000, used: 500000000, free: 1500000000),
  );
  const oneDriveRemote = CloudRemote(
    name: 'WorkOneDrive',
    type: 'onedrive',
    supportsShared: true,
    supportsTrash: true,
    quota: StorageQuota(total: 100000000000, used: 20000000000, free: 80000000000),
  );
  const s3Remote = CloudRemote(
    name: 'ArchiveS3',
    type: 's3',
  );

  final sampleTrashItems = [
    TrashItem(
      remote: 'MyDrive',
      remoteType: 'drive',
      id: 'trash_doc_1',
      name: 'OldReport.pdf',
      originalPath: 'Reports/OldReport.pdf',
      isDir: false,
      size: 20480,
      trashedTime: DateTime.utc(2026, 12, 10, 14, 30),
    ),
    TrashItem(
      remote: 'MyDrive',
      remoteType: 'drive',
      id: 'trash_dir_2',
      name: 'ArchivedPhotos',
      isDir: true,
      size: 0,
      trashedTime: DateTime.utc(2026, 12, 9, 9, 15),
    ),
  ];

  group('Trash Models Unit Tests', () {
    test('TrashRemoteKey parses and wraps virtual remote keys cleanly', () {
      expect(TrashRemoteKey.forRemote('MyDrive'), '__uc_trash__:MyDrive');
      expect(
        TrashRemoteKey.forRemote('__uc_trash__:MyDrive'),
        '__uc_trash__:MyDrive',
      );
      expect(TrashRemoteKey.isTrashRemote('__uc_trash__:MyDrive'), isTrue);
      expect(TrashRemoteKey.isTrashRemote('__uc_trash__:'), isFalse);
      expect(TrashRemoteKey.isTrashRemote('MyDrive'), isFalse);
      expect(TrashRemoteKey.isTrashRemote(null), isFalse);
      expect(TrashRemoteKey.baseRemote('__uc_trash__:MyDrive'), 'MyDrive');
      expect(TrashRemoteKey.baseRemote('MyDrive'), 'MyDrive');
    });

    test('TrashItem & TrashListResult JSON serialization round-trips', () {
      final result = TrashListResult.fromJson({
        'supports_empty_trash': true,
        'warning': '  Notice text  ',
        'web_trash_url': '  https://onedrive.live.com/?id=root&qt=recyclebin  ',
        'items': [
          {
            'remote': '__uc_trash__:MyDrive',
            'remote_type': 'DRIVE',
            'id': 'f123',
            'name': 'Budget.xlsx',
            'original_path': 'Finance/Budget.xlsx',
            'is_dir': false,
            'size': 4096,
            'trashed_time': '2026-12-10T10:00:00.000Z',
            'can_restore': true,
            'can_delete_permanently': false,
          },
        ],
      });

      expect(result.supportsEmptyTrash, isTrue);
      expect(result.warning, 'Notice text');
      expect(result.webTrashUrl, 'https://onedrive.live.com/?id=root&qt=recyclebin');
      expect(result.items.length, 1);

      final item = result.items.single;
      expect(item.remote, 'MyDrive');
      expect(item.remoteType, 'drive');
      expect(item.virtualRemote, '__uc_trash__:MyDrive');
      expect(item.originalPath, 'Finance/Budget.xlsx');
      expect(item.canRestore, isTrue);
      expect(item.canDeletePermanently, isFalse);

      final cloudItem = item.toCloudItem();
      expect(cloudItem.remote, '__uc_trash__:MyDrive');
      expect(cloudItem.path, 'Finance/Budget.xlsx');
      expect(cloudItem.id, 'f123');

      final encoded = item.toJson();
      final decoded = TrashItem.fromJson(encoded);
      expect(decoded.id, item.id);
      expect(decoded.name, item.name);
      expect(decoded.canDeletePermanently, isFalse);
    });
  });

  group('FileExplorerNotifier Trash State & Actions', () {
    test('switches across Private, Shared, and Trash while preserving navigation state', () async {
      final fakeRclone = _FakeTrashRcloneService();
      fakeRclone.listings['MyDrive:'] = const [
        CloudItem(name: 'Docs', path: 'Docs', isDir: true, size: 0),
      ];
      fakeRclone.listings['MyDrive:Docs'] = const [
        CloudItem(name: 'Plan.md', path: 'Docs/Plan.md', isDir: false, size: 1024),
      ];
      fakeRclone.sharedListings['MyDrive|||'] = const SharedListResult(
        items: [
          SharedItem(
            remote: 'MyDrive',
            remoteType: 'drive',
            id: 'sh_folder',
            name: 'SharedTeam',
            path: 'SharedTeam',
            isDir: true,
            size: 0,
            sharedBy: 'Alice',
          ),
        ],
      );
      fakeRclone.sharedListings['MyDrive|sh_folder||SharedTeam'] =
          const SharedListResult(
        items: [
          SharedItem(
            remote: 'MyDrive',
            remoteType: 'drive',
            id: 'sh_file',
            name: 'Notes.txt',
            path: 'SharedTeam/Notes.txt',
            isDir: false,
            size: 200,
            sharedBy: 'Alice',
          ),
        ],
      );
      fakeRclone.trashListings['MyDrive'] = TrashListResult(
        items: sampleTrashItems,
        supportsEmptyTrash: true,
      );

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileExplorerProvider.notifier);

      await notifier.openRemote('MyDrive');
      await notifier.navigateTo('Docs');
      expect(container.read(fileExplorerProvider).currentPath, 'Docs');

      await notifier.switchSection(DriveSection.shared);
      await notifier.openSharedFolder(
        container.read(fileExplorerProvider).sharedItems.single,
      );
      expect(container.read(fileExplorerProvider).sharedBreadcrumbs.length, 1);

      await notifier.switchSection(DriveSection.trash);
      final trashState = container.read(fileExplorerProvider);
      expect(trashState.isTrashMode, isTrue);
      expect(trashState.isSpecialSection, isTrue);
      expect(trashState.activeSection, DriveSection.trash);
      expect(trashState.baseRemoteName, 'MyDrive');
      expect(trashState.trashBaseRemote, 'MyDrive');
      expect(trashState.trashItems.length, 2);
      expect(trashState.trashSupportsEmpty, isTrue);

      // Mutation guards no-op cleanly in Trash mode
      await notifier.createDirectory('BlockedFolder');
      await notifier.renameItem(sampleTrashItems.first.toCloudItem(), 'Renamed');
      await notifier.deleteItem(sampleTrashItems.first.toCloudItem());
      expect(fakeRclone.deleteFileCalls, isEmpty);

      // Returning to Private restores Docs folder; Shared restores SharedTeam
      await notifier.switchSection(DriveSection.private);
      expect(container.read(fileExplorerProvider).activeSection, DriveSection.private);
      expect(container.read(fileExplorerProvider).currentPath, 'Docs');

      await notifier.switchSection(DriveSection.shared);
      expect(container.read(fileExplorerProvider).activeSection, DriveSection.shared);
      expect(container.read(fileExplorerProvider).sharedBreadcrumbs.length, 1);
    });

    test('restore, permanent delete, emptyTrash, and Private delete cache invalidation', () async {
      final fakeRclone = _FakeTrashRcloneService();
      fakeRclone.listings['MyDrive:'] = const [
        CloudItem(name: 'Keep.txt', path: 'Keep.txt', isDir: false, size: 128),
      ];
      fakeRclone.trashListings['MyDrive'] = TrashListResult(
        items: sampleTrashItems,
        supportsEmptyTrash: true,
      );

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileExplorerProvider.notifier);

      // Populate Private cache first
      await notifier.openRemote('MyDrive');
      expect(fakeRclone.listDirectoryCalls, 1);

      // Open Trash directly
      await notifier.openRemoteSection('MyDrive', DriveSection.trash);
      expect(container.read(fileExplorerProvider).trashItems.length, 2);
      expect(fakeRclone.listTrashCalls, 1);

      // Restore first item -> removes it from Trash and invalidates Private cache
      await notifier.restoreTrashItem(sampleTrashItems.first);
      expect(fakeRclone.restoreCalls.single.entryId, 'trash_doc_1');
      expect(container.read(fileExplorerProvider).trashItems.length, 1);

      // Switching back to Private forces fresh reload (because cache was invalidated)
      await notifier.switchSection(DriveSection.private);
      expect(fakeRclone.listDirectoryCalls, 2);

      // Deleting a Private item invalidates Trash cache
      await notifier.deleteItem(const CloudItem(
        name: 'Keep.txt',
        path: 'Keep.txt',
        isDir: false,
        size: 128,
      ));
      await notifier.switchSection(DriveSection.trash);
      expect(fakeRclone.listTrashCalls, 2);

      // Permanent delete removes remaining item
      final remaining = container.read(fileExplorerProvider).trashItems.single;
      await notifier.deleteTrashItemPermanently(remaining);
      expect(fakeRclone.deleteTrashCalls.single.entryId, 'trash_dir_2');
      expect(container.read(fileExplorerProvider).trashItems, isEmpty);

      // Repopulate and test emptyTrash
      fakeRclone.trashListings['MyDrive'] = TrashListResult(
        items: sampleTrashItems,
        supportsEmptyTrash: true,
      );
      await notifier.refresh();
      expect(container.read(fileExplorerProvider).trashItems.length, 2);

      await notifier.emptyTrash();
      expect(fakeRclone.emptyTrashCalls, ['MyDrive']);
      expect(container.read(fileExplorerProvider).trashItems, isEmpty);
    });
  });

  group('Trash UI & Home Card Button Widget Tests', () {
    testWidgets(
      'Explorer Trash section lists items, restores, deletes permanently, and empties Trash with confirmations',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeRclone = _FakeTrashRcloneService();
        fakeRclone.listings['MyDrive:'] = const [
          CloudItem(name: 'ActiveFile.txt', path: 'ActiveFile.txt', isDir: false, size: 100),
        ];
        fakeRclone.trashListings['MyDrive'] = TrashListResult(
          items: sampleTrashItems,
          supportsEmptyTrash: true,
        );
        final accountsNotifier = _FakeCloudAccountsNotifier(
          const CloudAccountsState(remotes: [driveRemote]),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeRclone),
              cloudAccountsProvider.overrideWith(() => accountsNotifier),
              deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
              favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
              settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: FileExplorerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Mobile floating pill shows all 3 sections: Private, Shared, Trash
        expect(find.byKey(const ValueKey('drive_section_private')), findsOneWidget);
        expect(find.byKey(const ValueKey('drive_section_shared')), findsOneWidget);
        expect(find.byKey(const ValueKey('drive_section_trash')), findsOneWidget);

        // Tap Trash in floating pill
        await tester.tap(find.byKey(const ValueKey('drive_section_trash')));
        await tester.pumpAndSettle();

        expect(find.text('OldReport.pdf'), findsOneWidget);
        expect(find.text('ArchivedPhotos'), findsOneWidget);
        expect(find.text('2 items in Trash'), findsOneWidget);
        expect(find.byKey(const ValueKey('trash_empty_button')), findsOneWidget);

        // Upload / New Folder / Select actions are hidden in Trash mode
        expect(find.byIcon(Icons.upload_file), findsNothing);
        expect(find.byIcon(Icons.create_new_folder_outlined), findsNothing);

        // Restore OldReport.pdf directly via inline Restore button
        await tester.tap(find.byKey(const ValueKey('trash_restore_trash_doc_1')));
        await tester.pumpAndSettle();

        expect(fakeRclone.restoreCalls.length, 1);
        expect(find.text('OldReport.pdf'), findsNothing);
        expect(find.text('Restored "OldReport.pdf"'), findsOneWidget);
        expect(accountsNotifier.refreshedQuotaCalls.last, {'MyDrive'});

        // Permanent delete via overflow menu -> cancel first, then confirm
        await tester.tap(find.byKey(const ValueKey('trash_item_menu_trash_dir_2')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete permanently'));
        await tester.pumpAndSettle();

        expect(find.text('Delete permanently?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('ArchivedPhotos'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('trash_item_menu_trash_dir_2')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete permanently'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete permanently'));
        await tester.pumpAndSettle();

        expect(fakeRclone.deleteTrashCalls.length, 1);
        expect(find.text('Permanently deleted "ArchivedPhotos"'), findsOneWidget);
        expect(find.text('Trash is empty'), findsOneWidget);

        // Repopulate and test Empty Trash confirmation flow
        fakeRclone.trashListings['MyDrive'] = TrashListResult(
          items: sampleTrashItems,
          supportsEmptyTrash: true,
        );
        final explorerContainer = ProviderScope.containerOf(
          tester.element(find.byType(FileExplorerScreen)),
        );
        await explorerContainer.read(fileExplorerProvider.notifier).refresh();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('trash_empty_button')));
        await tester.pumpAndSettle();

        expect(find.text('Empty Trash?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Empty Trash'));
        await tester.pumpAndSettle();

        expect(fakeRclone.emptyTrashCalls, ['MyDrive']);
        expect(find.text('Trash is empty'), findsOneWidget);
        expect(find.byKey(const ValueKey('trash_empty_button')), findsNothing);
      },
    );

    testWidgets(
      'Dropbox Trash shows retention notice, hides Empty Trash, and renders cleanly on 360px portrait Dual-Pane',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeRclone = _FakeTrashRcloneService();
        fakeRclone.listings['MyDropbox:'] = const [
          CloudItem(name: 'Note.txt', path: 'Note.txt', isDir: false, size: 64),
        ];
        fakeRclone.listings['MyDrive:'] = const [
          CloudItem(name: 'Doc.txt', path: 'Doc.txt', isDir: false, size: 128),
        ];
        fakeRclone.trashListings['MyDropbox'] = const TrashListResult(
          items: [
            TrashItem(
              remote: 'MyDropbox',
              remoteType: 'dropbox',
              id: '/deleted.txt',
              name: 'deleted.txt',
              originalPath: '/deleted.txt',
              isDir: false,
              size: 0,
              canDeletePermanently: false,
            ),
          ],
        );
        fakeRclone.trashListings['MyDrive'] = TrashListResult(
          items: sampleTrashItems,
          supportsEmptyTrash: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeRclone),
              cloudAccountsProvider.overrideWith(
                () => _FakeCloudAccountsNotifier(
                  const CloudAccountsState(remotes: [dropboxRemote, driveRemote]),
                ),
              ),
              deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
              favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
              settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
              settingsProvider.overrideWith(
                () => SettingsNotifier(
                  const AppSettings(dualPaneMode: DualPaneMode.always),
                ),
              ),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: FileExplorerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final leftPane = find.byType(FileExplorerPaneView).first;
        final rightPane = find.byType(FileExplorerPaneView).last;

        // Left pane is MyDropbox -> switch to Trash
        await tester.tap(
          find.descendant(
            of: leftPane,
            matching: find.byKey(const ValueKey('drive_section_trash')),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.descendant(of: leftPane, matching: find.text('deleted.txt')), findsOneWidget);
        expect(
          find.descendant(
            of: leftPane,
            matching: find.byKey(const ValueKey('trash_empty_button')),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: leftPane,
            matching: find.textContaining('Dropbox removes deleted files automatically'),
          ),
          findsOneWidget,
        );

        // Right pane is MyDrive (3 sections) -> switch to Trash too
        await tester.tap(
          find.descendant(
            of: rightPane,
            matching: find.byKey(const ValueKey('drive_section_trash')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.descendant(of: rightPane, matching: find.text('OldReport.pdf')), findsOneWidget);

        // Shrink to 600px portrait Dual-Pane threshold (600x800) with 3-section Trash -> zero overflow
        await tester.binding.setSurfaceSize(const Size(600, 800));
        await tester.pumpAndSettle();
        expect(find.byType(FileExplorerPaneView), findsNWidgets(2));
        expect(tester.takeException(), isNull);

        // Shrink below 600px (360x800) -> safely falls back to single-pane Trash with floating pill -> zero overflow
        await tester.binding.setSurfaceSize(const Size(360, 800));
        await tester.pumpAndSettle();
        expect(find.byType(FileExplorerPaneView), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HomeScreen shows aligned 38px Explore/Shared/Trash buttons and opens Trash on tap',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeRclone = _FakeTrashRcloneService();
        fakeRclone.trashListings['MyDrive'] = TrashListResult(
          items: sampleTrashItems,
          supportsEmptyTrash: true,
        );

        var navigatedToExplorer = false;
        final router = GoRouter(
          initialLocation: '/',
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => const HomeScreen(),
            ),
            GoRoute(
              path: '/explorer',
              builder: (context, state) {
                navigatedToExplorer = true;
                return const Scaffold(body: Text('Explorer Route'));
              },
            ),
          ],
        );

        late ProviderContainer container;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeRclone),
              cloudAccountsProvider.overrideWith(
                () => _FakeCloudAccountsNotifier(
                  const CloudAccountsState(
                    remotes: [driveRemote, dropboxRemote, oneDriveRemote, s3Remote],
                  ),
                ),
              ),
              deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
              favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
              settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
            ],
            child: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context);
                return MaterialApp.router(
                  routerConfig: router,
                  localizationsDelegates: AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Capability-gated buttons
        expect(find.byKey(const ValueKey('home_shared_with_me_MyDrive')), findsOneWidget);
        expect(find.byKey(const ValueKey('home_trash_MyDrive')), findsOneWidget);
        expect(find.byKey(const ValueKey('home_shared_with_me_MyDropbox')), findsNothing);
        expect(find.byKey(const ValueKey('home_trash_MyDropbox')), findsOneWidget);
        expect(find.byKey(const ValueKey('home_shared_with_me_WorkOneDrive')), findsOneWidget);
        expect(find.byKey(const ValueKey('home_trash_WorkOneDrive')), findsOneWidget);
        expect(find.byKey(const ValueKey('home_trash_ArchiveS3')), findsNothing);

        // Verify Explore Files, Shared, and Trash buttons on MyDrive card all share identical 38px height
        final driveCard = find.ancestor(
          of: find.byKey(const ValueKey('home_trash_MyDrive')),
          matching: find.byType(Card),
        );
        final exploreBtn = find.descendant(
          of: driveCard,
          matching: find.text('Explore Files'),
        );
        final exploreFilledBtn = find.ancestor(
          of: exploreBtn,
          matching: find.byType(FilledButton),
        );
        final sharedBtn = find.byKey(const ValueKey('home_shared_with_me_MyDrive'));
        final trashBtn = find.byKey(const ValueKey('home_trash_MyDrive'));

        final exploreSize = tester.getSize(exploreFilledBtn);
        final sharedSize = tester.getSize(sharedBtn);
        final trashSize = tester.getSize(trashBtn);

        expect(exploreSize.height, 38.0);
        expect(sharedSize, const Size(38.0, 38.0));
        expect(trashSize, const Size(38.0, 38.0));

        // Tapping Home Trash button opens MyDrive Trash in FileExplorerNotifier and navigates to /explorer
        await tester.tap(trashBtn);
        await tester.pumpAndSettle();

        expect(navigatedToExplorer, isTrue);
        final explorerState = container.read(fileExplorerProvider);
        expect(explorerState.isTrashMode, isTrue);
        expect(explorerState.baseRemoteName, 'MyDrive');
        expect(explorerState.trashItems.length, 2);
      },
    );

    testWidgets(
      'OneDrive Trash shows Personal notice banner, Open in browser action, and empty-state browser button',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeRclone = _FakeTrashRcloneService();
        fakeRclone.listings['WorkOneDrive:'] = const [
          CloudItem(name: 'Deck.pptx', path: 'Deck.pptx', isDir: false, size: 512),
        ];
        fakeRclone.trashListings['WorkOneDrive'] = TrashListResult(
          items: [
            TrashItem(
              remote: 'WorkOneDrive',
              remoteType: 'onedrive',
              id: 'od_item_1',
              name: 'DeletedNotes.docx',
              originalPath: 'Docs/DeletedNotes.docx',
              isDir: false,
              size: 4096,
              trashedTime: DateTime.utc(2026, 12, 20, 10),
              canDeletePermanently: false,
            ),
          ],
          webTrashUrl: 'https://onedrive.live.com/?id=root&qt=recyclebin',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeRclone),
              cloudAccountsProvider.overrideWith(
                () => _FakeCloudAccountsNotifier(
                  const CloudAccountsState(remotes: [oneDriveRemote]),
                ),
              ),
              deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
              favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
              settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: FileExplorerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Trash section on OneDrive
        expect(find.byKey(const ValueKey('drive_section_trash')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('drive_section_trash')));
        await tester.pumpAndSettle();

        // Shows item, OneDrive notice, and Open in browser action (no Empty Trash button)
        expect(find.text('DeletedNotes.docx'), findsOneWidget);
        expect(find.byKey(const ValueKey('trash_empty_button')), findsNothing);
        expect(find.byKey(const ValueKey('trash_open_web_button')), findsOneWidget);
        expect(
          find.textContaining('OneDrive tracks items deleted in UnifyCloud'),
          findsOneWidget,
        );

        // Restore the item -> Trash becomes empty and shows EmptyStateView with Open in browser CTA
        await tester.tap(find.byKey(const ValueKey('trash_restore_od_item_1')));
        await tester.pumpAndSettle();

        expect(fakeRclone.restoreCalls.single.entryId, 'od_item_1');
        expect(find.text('Trash is empty'), findsOneWidget);
        expect(find.byKey(const ValueKey('trash_empty_open_web_button')), findsOneWidget);
      },
    );

    test('DriveSection allows Trash on crypt vault when supportsTrash is true', () {
      const cryptNoTrash = CloudRemote(
        name: 'VaultOff',
        type: 'crypt',
        supportsShared: true,
      );
      expect(
        DriveSection.availableForRemote(cryptNoTrash),
        const [DriveSection.private],
      );

      const cryptWithManagedTrash = CloudRemote(
        name: 'VaultOn',
        type: 'crypt',
        supportsShared: true,
        supportsTrash: true,
      );
      expect(
        DriveSection.availableForRemote(cryptWithManagedTrash),
        const [DriveSection.private, DriveSection.trash],
      );
    });

    test('AppSettings persists managedTrashEnabled defaulting to false', () {
      const defaults = AppSettings();
      expect(defaults.managedTrashEnabled, isFalse);

      final updated = defaults.copyWith(managedTrashEnabled: true);
      expect(updated.managedTrashEnabled, isTrue);

      final restored = AppSettings.fromJson(updated.toJson());
      expect(restored.managedTrashEnabled, isTrue);
    });
  });
}
