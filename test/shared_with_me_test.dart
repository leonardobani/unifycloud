import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/device_mount.dart';
import 'package:unifycloud/src/models/favorite_item.dart';
import 'package:unifycloud/src/models/search_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/shared_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/search_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/screens/settings/sections/files_settings_section.dart';
import 'package:unifycloud/src/ui/screens/settings/settings_section.dart';
import 'package:unifycloud/src/ui/widgets/file_explorer_pane_view.dart';
import 'package:unifycloud/src/ui/widgets/global_search_view.dart';

class _InMemorySecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> store = {};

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
      store[key];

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
      store.remove(key);
    } else {
      store[key] = value;
    }
  }
}

class _FakeSharedRcloneService extends Fake implements RcloneService {
  final Map<String, SharedListResult> sharedListings = {};
  final List<({String remote, String folderId, String remoteDriveId, String folderPath})>
      listSharedCalls = [];
  final List<({String remote, String filePath, String fileId, String remoteDriveId})>
      webUrlCalls = [];
  final List<SharedTransferRequest> sharedTransferRequests = [];
  final List<({String srcRemote, String srcPath, String dstPath})>
      regularTransferRequests = [];
  final List<SearchRequest> searchRequests = [];

  WebOpenUrlResult webUrlResponse = const WebOpenUrlResult();
  SearchJobSnapshot? scriptedSearchStatus;
  bool writeTransferTargetFile = true;
  int _jobCounter = 0;

  @override
  Future<SharedListResult> listSharedWithMe({
    required String remote,
    String folderId = '',
    String remoteDriveId = '',
    String folderPath = '',
    int priority = ListDirectoryPriority.foreground,
  }) async {
    listSharedCalls.add((
      remote: remote,
      folderId: folderId,
      remoteDriveId: remoteDriveId,
      folderPath: folderPath,
    ));
    final key = '$remote|$folderId|$remoteDriveId|$folderPath';
    return sharedListings[key] ??
        sharedListings[remote] ??
        const SharedListResult();
  }

  @override
  Future<WebOpenUrlResult> getWebOpenUrl({
    required String remote,
    String filePath = '',
    String fileId = '',
    String remoteDriveId = '',
  }) async {
    webUrlCalls.add((
      remote: remote,
      filePath: filePath,
      fileId: fileId,
      remoteDriveId: remoteDriveId,
    ));
    return webUrlResponse;
  }

  @override
  Future<TransferJob> startSharedTransfer(SharedTransferRequest request) async {
    sharedTransferRequests.add(request);
    final id = 'shared_job_${++_jobCounter}';
    if (writeTransferTargetFile && request.dstRemote.isEmpty) {
      final file = File(request.dstPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(const [1, 2, 3, 4]);
    }
    return TransferJob(
      id: id,
      status: TransferStatus.completed,
      srcRemote: request.remote,
      srcPath: request.itemName,
      dstRemote: request.dstRemote,
      dstPath: request.dstPath,
      bytes: 4,
      totalBytes: 4,
    );
  }

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    regularTransferRequests.add((
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstPath: dstPath,
    ));
    final id = 'reg_job_${++_jobCounter}';
    if (writeTransferTargetFile && dstRemote.isEmpty) {
      final file = File(dstPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(const [5, 6, 7, 8]);
    }
    return TransferJob(
      id: id,
      status: TransferStatus.completed,
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      bytes: 4,
      totalBytes: 4,
    );
  }

  @override
  Future<TransferJob?> getTransferProgress(String jobId) async {
    return TransferJob(
      id: jobId,
      status: TransferStatus.completed,
      srcRemote: '',
      srcPath: '',
      dstRemote: '',
      dstPath: '',
      bytes: 4,
      totalBytes: 4,
    );
  }

  @override
  Future<List<TransferJob>> getAllTransfers() async => const [];

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
    int priority = ListDirectoryPriority.foreground,
  }) async =>
      const [];

  @override
  Future<SearchJobSnapshot> startSearch(SearchRequest request) async {
    searchRequests.add(request);
    return const SearchJobSnapshot(
      jobId: 'search_1',
      status: SearchStatus.completed,
      scannedFiles: 2,
      scannedDirs: 1,
    );
  }

  @override
  Future<SearchJobSnapshot> getSearchStatus(String jobId) async {
    if (scriptedSearchStatus != null) {
      return scriptedSearchStatus!.copyWith(jobId: jobId);
    }
    return SearchJobSnapshot(
      jobId: jobId,
      status: SearchStatus.completed,
      scannedFiles: 2,
      scannedDirs: 1,
    );
  }

  @override
  Future<bool> cancelSearch(String jobId) async => true;

  @override
  Future<void> clearSearch(String jobId) async {}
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
  _FakeDeviceMountsNotifier([this._initial = const DeviceMountsState()]);
  final DeviceMountsState _initial;

  @override
  DeviceMountsState build() => _initial;

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyFileExplorerNotifier extends FileExplorerNotifier {
  final List<({String remote, String path})> openedRemotes = [];
  final List<({String remote, String folderId, String remoteDriveId, String label})>
      openedSharedFolders = [];

  @override
  Future<void> openRemote(String remote, {String path = ''}) async {
    openedRemotes.add((remote: remote, path: path));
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
    openedSharedFolders.add((
      remote: remote,
      folderId: folderId,
      remoteDriveId: remoteDriveId,
      label: label,
    ));
    state = state.copyWith(currentRemote: SharedRemoteKey.forRemote(remote));
  }
}

void main() {
  group('SharedRemoteKey & SharedItem Models', () {
    test('SharedRemoteKey prefixes, detects, and unwraps virtual shared remotes idempotently', () {
      expect(SharedRemoteKey.forRemote('MyDrive'), '__uc_shared__:MyDrive');
      expect(
        SharedRemoteKey.forRemote('__uc_shared__:MyDrive'),
        '__uc_shared__:MyDrive',
      );
      expect(SharedRemoteKey.isSharedRemote('__uc_shared__:MyDrive'), isTrue);
      expect(SharedRemoteKey.isSharedRemote('MyDrive'), isFalse);
      expect(SharedRemoteKey.isSharedRemote(null), isFalse);
      expect(SharedRemoteKey.baseRemote('__uc_shared__:MyDrive'), 'MyDrive');
      expect(SharedRemoteKey.baseRemote('MyDrive'), 'MyDrive');
    });

    test('SharedItem parses JSON, computes thumbnail ID, export extension, and converts to/from CloudItem', () {
      final driveDoc = SharedItem.fromJson({
        'remote': 'MyDrive',
        'remote_type': 'drive',
        'id': 'doc_123',
        'name': 'Project Plan',
        'path': 'Project Plan',
        'is_dir': false,
        'size': 0,
        'mime_type': 'application/vnd.google-apps.document',
        'shared_by': 'Alice',
        'shared_by_email': 'alice@example.com',
        'web_url': 'https://docs.google.com/document/d/doc_123/edit',
        'can_write': true,
        'is_mounted': false,
        'is_google_native_doc': true,
      });

      expect(driveDoc.virtualRemote, '__uc_shared__:MyDrive');
      expect(driveDoc.effectiveThumbnailId, 'doc_123');
      expect(driveDoc.exportExtension, '.docx');
      expect(driveDoc.effectiveDownloadName, 'Project Plan.docx');
      expect(driveDoc.supportsDirectDownload, isTrue);

      final oneDriveItem = SharedItem.fromJson({
        'remote': 'WorkOneDrive',
        'remote_type': 'onedrive',
        'id': 'item_99',
        'remote_drive_id': 'drv_42',
        'name': 'Budget.xlsx',
        'path': 'Budget.xlsx',
        'is_dir': false,
        'size': 12345,
        'shared_by': 'Bob',
        'web_url': 'https://onedrive.live.com/edit?id=item_99',
        'can_write': false,
      });

      expect(oneDriveItem.effectiveThumbnailId, 'drv_42#item_99');
      expect(oneDriveItem.exportExtension, '');
      expect(oneDriveItem.effectiveDownloadName, 'Budget.xlsx');
      expect(oneDriveItem.supportsDirectDownload, isTrue);

      final asCloud = oneDriveItem.toCloudItem();
      expect(asCloud.remote, '__uc_shared__:WorkOneDrive');
      expect(asCloud.id, 'drv_42#item_99');
      expect(asCloud.remoteDriveId, 'drv_42');
      expect(asCloud.sharedBy, 'Bob');

      final roundTripped = SharedItem.fromCloudItem(asCloud, remoteType: 'onedrive');
      expect(roundTripped.remote, 'WorkOneDrive');
      expect(roundTripped.id, 'item_99');
      expect(roundTripped.remoteDriveId, 'drv_42');
      expect(roundTripped.sharedBy, 'Bob');

      const unmountedDropboxPreview = SharedItem(
        remote: 'PersonalDropbox',
        remoteType: 'dropbox',
        id: 'dbx_1',
        name: 'Preview Only.pdf',
        path: '',
        isDir: false,
        size: 1024,
        webUrl: 'https://www.dropbox.com/preview/PreviewOnly.pdf',
      );
      expect(unmountedDropboxPreview.supportsDirectDownload, isFalse);

      const unmountedDropboxSharedLink = SharedItem(
        remote: 'PersonalDropbox',
        remoteType: 'dropbox',
        id: 'dbx_2',
        name: 'Shared Link File.pdf',
        path: '',
        isDir: false,
        size: 2048,
        webUrl: 'https://www.dropbox.com/scl/fi/abc/Shared.pdf?rlkey=xyz',
      );
      expect(unmountedDropboxSharedLink.supportsDirectDownload, isTrue);
    });

    test('CloudRemote parses supports_shared flag and defaults to false', () {
      final drive = CloudRemote.fromJson({
        'name': 'MyDrive',
        'type': 'drive',
        'supports_shared': true,
      });
      final s3 = CloudRemote.fromJson({
        'name': 'BackupS3',
        'type': 's3',
      });
      expect(drive.supportsShared, isTrue);
      expect(s3.supportsShared, isFalse);
    });
  });

  group('Settings: openInNativeWebApps', () {
    test('defaults to true, persists across JSON round-trip, and updates via SettingsNotifier', () async {
      final storage = _InMemorySecureStorage();
      const defaults = AppSettings();
      expect(defaults.openInNativeWebApps, isTrue);
      expect(AppSettings.fromJson(const {}).openInNativeWebApps, isTrue);
      expect(
        AppSettings.fromJson(
          defaults.copyWith(openInNativeWebApps: false).toJson(),
        ).openInNativeWebApps,
        isFalse,
      );

      final container = ProviderContainer(
        overrides: [settingsStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      expect(container.read(settingsProvider).openInNativeWebApps, isTrue);
      await container
          .read(settingsProvider.notifier)
          .setOpenInNativeWebApps(false);
      expect(container.read(settingsProvider).openInNativeWebApps, isFalse);
      expect(
        storage.store[SettingsNotifier.settingsStorageKey],
        contains('"open_in_native_web_apps":false'),
      );
    });
  });

  group('Shared Favorites Pinning & Persistence', () {
    test('pins, unpins, persists JSON, and cleans up on remote disconnect', () async {
      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [settingsStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      const sharedFolder = SharedItem(
        remote: 'MyDrive',
        remoteType: 'drive',
        id: 'fld_shared_1',
        name: 'Team Assets',
        path: 'Team Assets',
        isDir: true,
        size: 0,
        sharedBy: 'Alice',
        webUrl: 'https://drive.google.com/drive/folders/fld_shared_1',
        canWrite: true,
      );
      const otherSharedFile = SharedItem(
        remote: 'WorkOneDrive',
        remoteType: 'onedrive',
        id: 'od_item_1',
        remoteDriveId: 'drv_99',
        name: 'Deck.pptx',
        path: 'Deck.pptx',
        isDir: false,
        size: 8192,
        sharedBy: 'Bob',
        webUrl: 'https://onedrive.live.com/edit?id=od_item_1',
      );

      final notifier = container.read(favoritesProvider.notifier);
      expect(notifier.isSharedPinned(sharedFolder), isFalse);

      final pinned = await notifier.toggleSharedFavorite(sharedFolder);
      expect(pinned, isTrue);
      expect(notifier.isSharedPinned(sharedFolder), isTrue);

      await notifier.toggleSharedFavorite(otherSharedFile);
      expect(container.read(favoritesProvider).length, 2);

      // Verify JSON round-trip restores shared metadata accurately.
      final savedFav = container.read(favoritesProvider).first;
      expect(savedFav.isShared, isTrue);
      expect(savedFav.baseRemote, 'MyDrive');
      expect(savedFav.storageId, '__uc_shared__:MyDrive:#fld_shared_1');

      final reloaded = FavoriteItem.fromJson(savedFav.toJson());
      expect(reloaded, equals(savedFav));
      expect(reloaded.isShared, isTrue);
      expect(reloaded.itemId, 'fld_shared_1');
      expect(reloaded.sharedBy, 'Alice');
      expect(reloaded.toSharedItem().id, 'fld_shared_1');

      // Disconnecting MyDrive removes MyDrive's shared pin but keeps WorkOneDrive's pin.
      await notifier.removeByRemote('MyDrive');
      final remaining = container.read(favoritesProvider);
      expect(remaining.length, 1);
      expect(remaining.first.baseRemote, 'WorkOneDrive');

      // Remove remaining via storageId.
      await notifier.removeFavorite(
        remaining.first.remote,
        remaining.first.path,
        storageId: remaining.first.storageId,
      );
      expect(container.read(favoritesProvider), isEmpty);
    });
  });

  group('FileOpenerService: Native Web Apps & Shared Routing', () {
    late Directory tempCacheDir;

    setUp(() async {
      tempCacheDir = await Directory.systemTemp.createTemp('uc_shared_open_');
    });

    tearDown(() async {
      if (tempCacheDir.existsSync()) {
        await tempCacheDir.delete(recursive: true);
      }
    });

    test('isNativeWebAppEligible matches Google Workspace & Microsoft Office files accurately', () {
      const gdoc = CloudItem(
        name: 'Spec',
        path: 'Spec',
        isDir: false,
        size: 0,
        mimeType: 'application/vnd.google-apps.document',
      );
      const docx = CloudItem(name: 'Report.docx', path: 'Report.docx', isDir: false, size: 100);
      const xlsx = CloudItem(name: 'Sheet.xlsx', path: 'Sheet.xlsx', isDir: false, size: 100);
      const oneNote = CloudItem(name: 'Notes.one', path: 'Notes.one', isDir: false, size: 100);
      const pdf = CloudItem(name: 'Manual.pdf', path: 'Manual.pdf', isDir: false, size: 100);
      const folder = CloudItem(name: 'Docs', path: 'Docs', isDir: true, size: 0);

      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'drive', item: gdoc), isTrue);
      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'drive', item: docx), isTrue);
      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'drive', item: pdf), isFalse);
      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'drive', item: folder), isFalse);

      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'onedrive', item: docx), isTrue);
      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'onedrive', item: xlsx), isTrue);
      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'onedrive', item: oneNote), isTrue);
      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'onedrive', item: pdf), isFalse);

      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'dropbox', item: docx), isFalse);
      expect(FileOpenerService.isNativeWebAppEligible(remoteType: 'webdav', item: docx), isFalse);
    });

    test('opens normal OneDrive/Drive Office files in web app when enabled, or locally when disabled / forceLocal', () async {
      final fakeRclone = _FakeSharedRcloneService()
        ..webUrlResponse = const WebOpenUrlResult(
          url: 'https://onedrive.live.com/edit?id=abc',
        );
      final openedUris = <Uri>[];
      final openedFiles = <String>[];

      final openerProvider = Provider<FileOpenerService>((ref) {
        return FileOpenerService(
          rcloneService: fakeRclone,
          ref: ref,
          getTempDir: () async => tempCacheDir,
          openFile: (path) async {
            openedFiles.add(path);
            return OpenResult();
          },
          openWebUrl: (uri) async {
            openedUris.add(uri);
            return true;
          },
        );
      });

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsStorageProvider.overrideWithValue(_InMemorySecureStorage()),
          cloudAccountsProvider.overrideWith(
            () => _FakeCloudAccountsNotifier(
              const CloudAccountsState(
                remotes: [
                  CloudRemote(name: 'WorkOneDrive', type: 'onedrive', supportsShared: true),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final opener = container.read(openerProvider);
      const xlsx = CloudItem(
        name: 'Budget.xlsx',
        path: 'Finance/Budget.xlsx',
        isDir: false,
        size: 4,
        id: 'od_123',
      );

      // 1. Default setting ON -> opens in native web app without downloading.
      await opener.openCloudItem(item: xlsx, remote: 'WorkOneDrive');
      expect(openedUris, [Uri.parse('https://onedrive.live.com/edit?id=abc')]);
      expect(fakeRclone.webUrlCalls.length, 1);
      expect(fakeRclone.regularTransferRequests, isEmpty);
      expect(openedFiles, isEmpty);

      // 2. forceLocal: true -> bypasses web app, downloads to cache and opens locally.
      await opener.openCloudItem(
        item: xlsx,
        remote: 'WorkOneDrive',
        forceLocal: true,
      );
      expect(fakeRclone.regularTransferRequests.length, 1);
      expect(openedFiles.length, 1);
      expect(p.basename(openedFiles.first), 'Budget.xlsx');

      // 3. Setting OFF -> opens locally directly (cache hit on second call).
      await container
          .read(settingsProvider.notifier)
          .setOpenInNativeWebApps(false);
      openedUris.clear();
      openedFiles.clear();
      await opener.openCloudItem(item: xlsx, remote: 'WorkOneDrive');
      expect(openedUris, isEmpty);
      expect(openedFiles.length, 1);
    });

    test('opens shared Google Doc in web app when enabled and exports locally via StartSharedTransfer when forceLocal', () async {
      final fakeRclone = _FakeSharedRcloneService();
      final openedUris = <Uri>[];
      final openedFiles = <String>[];

      final openerProvider = Provider<FileOpenerService>((ref) {
        return FileOpenerService(
          rcloneService: fakeRclone,
          ref: ref,
          getTempDir: () async => tempCacheDir,
          openFile: (path) async {
            openedFiles.add(path);
            return OpenResult();
          },
          openWebUrl: (uri) async {
            openedUris.add(uri);
            return true;
          },
        );
      });

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsStorageProvider.overrideWithValue(_InMemorySecureStorage()),
          cloudAccountsProvider.overrideWith(
            () => _FakeCloudAccountsNotifier(
              const CloudAccountsState(
                remotes: [
                  CloudRemote(name: 'MyDrive', type: 'drive', supportsShared: true),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final opener = container.read(openerProvider);
      const sharedDoc = SharedItem(
        remote: 'MyDrive',
        remoteType: 'drive',
        id: 'gdoc_77',
        name: 'Team Notes',
        path: 'Team Notes',
        isDir: false,
        size: 0,
        mimeType: 'application/vnd.google-apps.document',
        webUrl: 'https://docs.google.com/document/d/gdoc_77/edit',
        isGoogleNativeDoc: true,
      );

      // Default ON -> uses direct webUrl without FFI lookup or transfer.
      await opener.openSharedItem(item: sharedDoc);
      expect(
        openedUris,
        [Uri.parse('https://docs.google.com/document/d/gdoc_77/edit')],
      );
      expect(fakeRclone.sharedTransferRequests, isEmpty);

      // Explicit local download override -> exports as .docx via StartSharedTransfer.
      await opener.openSharedItem(item: sharedDoc, forceLocal: true);
      expect(fakeRclone.sharedTransferRequests.length, 1);
      expect(fakeRclone.sharedTransferRequests.first.itemId, 'gdoc_77');
      expect(
        fakeRclone.sharedTransferRequests.first.mimeType,
        'application/vnd.google-apps.document',
      );
      expect(openedFiles.length, 1);
      expect(openedFiles.first, endsWith('Team Notes.docx'));
    });
  });

  group('FileExplorerNotifier: Shared Mode Navigation & Read-Only Guards', () {
    test('navigates shared root, drills into subfolder, steps up, and blocks mutations', () async {
      final fakeRclone = _FakeSharedRcloneService();
      const folder = SharedItem(
        remote: 'MyDrive',
        remoteType: 'drive',
        id: 'fld_1',
        name: 'Shared Folder',
        path: 'Shared Folder',
        isDir: true,
        size: 0,
        sharedBy: 'Alice',
      );
      const childFile = SharedItem(
        remote: 'MyDrive',
        remoteType: 'drive',
        id: 'file_2',
        name: 'Slide.pptx',
        path: 'Shared Folder/Slide.pptx',
        isDir: false,
        size: 2048,
        sharedBy: 'Alice',
      );

      fakeRclone.sharedListings['MyDrive|||'] = const SharedListResult(
        items: [folder],
        warning: 'Partial listing notice',
      );
      fakeRclone.sharedListings['MyDrive|fld_1||Shared Folder'] =
          const SharedListResult(items: [childFile]);

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          cloudAccountsProvider.overrideWith(
            () => _FakeCloudAccountsNotifier(
              const CloudAccountsState(
                remotes: [
                  CloudRemote(name: 'MyDrive', type: 'drive', supportsShared: true),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileExplorerProvider.notifier);
      await notifier.openRemote(SharedRemoteKey.forRemote('MyDrive'));

      var state = container.read(fileExplorerProvider);
      expect(state.isSharedMode, isTrue);
      expect(state.sharedBaseRemote, 'MyDrive');
      expect(state.sharedItems.length, 1);
      expect(state.sharedItems.first.name, 'Shared Folder');
      expect(state.sharedWarning, 'Partial listing notice');
      expect(state.sharedBreadcrumbs, isEmpty);

      // Drill into shared subfolder
      await notifier.openSharedFolder(folder);
      state = container.read(fileExplorerProvider);
      expect(state.sharedBreadcrumbs.length, 1);
      expect(state.sharedBreadcrumbs.first.label, 'Shared Folder');
      expect(state.sharedItems.length, 1);
      expect(state.sharedItems.first.name, 'Slide.pptx');

      // Step up back to shared root
      await notifier.navigateUp();
      state = container.read(fileExplorerProvider);
      expect(state.sharedBreadcrumbs, isEmpty);
      expect(state.sharedItems.first.name, 'Shared Folder');

      // Verify read-only mutation guards cleanly no-op (never invoking FFI makeDir/deleteFile/moveItem)
      await notifier.createDirectory('NewFolder');
      await notifier.renameItem(folder.toCloudItem(), 'Renamed');
      await notifier.deleteItem(folder.toCloudItem());
      await notifier.deleteSelected();
      expect(container.read(fileExplorerProvider).sharedItems.length, 1);
    });
  });

  group('Widget Tests: Home, Explorer, Global Search Scope & Settings', () {
    const testRemotes = [
      CloudRemote(
        name: 'MyDrive',
        type: 'drive',
        supportsShared: true,
        quota: StorageQuota(total: 15000000000, used: 5000000000, free: 10000000000),
      ),
      CloudRemote(
        name: 'WorkOneDrive',
        type: 'onedrive',
        supportsShared: true,
        quota: StorageQuota(total: 100000000000, used: 20000000000, free: 80000000000),
      ),
      CloudRemote(name: 'BackupS3', type: 's3'),
    ];

    testWidgets('Home screen shows Shared with me button only for sharing-capable clouds and opens virtual shared remote', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final spyExplorer = _SpyFileExplorerNotifier();
      final pinnedSharedFolder = FavoriteItem.fromSharedItem(
        const SharedItem(
          remote: 'MyDrive',
          remoteType: 'drive',
          id: 'fld_pin_1',
          name: 'Pinned Shared Docs',
          path: 'Pinned Shared Docs',
          isDir: true,
          size: 0,
          sharedBy: 'Alice',
        ),
      );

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
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(remotes: testRemotes),
              ),
            ),
            deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
            favoritesProvider.overrideWith(
              () => FavoritesNotifier([pinnedSharedFolder]),
            ),
            fileExplorerProvider.overrideWith(() => spyExplorer),
            rcloneServiceProvider.overrideWithValue(_FakeSharedRcloneService()),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Shared with me buttons appear for Drive & OneDrive, NOT for S3.
      expect(find.byKey(const ValueKey('home_shared_with_me_MyDrive')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_shared_with_me_WorkOneDrive')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_shared_with_me_BackupS3')), findsNothing);

      // Pinned shared favorite renders with shared remote label.
      expect(find.text('Pinned Shared Docs'), findsOneWidget);
      expect(find.text('MyDrive · Shared'), findsOneWidget);

      // Tapping MyDrive's Shared with me button opens __uc_shared__:MyDrive & navigates to /explorer.
      await tester.tap(find.byKey(const ValueKey('home_shared_with_me_MyDrive')));
      await tester.pumpAndSettle();
      expect(spyExplorer.openedRemotes.length, 1);
      expect(spyExplorer.openedRemotes.first.remote, '__uc_shared__:MyDrive');
      expect(find.text('Explorer Route'), findsOneWidget);
    });

    testWidgets('Global Search scope dialog allows selecting only Google + OneDrive Shared with me sources', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeRclone = _FakeSharedRcloneService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(remotes: testRemotes),
              ),
            ),
            deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
            favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
            settingsStorageProvider.overrideWithValue(_InMemorySecureStorage()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: GlobalSearchView(
                targetProvider: fileExplorerProvider,
                onCloseSearch: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Set a query first so applying scope triggers a search immediately.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GlobalSearchView)),
      );
      container.read(searchProvider.notifier).setQuery('budget');

      // Open drive scope picker dialog.
      await tester.tap(find.byKey(const ValueKey('global_search_cloud_filter')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('global_search_scope_shared_MyDrive')), findsOneWidget);
      expect(find.byKey(const ValueKey('global_search_scope_shared_WorkOneDrive')), findsOneWidget);
      expect(find.byKey(const ValueKey('global_search_scope_shared_BackupS3')), findsNothing);

      // Select ONLY Google Drive Shared + OneDrive Shared.
      await tester.tap(find.byKey(const ValueKey('global_search_scope_shared_MyDrive')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('global_search_scope_shared_WorkOneDrive')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(fakeRclone.searchRequests.length, 1);
      expect(
        fakeRclone.searchRequests.first.remotes,
        unorderedEquals([
          '__uc_shared__:MyDrive',
          '__uc_shared__:WorkOneDrive',
        ]),
      );
    });

    testWidgets('Explorer disk chooser hides duplicated Shared drives while DriveSectionSwitcher toggles Shared mode and hides write actions', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeRclone = _FakeSharedRcloneService();
      fakeRclone.sharedListings['MyDrive|||'] = const SharedListResult(
        items: [
          SharedItem(
            remote: 'MyDrive',
            remoteType: 'drive',
            id: 'file_shared_1',
            name: 'Shared Proposal.docx',
            path: 'Shared Proposal.docx',
            isDir: false,
            size: 10240,
            sharedBy: 'Alice',
            webUrl: 'https://docs.google.com/document/d/file_shared_1/edit',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(remotes: testRemotes),
              ),
            ),
            deviceMountsProvider.overrideWith(_FakeDeviceMountsNotifier.new),
            favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
            settingsStorageProvider.overrideWithValue(_InMemorySecureStorage()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: FileExplorerPaneView(
                provider: fileExplorerProvider,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Explorer AppBar cloud/disk dropdown -> ONLY real cloud names, NO duplicated Shared items.
      await tester.tap(find.byKey(const ValueKey('disk_chooser_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('disk_chooser_shared_MyDrive')), findsNothing);
      expect(find.byKey(const ValueKey('disk_chooser_shared_WorkOneDrive')), findsNothing);
      expect(find.byKey(const ValueKey('disk_chooser_shared_BackupS3')), findsNothing);
      expect(find.text('WorkOneDrive'), findsOneWidget);
      expect(find.text('BackupS3'), findsOneWidget);

      // Dismiss dropdown by selecting current drive (no-op)
      await tester.tap(find.text('MyDrive').last);
      await tester.pumpAndSettle();

      // Inline DriveSectionSwitcher is visible for MyDrive (supportsShared == true)
      expect(find.byKey(const ValueKey('drive_section_switcher_inline')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('drive_section_shared')));
      await tester.pumpAndSettle();

      // Shared file, owner subtitle, and Viewer badge are shown.
      expect(find.text('Shared Proposal.docx'), findsOneWidget);
      expect(find.textContaining('Shared by Alice'), findsOneWidget);
      expect(find.text('Viewer'), findsOneWidget);

      // Destructive/write toolbar actions are hidden in shared mode.
      expect(find.byTooltip('Upload'), findsNothing);
      expect(find.byTooltip('New Folder'), findsNothing);
      expect(find.byTooltip('Multi-selection'), findsNothing);

      // Switching to BackupS3 (supportsShared == false) hides section switcher completely.
      await tester.tap(find.byKey(const ValueKey('disk_chooser_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('BackupS3').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('drive_section_switcher_inline')), findsNothing);
    });

    testWidgets('FilesSettingsSection toggles Open in native web apps and Settings search indexes it', (tester) async {
      final storage = _InMemorySecureStorage();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsStorageProvider.overrideWithValue(storage)],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(child: FilesSettingsSection()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dropdownFinder = find.byKey(
        const ValueKey('settings_native_web_app_mode_dropdown'),
      );
      await tester.ensureVisible(dropdownFinder);
      await tester.pumpAndSettle();
      expect(dropdownFinder, findsOneWidget);
      expect(
        tester.widget<DropdownButton<NativeWebAppMode>>(dropdownFinder).value,
        NativeWebAppMode.cloudAndLocal,
      );

      await tester.tap(dropdownFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Off').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButton<NativeWebAppMode>>(dropdownFinder).value,
        NativeWebAppMode.off,
      );

      // Verify search index exposes the upgraded setting with Microsoft, Google & local keywords.
      final l10n = AppLocalizations.of(tester.element(dropdownFinder))!;
      final entries = buildSettingsSearchEntries(l10n);
      final webEntry = entries.firstWhere((e) => e.id == 'open_in_native_web_apps');
      expect(webEntry.section, SettingsSection.files);
      expect(webEntry.keywords, containsAll(['google', 'microsoft', 'web', 'onedrive', 'gdoc', 'local']));
      final scopeEntry = entries.firstWhere((e) => e.id == 'default_search_scope');
      expect(scopeEntry.section, SettingsSection.files);
      expect(scopeEntry.keywords, containsAll(['search', 'shared', 'local', 'clouds']));
    });
  });

  group('Default Global Search Scope & Parallel Scanning Tests', () {
    const remotes = [
      CloudRemote(name: 'MyDrive', type: 'drive', supportsShared: true),
      CloudRemote(name: 'WorkOneDrive', type: 'onedrive', supportsShared: true),
      CloudRemote(name: 'BackupS3', type: 's3'),
    ];
    const mounts = [
      DeviceMount(
        id: 'home',
        remoteName: '${kDeviceMountRemotePrefix}home',
        label: 'Home Disk',
        mountPath: '/home/user',
        kind: DeviceMountKind.internal,
      ),
      DeviceMount(
        id: 'usb',
        remoteName: '${kDeviceMountRemotePrefix}usb',
        label: 'USB Backup',
        mountPath: '/media/usb',
        kind: DeviceMountKind.usb,
      ),
    ];

    test('AppSettings default search scope includes clouds + shared, excludes local, and supports per-drive overrides & JSON round-trip', () async {
      const defaults = AppSettings();
      expect(defaults.searchIncludeCloudsByDefault, isTrue);
      expect(defaults.searchIncludeSharedByDefault, isTrue);
      expect(defaults.searchIncludeLocalByDefault, isFalse);
      expect(defaults.searchDefaultDriveOverrides, isEmpty);

      // Default resolution: all clouds + all sharing-capable shared sources, NO local drives.
      expect(
        defaults.resolveDefaultSearchTargets(remotes: remotes, mounts: mounts),
        unorderedEquals([
          'MyDrive',
          '__uc_shared__:MyDrive',
          'WorkOneDrive',
          '__uc_shared__:WorkOneDrive',
          'BackupS3',
        ]),
      );

      // Per-drive overrides: exclude BackupS3 & WorkOneDrive Shared, include Home Disk only.
      final customized = defaults.copyWith(
        searchDefaultDriveOverrides: const {
          'BackupS3': false,
          '__uc_shared__:WorkOneDrive': false,
          '${kDeviceMountRemotePrefix}home': true,
        },
      );
      expect(
        customized.resolveDefaultSearchTargets(remotes: remotes, mounts: mounts),
        unorderedEquals([
          'MyDrive',
          '__uc_shared__:MyDrive',
          'WorkOneDrive',
          '${kDeviceMountRemotePrefix}home',
        ]),
      );

      // JSON round-trip preserves both category booleans and per-drive override map.
      final roundTripped = AppSettings.fromJson(customized.toJson());
      expect(roundTripped, equals(customized));
      expect(roundTripped.searchIncludeLocalByDefault, isFalse);
      expect(roundTripped.searchDefaultDriveOverrides['BackupS3'], isFalse);
      expect(
        roundTripped.searchDefaultDriveOverrides['${kDeviceMountRemotePrefix}home'],
        isTrue,
      );

      // Pruning overrides on remote disconnect clears both regular and shared keys for that remote.
      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [settingsStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      await container.read(settingsProvider.notifier).setDefaultSearchScope(
        driveOverrides: const {
          'WorkOneDrive': false,
          '__uc_shared__:WorkOneDrive': false,
          '${kDeviceMountRemotePrefix}home': true,
        },
      );
      await container
          .read(settingsProvider.notifier)
          .pruneSearchDriveOverridesForRemote('WorkOneDrive');
      expect(
        container.read(settingsProvider).searchDefaultDriveOverrides,
        equals({'${kDeviceMountRemotePrefix}home': true}),
      );
    });

    test('SearchNotifier uses default search scope (clouds + shared, no local) and honors all-excluded scope', () async {
      final fakeRclone = _FakeSharedRcloneService();
      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsStorageProvider.overrideWithValue(storage),
          cloudAccountsProvider.overrideWith(
            () => _FakeCloudAccountsNotifier(
              const CloudAccountsState(remotes: remotes),
            ),
          ),
          deviceMountsProvider.overrideWith(
            () => _FakeDeviceMountsNotifier(
              const DeviceMountsState(mounts: mounts),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // 1. Default search includes clouds + shared, excludes local mounts.
      await container.read(searchProvider.notifier).startSearch(queryOverride: 'report');
      expect(fakeRclone.searchRequests.length, 1);
      expect(
        fakeRclone.searchRequests.first.remotes,
        unorderedEquals([
          'MyDrive',
          '__uc_shared__:MyDrive',
          'WorkOneDrive',
          '__uc_shared__:WorkOneDrive',
          'BackupS3',
        ]),
      );

      // 2. Enabling a single local mount + disabling shared category updates default search targets.
      await container.read(settingsProvider.notifier).setDefaultSearchScope(
        includeShared: false,
        driveOverrides: const {'${kDeviceMountRemotePrefix}home': true},
      );
      await container.read(searchProvider.notifier).startSearch(queryOverride: 'report');
      expect(fakeRclone.searchRequests.length, 2);
      expect(
        fakeRclone.searchRequests.last.remotes,
        unorderedEquals([
          'MyDrive',
          'WorkOneDrive',
          'BackupS3',
          '${kDeviceMountRemotePrefix}home',
        ]),
      );

      // 3. Excluding every category & drive completes immediately with 0 FFI calls.
      await container.read(settingsProvider.notifier).setDefaultSearchScope(
        includeClouds: false,
        includeShared: false,
        includeLocal: false,
        driveOverrides: const {},
      );
      await container.read(searchProvider.notifier).startSearch(queryOverride: 'report');
      expect(fakeRclone.searchRequests.length, 2);
      expect(container.read(searchProvider).status, SearchStatus.completed);
      expect(container.read(searchProvider).results, isEmpty);
    });

    testWidgets('FilesSettingsSection Default Search Scope dialog saves per-category and per-drive preferences', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySecureStorage();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsStorageProvider.overrideWithValue(storage),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(remotes: remotes),
              ),
            ),
            deviceMountsProvider.overrideWith(
              () => _FakeDeviceMountsNotifier(
                const DeviceMountsState(mounts: mounts),
              ),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(child: FilesSettingsSection()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default summary shows Clouds, Shared (Local excluded by default).
      expect(find.byKey(const ValueKey('settings_default_search_scope_tile')), findsOneWidget);
      expect(find.text('Clouds, Shared'), findsOneWidget);

      // Open default search scope dialog.
      await tester.tap(find.byKey(const ValueKey('settings_default_search_scope_tile')));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Switch>(find.byKey(const ValueKey('default_search_category_clouds'))).value,
        isTrue,
      );
      expect(
        tester.widget<Switch>(find.byKey(const ValueKey('default_search_category_shared'))).value,
        isTrue,
      );
      expect(
        tester.widget<Switch>(find.byKey(const ValueKey('default_search_category_local'))).value,
        isFalse,
      );

      // Uncheck BackupS3 (per-drive override = false) and check Home Disk (per-drive override = true).
      await tester.tap(find.byKey(const ValueKey('default_search_drive_BackupS3')));
      await tester.pumpAndSettle();

      final homeMountCheckbox =
          find.byKey(const ValueKey('default_search_drive_${kDeviceMountRemotePrefix}home'));
      await tester.ensureVisible(homeMountCheckbox);
      await tester.pumpAndSettle();
      await tester.tap(homeMountCheckbox);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('default_search_scope_save_button')));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(FilesSettingsSection)),
      );
      final saved = container.read(settingsProvider);
      expect(saved.searchIncludeCloudsByDefault, isTrue);
      expect(saved.searchIncludeSharedByDefault, isTrue);
      expect(saved.searchIncludeLocalByDefault, isFalse);
      expect(saved.searchDefaultDriveOverrides, equals({
        'BackupS3': false,
        '${kDeviceMountRemotePrefix}home': true,
      }));
      expect(find.text('Clouds, Shared • 2 custom'), findsOneWidget);
    });

    testWidgets('GlobalSearchView shows parallel multi-drive scanning banner when activeRemotes > 1', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeRclone = _FakeSharedRcloneService()
        ..scriptedSearchStatus = const SearchJobSnapshot(
          jobId: 'search_parallel',
          status: SearchStatus.running,
          scannedFiles: 88,
          scannedDirs: 12,
          currentRemote: 'MyDrive',
          activeRemotes: [
            'MyDrive',
            '__uc_shared__:MyDrive',
            'WorkOneDrive',
            '__uc_shared__:WorkOneDrive',
          ],
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(remotes: remotes),
              ),
            ),
            deviceMountsProvider.overrideWith(
              () => _FakeDeviceMountsNotifier(
                const DeviceMountsState(mounts: mounts),
              ),
            ),
            favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
            settingsStorageProvider.overrideWithValue(_InMemorySecureStorage()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: GlobalSearchView(
                targetProvider: fileExplorerProvider,
                onCloseSearch: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(GlobalSearchView)),
      );
      await container.read(searchProvider.notifier).startSearch(queryOverride: 'budget');
      await tester.pump();

      expect(
        find.text('Scanning 4 drives in parallel… (88 files, 12 folders)'),
        findsOneWidget,
      );

      // Cleanly cancel running search timer before widget disposal.
      await container.read(searchProvider.notifier).clearSearch();
      await tester.pump();
    });

    test('FileExplorerNotifier.invalidateSharedRemote evicts cached shared folders and SettingsNotifier.clearSearchDriveOverrides wipes overrides', () async {
      final fakeRclone = _FakeSharedRcloneService();
      fakeRclone.sharedListings['MyDrive||||'] = const SharedListResult(items: [
        SharedItem(
          remote: 'MyDrive',
          remoteType: 'drive',
          id: 'f1',
          name: 'Shared.docx',
          path: 'Shared.docx',
          isDir: false,
          size: 100,
        ),
      ]);

      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final explorer = container.read(fileExplorerProvider.notifier);
      await explorer.openRemote(SharedRemoteKey.forRemote('MyDrive'));
      expect(fakeRclone.listSharedCalls.length, 1);

      // Re-opening hits bounded RAM cache (no extra FFI call).
      await explorer.openRemote(SharedRemoteKey.forRemote('MyDrive'));
      expect(fakeRclone.listSharedCalls.length, 1);

      // Invalidating the remote forces a fresh fetch.
      explorer.invalidateSharedRemote('MyDrive');
      await explorer.openRemote(SharedRemoteKey.forRemote('MyDrive'));
      expect(fakeRclone.listSharedCalls.length, 2);

      // Clear search drive overrides wipes persisted remote names.
      final settingsNotifier = container.read(settingsProvider.notifier);
      await settingsNotifier.setDefaultSearchScope(
        driveOverrides: const {'MyDrive': false, '__uc_shared__:MyDrive': true},
      );
      expect(container.read(settingsProvider).searchDefaultDriveOverrides, isNotEmpty);
      await settingsNotifier.clearSearchDriveOverrides();
      expect(container.read(settingsProvider).searchDefaultDriveOverrides, isEmpty);
    });

    test('SharedItem respects can_download from Go backend and new provider types', () {
      final fromBackendFalse = SharedItem.fromJson({
        'remote': 'MyBox',
        'remote_type': 'box',
        'id': 'f1',
        'name': 'doc.pdf',
        'path': 'doc.pdf',
        'is_dir': false,
        'size': 123,
        'can_download': false,
      });
      expect(fromBackendFalse.canDownload, isFalse);
      expect(fromBackendFalse.supportsDirectDownload, isFalse);

      final fromBackendTrue = SharedItem.fromJson({
        'remote': 'MyMega',
        'remote_type': 'mega',
        'id': 'h1',
        'name': 'archive.zip',
        'path': 'archive.zip',
        'is_dir': false,
        'size': 999,
        'can_download': true,
      });
      expect(fromBackendTrue.canDownload, isTrue);
      expect(fromBackendTrue.supportsDirectDownload, isTrue);

      final koofrFallback = SharedItem.fromJson({
        'remote': 'MyKoofr',
        'remote_type': 'koofr',
        'id': 'm1:f.txt',
        'remote_drive_id': 'm1',
        'name': 'f.txt',
        'path': 'f.txt',
        'is_dir': false,
        'size': 10,
      });
      expect(koofrFallback.supportsDirectDownload, isTrue);

      final seafileMissingDrive = SharedItem.fromJson({
        'remote': 'MySeafile',
        'remote_type': 'seafile',
        'id': 's1',
        'name': 'f.txt',
        'path': 'f.txt',
        'is_dir': false,
        'size': 10,
      });
      expect(seafileMissingDrive.supportsDirectDownload, isFalse);
    });
  });
}
