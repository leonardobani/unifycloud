import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_link_models.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/shared_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/app_lock_provider.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/cloud_link_service.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/widgets/app_lock_gate.dart';
import 'package:unifycloud/src/ui/widgets/app_lock_screen.dart';
import 'package:unifycloud/src/ui/widgets/open_cloud_link_dialog.dart';
import 'package:unifycloud/src/ui/widgets/resolved_link_sheet.dart';

class _FakeLinkRcloneService extends Fake implements RcloneService {
  final List<({String url, String preferredRemote})> resolveCalls = [];
  CloudLinkResolutionResult nextResult = const CloudLinkResolutionResult(
    provider: CloudLinkProvider.unknown,
    kind: CloudLinkResolutionKind.error,
    errorCode: 'unsupported_url',
  );

  @override
  Future<CloudLinkResolutionResult> resolveCloudLink({
    required String url,
    String preferredRemote = '',
  }) async {
    resolveCalls.add((url: url, preferredRemote: preferredRemote));
    return nextResult;
  }

  @override
  Future<List<TransferJob>> getAllTransfers() async => const [];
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

class _FakeDeviceMountsNotifier extends Notifier<DeviceMountsState>
    implements DeviceMountsNotifier {
  @override
  DeviceMountsState build() => const DeviceMountsState();

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyExplorerNotifier extends FileExplorerNotifier {
  final List<({String remote, String path})> openedNative = [];
  final List<({String remote, String folderId, String remoteDriveId, String label})>
      openedShared = [];

  @override
  Future<void> openRemote(String remote, {String path = ''}) async {
    openedNative.add((remote: remote, path: path));
    state = state.copyWith(currentRemote: remote, currentPath: path);
  }

  @override
  Future<void> openSharedFolderDirect({
    required String remote,
    String folderId = '',
    String remoteDriveId = '',
    String folderPath = '',
    required String label,
  }) async {
    openedShared.add((
      remote: remote,
      folderId: folderId,
      remoteDriveId: remoteDriveId,
      label: label,
    ));
    state = state.copyWith(currentRemote: SharedRemoteKey.forRemote(remote));
  }
}

class _ControllableAppLockNotifier extends Notifier<AppLockState>
    implements AppLockNotifier {
  _ControllableAppLockNotifier(this._initial);
  final AppLockState _initial;

  @override
  AppLockState build() => _initial;

  void setLocked(bool locked) {
    state = state.copyWith(isLocked: locked);
  }

  @override
  void recordActivity() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyFileOpener extends Fake implements FileOpenerService {
  final List<({SharedItem item, bool forceLocal})> openedShared = [];
  final List<String?> openedWebUrls = [];

  @override
  Future<void> openSharedItem({
    BuildContext? context,
    required SharedItem item,
    bool forceLocal = false,
  }) async {
    openedShared.add((item: item, forceLocal: forceLocal));
  }

  @override
  Future<bool> openInWebApp({
    BuildContext? context,
    required String remote,
    required CloudItem item,
    String? currentPath,
    String? directWebUrl,
    bool showErrorSnackbar = false,
  }) async {
    openedWebUrls.add(directWebUrl ?? item.webUrl);
    return true;
  }
}

class _SpyTransferNotifier extends TransferNotifier {
  final List<SharedItem> downloadedShared = [];

  @override
  Future<TransferJob> downloadSharedItem(
    SharedItem item, {
    String? customTargetDir,
  }) async {
    downloadedShared.add(item);
    return TransferJob(
      id: 'dl_1',
      status: TransferStatus.running,
      srcRemote: item.virtualRemote,
      srcPath: item.name,
      dstRemote: '',
      dstPath: '/Downloads/${item.effectiveDownloadName}',
    );
  }
}

void main() {
  group('CloudLinkParser & Models Unit Tests', () {
    test('extractUrl strips surrounding share-sheet prose and trailing punctuation, and rejects non-HTTP schemes', () {
      expect(
        CloudLinkParser.extractUrl(
          'Hey check this file: https://drive.google.com/file/d/1AbCdEfGh/view?usp=sharing.',
        ),
        'https://drive.google.com/file/d/1AbCdEfGh/view?usp=sharing',
      );
      expect(
        CloudLinkParser.extractUrl('(https://1drv.ms/x/s!Token123)'),
        'https://1drv.ms/x/s!Token123',
      );
      expect(CloudLinkParser.extractUrl('javascript:alert(1)'), isNull);
      expect(CloudLinkParser.extractUrl('file:///etc/passwd'), isNull);
      expect(CloudLinkParser.extractUrl('not a link at all'), isNull);
    });

    test('parse classifies Google Drive, OneDrive/SharePoint, Dropbox, and connected Nextcloud URLs', () {
      const ncRemote = CloudRemote(
        name: 'MyNextcloud',
        type: 'webdav',
        supportsShared: true,
      );

      expect(
        CloudLinkParser.parse('https://drive.google.com/drive/folders/1AbCdEfGh')?.provider,
        CloudLinkProvider.drive,
      );
      expect(
        CloudLinkParser.parse('https://docs.google.com/spreadsheets/d/1AbCdEfGh/edit')?.provider,
        CloudLinkProvider.drive,
      );
      expect(
        CloudLinkParser.parse('https://1drv.ms/w/s!ExampleToken')?.provider,
        CloudLinkProvider.onedrive,
      );
      expect(
        CloudLinkParser.parse('https://contoso-my.sharepoint.com/:f:/g/personal/alice/abc')?.provider,
        CloudLinkProvider.onedrive,
      );
      expect(
        CloudLinkParser.parse('https://www.dropbox.com/scl/fi/abc123/Report.pdf?rlkey=xyz')?.provider,
        CloudLinkProvider.dropbox,
      );
      expect(
        CloudLinkParser.parse(
          'https://cloud.example.org/apps/files/?dir=/Photos',
          connectedRemotes: const [ncRemote],
        )?.provider,
        CloudLinkProvider.nextcloud,
      );
      expect(
        CloudLinkParser.parse('https://example.com/random')?.provider,
        CloudLinkProvider.unknown,
      );
    });

    test('CloudLinkResolutionResult.fromJson decodes shared_item, native_folder, and errors', () {
      final sharedRes = CloudLinkResolutionResult.fromJson({
        'provider': 'drive',
        'kind': 'shared_item',
        'remote': 'MyDrive',
        'resource_key': '0-Key123',
        'item': {
          'remote': 'MyDrive',
          'remote_type': 'drive',
          'id': '1FileId999',
          'remote_drive_id': 'rk:0-Key123',
          'name': 'Spec.pdf',
          'path': 'Spec.pdf',
          'is_dir': false,
          'size': 2048,
          'resource_key': '0-Key123',
        },
      });
      expect(sharedRes.isSuccess, isTrue);
      expect(sharedRes.kind, CloudLinkResolutionKind.sharedItem);
      expect(sharedRes.item?.resourceKey, '0-Key123');
      // Google Drive effectiveThumbnailId must NOT prefix rk: resourceKey!
      expect(sharedRes.item?.effectiveThumbnailId, '1FileId999');

      final nativeRes = CloudLinkResolutionResult.fromJson({
        'provider': 'webdav',
        'kind': 'native_folder',
        'remote': 'MyNextcloud',
        'native_path': 'Photos/2026',
      });
      expect(nativeRes.isSuccess, isTrue);
      expect(nativeRes.kind, CloudLinkResolutionKind.nativeFolder);
      expect(nativeRes.nativePath, 'Photos/2026');

      final errRes = CloudLinkResolutionResult.fromJson({
        'provider': 'onedrive',
        'kind': 'error',
        'error_code': 'no_matching_account',
      });
      expect(errRes.isSuccess, isFalse);
      expect(errRes.errorCode, 'no_matching_account');
    });

    test('CloudLinkService extracts startup CLI URLs and enqueues into PendingCloudLinkNotifier', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final received = <String>[];
      final service = CloudLinkService();
      await service.initialize(
        startupArgs: const [
          '--some-flag',
          'https://drive.google.com/file/d/1StartupId99/view',
        ],
        onLinkReceived: (url) {
          received.add(url);
          container.read(pendingCloudLinkProvider.notifier).enqueue(url);
        },
      );
      service.dispose();

      expect(received, ['https://drive.google.com/file/d/1StartupId99/view']);
      expect(
        container.read(pendingCloudLinkProvider),
        'https://drive.google.com/file/d/1StartupId99/view',
      );
      expect(
        container.read(pendingCloudLinkProvider.notifier).take(),
        'https://drive.google.com/file/d/1StartupId99/view',
      );
      expect(container.read(pendingCloudLinkProvider), isNull);
    });
  });

  group('Widget Tests: Home AppBar Paste Dialog, Resolved Sheet & App Lock Gate', () {
    const driveAccounts = [
      CloudRemote(
        name: 'PersonalDrive',
        type: 'drive',
        supportsShared: true,
        quota: StorageQuota(total: 1000, used: 200, free: 800),
      ),
      CloudRemote(
        name: 'WorkDrive',
        type: 'drive',
        supportsShared: true,
        quota: StorageQuota(total: 1000, used: 100, free: 900),
      ),
      CloudRemote(
        name: 'WorkOneDrive',
        type: 'onedrive',
        supportsShared: true,
        quota: StorageQuota(total: 1000, used: 300, free: 700),
      ),
    ];

    testWidgets('Home AppBar Open Link icon pastes from clipboard, chooses account, resolves folder, and navigates to Explorer', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{
            'text': 'https://drive.google.com/drive/folders/1SharedFolder999?resourcekey=0-Rk1',
          };
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final fakeRclone = _FakeLinkRcloneService()
        ..nextResult = const CloudLinkResolutionResult(
          provider: CloudLinkProvider.drive,
          kind: CloudLinkResolutionKind.sharedItem,
          remote: 'WorkDrive',
          item: SharedItem(
            remote: 'WorkDrive',
            remoteType: 'drive',
            id: '1SharedFolder999',
            remoteDriveId: 'rk:0-Rk1',
            name: 'Client Deliverables',
            path: 'Client Deliverables',
            isDir: true,
            size: 0,
            sharedBy: 'Alice',
          ),
        );
      final spyExplorer = _SpyExplorerNotifier();

      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
          GoRoute(
            path: '/explorer',
            builder: (_, _) => const Scaffold(body: Text('Explorer Route')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(remotes: driveAccounts),
              ),
            ),
            deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
            favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
            fileExplorerProvider.overrideWith(() => spyExplorer),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap the new Home AppBar Open Link icon.
      expect(find.byKey(const ValueKey('home_open_link_button')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home_open_link_button')));
      await tester.pumpAndSettle();

      // Tap Paste button -> fills URL, detects Google Drive chip, shows Account dropdown (>=2 Drive accounts).
      await tester.tap(find.byKey(const ValueKey('open_cloud_link_paste_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('open_cloud_link_provider_chip')), findsOneWidget);
      expect(find.text('Google Drive'), findsOneWidget);
      expect(find.byKey(const ValueKey('open_cloud_link_account_dropdown')), findsOneWidget);

      // Pick WorkDrive explicitly in account dropdown.
      await tester.tap(find.byKey(const ValueKey('open_cloud_link_account_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WorkDrive').last);
      await tester.pumpAndSettle();

      // Submit -> resolves folder, opens in Explorer, navigates to /explorer.
      await tester.tap(find.byKey(const ValueKey('open_cloud_link_submit_button')));
      await tester.pumpAndSettle();

      expect(fakeRclone.resolveCalls.length, 1);
      expect(fakeRclone.resolveCalls.first.preferredRemote, 'WorkDrive');
      expect(spyExplorer.openedShared.length, 1);
      expect(spyExplorer.openedShared.first.folderId, '1SharedFolder999');
      expect(spyExplorer.openedShared.first.remoteDriveId, 'rk:0-Rk1');
      expect(find.text('Explorer Route'), findsOneWidget);
    });

    testWidgets('Resolving a OneDrive file opens ResolvedLinkSheet with Open locally, Open in web app, Download, and Pin actions', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeRclone = _FakeLinkRcloneService()
        ..nextResult = const CloudLinkResolutionResult(
          provider: CloudLinkProvider.onedrive,
          kind: CloudLinkResolutionKind.sharedItem,
          remote: 'WorkOneDrive',
          item: SharedItem(
            remote: 'WorkOneDrive',
            remoteType: 'onedrive',
            id: 'od_file_77',
            remoteDriveId: 'drv_55',
            name: 'Q4_Forecast.xlsx',
            path: 'Q4_Forecast.xlsx',
            isDir: false,
            size: 20480,
            sharedBy: 'Finance Lead',
            webUrl: 'https://onedrive.live.com/edit?id=od_file_77',
          ),
        );
      final spyOpener = _SpyFileOpener();
      final spyTransfer = _SpyTransferNotifier();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(remotes: driveAccounts),
              ),
            ),
            deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
            favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
            fileOpenerServiceProvider.overrideWithValue(spyOpener),
            transferProvider.overrideWith(() => spyTransfer),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () => OpenCloudLinkDialog.show(context, ref),
                  child: const Text('Launch Dialog'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Launch Dialog'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('open_cloud_link_input')),
        'https://1drv.ms/x/s!TestForecastLink',
      );
      await tester.pumpAndSettle();

      expect(find.text('OneDrive / SharePoint'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('open_cloud_link_submit_button')));
      await tester.pumpAndSettle();

      // ResolvedLinkSheet opens with file metadata & action controls.
      expect(find.byType(ResolvedLinkSheet), findsOneWidget);
      expect(find.text('Q4_Forecast.xlsx'), findsOneWidget);
      expect(find.textContaining('Shared by Finance Lead'), findsOneWidget);
      expect(find.byKey(const ValueKey('resolved_link_open_local')), findsOneWidget);
      expect(find.byKey(const ValueKey('resolved_link_open_web_app')), findsOneWidget);
      expect(find.byKey(const ValueKey('resolved_link_download')), findsOneWidget);
      expect(find.byKey(const ValueKey('resolved_link_copy_to_cloud')), findsOneWidget);
      expect(find.byKey(const ValueKey('resolved_link_pin')), findsOneWidget);

      // Pin to Home updates favoritesProvider reactively.
      await tester.tap(find.byKey(const ValueKey('resolved_link_pin')));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ResolvedLinkSheet)),
      );
      expect(container.read(favoritesProvider).length, 1);
      expect(container.read(favoritesProvider).first.isShared, isTrue);

      // Tap Open locally -> invokes openSharedItem with forceLocal: true.
      await tester.tap(find.byKey(const ValueKey('resolved_link_open_local')));
      await tester.pumpAndSettle();
      expect(spyOpener.openedShared.length, 1);
      expect(spyOpener.openedShared.first.forceLocal, isTrue);
      expect(spyOpener.openedShared.first.item.name, 'Q4_Forecast.xlsx');
    });

    testWidgets('No matching account shows Connect cloud and Open in browser fallbacks', (tester) async {
      final fakeRclone = _FakeLinkRcloneService()
        ..nextResult = const CloudLinkResolutionResult(
          provider: CloudLinkProvider.dropbox,
          kind: CloudLinkResolutionKind.error,
          errorCode: 'no_matching_account',
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(const CloudAccountsState()),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () => OpenCloudLinkDialog.show(context, ref),
                  child: const Text('Launch Dialog'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Launch Dialog'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('open_cloud_link_input')),
        'https://www.dropbox.com/scl/fi/abc/Manual.pdf?rlkey=123',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open_cloud_link_submit_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('open_cloud_link_connect_cloud')), findsOneWidget);
      expect(find.byKey(const ValueKey('open_cloud_link_open_browser')), findsOneWidget);
      expect(find.textContaining('Dropbox'), findsWidgets);
    });

    testWidgets('AppLockGate holds incoming OS deep link while locked and auto-resolves after unlock', (tester) async {
      final fakeRclone = _FakeLinkRcloneService()
        ..nextResult = const CloudLinkResolutionResult(
          provider: CloudLinkProvider.drive,
          kind: CloudLinkResolutionKind.sharedItem,
          remote: 'PersonalDrive',
          item: SharedItem(
            remote: 'PersonalDrive',
            remoteType: 'drive',
            id: '1DeepLinkFile99',
            name: 'SharedContract.pdf',
            path: 'SharedContract.pdf',
            isDir: false,
            size: 4096,
          ),
        );
      final lockNotifier = _ControllableAppLockNotifier(
        const AppLockState(isLocked: true),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLockProvider.overrideWith(() => lockNotifier),
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(remotes: driveAccounts),
              ),
            ),
            favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AppLockGate(
              child: Scaffold(body: Text('Unlocked Home')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppLockGate)),
      );

      // Enqueue incoming OS link while locked -> AppLockScreen remains shown, no resolution fires!
      container
          .read(pendingCloudLinkProvider.notifier)
          .enqueue('https://drive.google.com/file/d/1DeepLinkFile99/view');
      await tester.pumpAndSettle();

      expect(find.byType(AppLockScreen), findsOneWidget);
      expect(find.byType(OpenCloudLinkDialog), findsNothing);
      expect(fakeRclone.resolveCalls, isEmpty);

      // Unlock app -> queued link auto-resolves and presents ResolvedLinkSheet!
      lockNotifier.setLocked(false);
      await tester.pumpAndSettle();

      expect(fakeRclone.resolveCalls.length, 1);
      expect(find.byType(ResolvedLinkSheet), findsOneWidget);
      expect(find.text('SharedContract.pdf'), findsOneWidget);
    });
  });
}
