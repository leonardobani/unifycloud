import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/app_localizations.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/device_mount.dart';
import 'package:unifycloud/src/models/drive_section.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/shared_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/widgets/file_explorer_pane_view.dart';

class _InMemoryStorage extends FlutterSecureStorage {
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

  @override
  CloudAccountsState build() => _initial;

  @override
  Future<void> loadRemotes({bool fetchQuotas = true}) async {}
}

class _FakeDeviceMountsNotifier extends DeviceMountsNotifier {
  _FakeDeviceMountsNotifier([this._mounts = const []]);
  final List<DeviceMount> _mounts;

  @override
  DeviceMountsState build() => DeviceMountsState(mounts: _mounts);

  @override
  Future<void> refresh() async {}
}

class _FakeTransferNotifier extends TransferNotifier {
  _FakeTransferNotifier(this._initial);
  final TransferState _initial;

  @override
  TransferState build() => _initial;
}

class _FakeSectionRcloneService extends Fake implements RcloneService {
  final Map<String, List<CloudItem>> listings = {};
  final Map<String, SharedListResult> sharedListings = {};

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async {
    return listings['$remote:$path'] ?? const [];
  }

  @override
  Future<SharedListResult> listSharedWithMe({
    required String remote,
    String folderId = '',
    String remoteDriveId = '',
    String folderPath = '',
    int priority = 0,
  }) async {
    final base = SharedRemoteKey.baseRemote(remote);
    final key = '$base|$folderId|$remoteDriveId|$folderPath';
    return sharedListings[key] ?? const SharedListResult();
  }
}

void main() {
  const driveRemote = CloudRemote(
    name: 'MyDrive',
    type: 'drive',
    supportsShared: true,
  );
  const sftpRemote = CloudRemote(
    name: 'HomeSFTP',
    type: 'sftp',
  );
  const cryptRemote = CloudRemote(
    name: 'Vault',
    type: 'crypt',
    remote: 'MyDrive:vault',
    supportsShared: true,
  );
  const trashCapableRemote = CloudRemote(
    name: 'TrashDrive',
    type: 'drive',
    supportsShared: true,
    supportsTrash: true,
  );

  group('DriveSection & FileExplorerNotifier Section Switching', () {
    test('DriveSection.availableForRemote reflects provider capabilities', () {
      expect(
        DriveSection.availableForRemote(null),
        const [DriveSection.private],
      );
      expect(
        DriveSection.availableForRemote(sftpRemote),
        const [DriveSection.private],
      );
      expect(
        DriveSection.availableForRemote(cryptRemote),
        const [DriveSection.private],
      );
      expect(
        DriveSection.availableForRemote(driveRemote),
        const [DriveSection.private, DriveSection.shared],
      );
      expect(
        DriveSection.availableForRemote(trashCapableRemote),
        const [DriveSection.private, DriveSection.shared, DriveSection.trash],
      );
    });

    test('switchSection preserves last private folder and shared subfolder per drive', () async {
      final fakeRclone = _FakeSectionRcloneService();
      fakeRclone.listings['MyDrive:'] = const [
        CloudItem(name: 'Projects', path: 'Projects', isDir: true, size: 0),
      ];
      fakeRclone.listings['MyDrive:Projects'] = const [
        CloudItem(name: 'Roadmap.md', path: 'Projects/Roadmap.md', isDir: false, size: 512),
      ];
      fakeRclone.sharedListings['MyDrive|||'] = const SharedListResult(
        items: [
          SharedItem(
            remote: 'MyDrive',
            remoteType: 'drive',
            id: 'shared_dir_1',
            name: 'Team Folder',
            path: 'Team Folder',
            isDir: true,
            size: 0,
            sharedBy: 'Alice',
          ),
        ],
      );
      fakeRclone.sharedListings['MyDrive|shared_dir_1||Team Folder'] =
          const SharedListResult(
        items: [
          SharedItem(
            remote: 'MyDrive',
            remoteType: 'drive',
            id: 'shared_file_1',
            name: 'Spec.pdf',
            path: 'Team Folder/Spec.pdf',
            isDir: false,
            size: 4096,
            sharedBy: 'Alice',
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileExplorerProvider.notifier);

      // Navigate into Private subfolder MyDrive/Projects
      await notifier.openRemote('MyDrive');
      await notifier.navigateTo('Projects');
      expect(container.read(fileExplorerProvider).activeSection, DriveSection.private);
      expect(container.read(fileExplorerProvider).currentPath, 'Projects');
      expect(container.read(fileExplorerProvider).baseRemoteName, 'MyDrive');

      // Switch to Shared & drill into Team Folder
      await notifier.switchSection(DriveSection.shared);
      expect(container.read(fileExplorerProvider).activeSection, DriveSection.shared);
      expect(container.read(fileExplorerProvider).baseRemoteName, 'MyDrive');
      await notifier.openSharedFolder(
        container.read(fileExplorerProvider).sharedItems.single,
      );
      expect(container.read(fileExplorerProvider).sharedBreadcrumbs.length, 1);
      expect(container.read(fileExplorerProvider).sharedItems.single.name, 'Spec.pdf');

      // Switch back to Private -> restores Projects folder automatically
      await notifier.switchSection(DriveSection.private);
      expect(container.read(fileExplorerProvider).activeSection, DriveSection.private);
      expect(container.read(fileExplorerProvider).currentPath, 'Projects');
      expect(container.read(fileExplorerProvider).items.single.name, 'Roadmap.md');

      // Switch back to Shared -> restores Team Folder breadcrumb automatically
      await notifier.switchSection(DriveSection.shared);
      expect(container.read(fileExplorerProvider).activeSection, DriveSection.shared);
      expect(container.read(fileExplorerProvider).sharedBreadcrumbs.length, 1);
      expect(container.read(fileExplorerProvider).sharedItems.single.name, 'Spec.pdf');

      // Switching to another drive via openRemote resets to Private root
      await notifier.openRemote('HomeSFTP');
      expect(container.read(fileExplorerProvider).activeSection, DriveSection.private);
      expect(container.read(fileExplorerProvider).baseRemoteName, 'HomeSFTP');
      expect(container.read(fileExplorerProvider).currentPath, '');
    });
  });

  group('DriveSectionSwitcher Responsive Widget Tests', () {
    testWidgets(
        'Mobile viewport shows bottom floating pill, elevates over TransferFloatingBar, hides during selection/search & non-shared drives',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeRclone = _FakeSectionRcloneService();
      fakeRclone.listings['MyDrive:'] = const [
        CloudItem(name: 'PrivateNote.txt', path: 'PrivateNote.txt', isDir: false, size: 120),
      ];
      fakeRclone.sharedListings['MyDrive|||'] = const SharedListResult(
        items: [
          SharedItem(
            remote: 'MyDrive',
            remoteType: 'drive',
            id: 'sh1',
            name: 'SharedDeck.pptx',
            path: 'SharedDeck.pptx',
            isDir: false,
            size: 2048,
            sharedBy: 'Bob',
          ),
        ],
      );
      fakeRclone.listings['HomeSFTP:'] = const [
        CloudItem(name: 'server.log', path: 'server.log', isDir: false, size: 300),
      ];

      const activeTransferJob = TransferJob(
        id: 't1',
        srcRemote: 'MyDrive',
        srcPath: 'big.zip',
        dstRemote: 'HomeSFTP',
        dstPath: 'big.zip',
        status: TransferStatus.running,
      );

      Widget buildApp({bool hasTransfer = false}) => ProviderScope(
            key: ValueKey('mobile_scope_$hasTransfer'),
            overrides: [
              rcloneServiceProvider.overrideWithValue(fakeRclone),
              cloudAccountsProvider.overrideWith(
                () => _FakeCloudAccountsNotifier(
                  const CloudAccountsState(remotes: [driveRemote, sftpRemote]),
                ),
              ),
              deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
              favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
              settingsStorageProvider.overrideWithValue(_InMemoryStorage()),
              transferProvider.overrideWith(
                () => _FakeTransferNotifier(
                  TransferState(
                    transfers:
                        hasTransfer ? const [activeTransferJob] : const <TransferJob>[],
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: FileExplorerScreen(),
            ),
          );

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Mobile single-pane renders floating pill (NOT inline)
      final floatingFinder =
          find.byKey(const ValueKey('drive_section_switcher_floating'));
      expect(floatingFinder, findsOneWidget);
      expect(find.byKey(const ValueKey('drive_section_switcher_inline')), findsNothing);
      expect(find.text('PrivateNote.txt'), findsOneWidget);

      final bottomWithoutTransfer = tester.getBottomLeft(floatingFinder).dy;

      // Tap Shared in floating pill -> switches cleanly to Shared items
      await tester.tap(find.byKey(const ValueKey('drive_section_shared')));
      await tester.pumpAndSettle();
      expect(find.text('SharedDeck.pptx'), findsOneWidget);

      // Tap Private in floating pill -> returns to Private items
      await tester.tap(find.byKey(const ValueKey('drive_section_private')));
      await tester.pumpAndSettle();
      expect(find.text('PrivateNote.txt'), findsOneWidget);

      // Entering search hides floating pill
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      expect(floatingFinder, findsNothing);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(floatingFinder, findsOneWidget);

      // Switching to non-shared drive (HomeSFTP) via disk chooser hides floating pill
      await tester.tap(find.byKey(const ValueKey('disk_chooser_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('disk_chooser_shared_MyDrive')), findsNothing);
      await tester.tap(find.text('HomeSFTP').last);
      await tester.pumpAndSettle();
      expect(find.text('server.log'), findsOneWidget);
      expect(floatingFinder, findsNothing);

      // With active transfers, floating pill shifts upward above TransferFloatingBar
      await tester.pumpWidget(buildApp(hasTransfer: true));
      await tester.pumpAndSettle();
      final bottomWithTransfer = tester.getBottomLeft(floatingFinder).dy;
      expect(bottomWithTransfer, lessThan(bottomWithoutTransfer - 40));
    });

    testWidgets(
        'Desktop Dual-Pane has independent inline switchers per pane and small portrait Dual-Pane renders without overflow',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeRclone = _FakeSectionRcloneService();
      fakeRclone.listings['MyDrive:'] = const [
        CloudItem(name: 'MyDoc.txt', path: 'MyDoc.txt', isDir: false, size: 100),
      ];
      fakeRclone.sharedListings['MyDrive|||'] = const SharedListResult(
        items: [
          SharedItem(
            remote: 'MyDrive',
            remoteType: 'drive',
            id: 'sh_dual_1',
            name: 'SharedContract.pdf',
            path: 'SharedContract.pdf',
            isDir: false,
            size: 512,
            sharedBy: 'Carol',
          ),
        ],
      );
      fakeRclone.listings['HomeSFTP:'] = const [
        CloudItem(name: 'backup.tar', path: 'backup.tar', isDir: false, size: 1024),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(remotes: [driveRemote, sftpRemote]),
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

      // Left pane has MyDrive (inline switcher visible), Right pane auto-picks HomeSFTP (no switcher)
      expect(find.byType(FileExplorerPaneView), findsNWidgets(2));
      expect(find.byKey(const ValueKey('drive_section_switcher_inline')), findsOneWidget);
      expect(find.byKey(const ValueKey('drive_section_switcher_floating')), findsNothing);

      // Open MyDrive in Right pane too so both panes show independent inline switchers
      final rightPane = find.byType(FileExplorerPaneView).last;
      await tester.tap(
        find.descendant(
          of: rightPane,
          matching: find.byKey(const ValueKey('disk_chooser_button')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('MyDrive').last);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('drive_section_switcher_inline')), findsNWidgets(2));

      // Switch Left pane to Shared while Right pane remains on Private
      final leftPane = find.byType(FileExplorerPaneView).first;
      await tester.tap(
        find.descendant(
          of: leftPane,
          matching: find.byKey(const ValueKey('drive_section_shared')),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: leftPane, matching: find.text('SharedContract.pdf')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: rightPane, matching: find.text('MyDoc.txt')),
        findsOneWidget,
      );

      // At exact 600px portrait threshold (600x800) with DualPaneMode.always ->
      // keeps 2 panes with inline switchers and zero RenderFlex overflow
      await tester.binding.setSurfaceSize(const Size(600, 800));
      await tester.pumpAndSettle();
      expect(find.byType(FileExplorerPaneView), findsNWidgets(2));
      expect(find.byKey(const ValueKey('drive_section_switcher_inline')), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      // Below 600px (narrow portrait phone 390x800) -> safely falls back to 1 pane
      // with mobile bottom floating pill and zero overflow
      await tester.binding.setSurfaceSize(const Size(390, 800));
      await tester.pumpAndSettle();
      expect(find.byType(FileExplorerPaneView), findsOneWidget);
      expect(find.byKey(const ValueKey('drive_section_switcher_floating')), findsOneWidget);
      expect(find.byKey(const ValueKey('drive_section_switcher_inline')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
