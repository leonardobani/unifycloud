import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/shared_models.dart';
import 'package:unifycloud/src/models/sync_rule_model.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/device_mounts_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/sync_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/local_cloud_doc_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/thumbnail_service.dart';
import 'package:unifycloud/src/ui/screens/settings/sections/files_settings_section.dart';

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
  }) async {
    return store[key];
  }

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

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    store.remove(key);
  }
}

class _FakeWebDocRcloneService extends Fake implements RcloneService {
  final List<({String remote, String filePath, String fileId})> webUrlCalls =
      [];
  WebOpenUrlResult nextWebUrl = const WebOpenUrlResult();
  bool throwOnWebUrl = false;

  @override
  Future<WebOpenUrlResult> getWebOpenUrl({
    required String remote,
    String filePath = '',
    String fileId = '',
    String remoteDriveId = '',
  }) async {
    webUrlCalls.add((remote: remote, filePath: filePath, fileId: fileId));
    if (throwOnWebUrl) {
      throw Exception('offline');
    }
    return nextWebUrl;
  }

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    final outFile = File(dstPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsString('dummy exported docx bytes');
    return TransferJob(
      id: 'job_dl_1',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      status: TransferStatus.completed,
    );
  }

  @override
  Future<TransferJob> startSharedTransfer(SharedTransferRequest request) async {
    final outFile = File(request.dstPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsString('dummy shared export');
    return TransferJob(
      id: 'shared_dl_1',
      srcRemote: request.remote,
      srcPath: request.itemPath ?? request.itemName,
      dstRemote: request.dstRemote,
      dstPath: request.dstPath,
      status: TransferStatus.completed,
    );
  }

  @override
  Future<List<TransferJob>> getAllTransfers() async => const [];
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMountsNotifier extends Notifier<DeviceMountsState>
    implements DeviceMountsNotifier {
  @override
  DeviceMountsState build() => const DeviceMountsState();

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestApp extends StatelessWidget {
  const _TestApp({
    required this.child,
    this.overrides = const [],
  });

  final Widget child;
  final List<Override> overrides;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('local_cloud_doc_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('NativeWebAppMode settings & migration', () {
    test('defaults to cloudAndLocal and migrates legacy boolean JSON cleanly', () {
      const defaults = AppSettings();
      expect(defaults.nativeWebAppMode, NativeWebAppMode.cloudAndLocal);
      expect(defaults.openInNativeWebApps, isTrue);
      expect(defaults.openLocalInNativeWebApps, isTrue);

      final legacyFalse = AppSettings.fromJson(const {
        'open_in_native_web_apps': false,
      });
      expect(legacyFalse.nativeWebAppMode, NativeWebAppMode.off);
      expect(legacyFalse.openInNativeWebApps, isFalse);
      expect(legacyFalse.openLocalInNativeWebApps, isFalse);

      final legacyTrue = AppSettings.fromJson(const {
        'open_in_native_web_apps': true,
      });
      expect(legacyTrue.nativeWebAppMode, NativeWebAppMode.cloudAndLocal);

      final cloudOnly = defaults.copyWith(
        nativeWebAppMode: NativeWebAppMode.cloudOnly,
      );
      final restoredCloudOnly = AppSettings.fromJson(cloudOnly.toJson());
      expect(restoredCloudOnly.nativeWebAppMode, NativeWebAppMode.cloudOnly);
      expect(restoredCloudOnly.openInNativeWebApps, isTrue);
      expect(restoredCloudOnly.openLocalInNativeWebApps, isFalse);
      expect(restoredCloudOnly, equals(cloudOnly));
    });
  });

  group('LocalCloudDocParser (Layer 1)', () {
    test('parses Google Workspace JSON stubs (url & doc_id + resource_key)', () {
      final fromUrl = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Specs.gdoc',
        content: '{"url": "https://docs.google.com/open?id=1AbCdEfGhIjKlMnOp"}',
      );
      expect(
        fromUrl?.toString(),
        'https://docs.google.com/open?id=1AbCdEfGhIjKlMnOp',
      );

      final fromSheetId = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Budget.gsheet',
        content:
            '{"doc_id": "spreadsheet:1XyZ9876543210ab", "resource_key": "0-KeyABC123"}',
      );
      expect(
        fromSheetId?.toString(),
        'https://docs.google.com/spreadsheets/d/1XyZ9876543210ab/edit?resourcekey=0-KeyABC123',
      );

      final fromSlidesId = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Deck.gslides',
        content: '{"doc_id": "1SlidesId123456789"}',
      );
      expect(
        fromSlidesId?.toString(),
        'https://docs.google.com/presentation/d/1SlidesId123456789/edit',
      );
    });

    test('parses Dropbox Paper, .url, .webloc, .desktop Link, and .link.html', () {
      final paper = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Notes.paper',
        content: '{"url": "https://paper.dropbox.com/doc/Notes-12345"}',
      );
      expect(paper?.toString(), 'https://paper.dropbox.com/doc/Notes-12345');

      final urlShortcut = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Proposal.url',
        content: '[InternetShortcut]\r\nURL=https://1drv.ms/w/s!AbcDef123\r\n',
      );
      expect(urlShortcut?.toString(), 'https://1drv.ms/w/s!AbcDef123');

      final webloc = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Sheet.webloc',
        content: '''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>URL</key>
  <string>https://docs.google.com/spreadsheets/d/abc123456/edit?usp=sharing&amp;ouid=1</string>
</dict></plist>''',
      );
      expect(
        webloc?.toString(),
        'https://docs.google.com/spreadsheets/d/abc123456/edit?usp=sharing&ouid=1',
      );

      final desktopLink = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Doc.desktop',
        content: '''
[Desktop Entry]
Type=Link
Name=Roadmap
URL=https://contoso.sharepoint.com/:w:/r/sites/team/Roadmap.docx
''',
      );
      expect(
        desktopLink?.toString(),
        'https://contoso.sharepoint.com/:w:/r/sites/team/Roadmap.docx',
      );

      final linkHtml = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Meeting.link.html',
        content:
            '<html><head><meta http-equiv="refresh" content="0; url=https://docs.google.com/document/d/1DocHtml123456/edit"></head></html>',
      );
      expect(
        linkHtml?.toString(),
        'https://docs.google.com/document/d/1DocHtml123456/edit',
      );
    });

    test('rejects untrusted hosts, non-https schemes, Type=Application .desktop, and files > 64 KB', () async {
      expect(
        LocalCloudDocParser.extractCloudWebUrlFromContent(
          fileName: 'Evil.gdoc',
          content: '{"url": "https://evil.example.com/phish"}',
        ),
        isNull,
      );
      expect(
        LocalCloudDocParser.extractCloudWebUrlFromContent(
          fileName: 'HttpOnly.gdoc',
          content: '{"url": "http://docs.google.com/document/d/123456789/edit"}',
        ),
        isNull,
      );
      expect(
        LocalCloudDocParser.extractCloudWebUrlFromContent(
          fileName: 'Launcher.desktop',
          content: '''
[Desktop Entry]
Type=Application
Exec=/usr/bin/firefox
URL=https://docs.google.com/document/d/123456789/edit
''',
        ),
        isNull,
      );
      expect(
        LocalCloudDocParser.extractCloudWebUrlFromContent(
          fileName: 'RandomBookmark.url',
          content: '[InternetShortcut]\nURL=https://news.ycombinator.com/\n',
        ),
        isNull,
      );

      final oversized = File(p.join(tempDir.path, 'Huge.gdoc'));
      await oversized.writeAsString(
        '{"url": "https://docs.google.com/open?id=1AbCdEfGhIj", "pad": "${'a' * 70000}"}',
      );
      expect(
        await LocalCloudDocParser.extractCloudWebUrlFromFile(oversized.path),
        isNull,
      );
    });
  });

  group('LocalCloudDocRegistry (Layer 2) & FileOpenerService 3-layer integration', () {
    test('records Drive/OneDrive downloads, skips Crypt vaults, prunes on disconnect, and clears all', () async {
      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final reg = container.read(localCloudDocRegistryProvider.notifier);
      final dlPath = p.join(tempDir.path, 'Downloads', 'Plan.docx');

      await reg.recordDownload(
        localPath: dlPath,
        remote: 'MyDrive',
        remoteType: 'drive',
        remotePath: 'Work/Plan.docx',
        fileId: 'drive_id_42',
      );
      await reg.recordDownload(
        localPath: p.join(tempDir.path, 'Downloads', 'Secret.docx'),
        remote: 'MyVault',
        remoteType: 'crypt',
        remotePath: 'Secret.docx',
      );

      final found = reg.findForLocalPath(dlPath);
      expect(found, isNotNull);
      expect(found!.fileId, 'drive_id_42');
      expect(
        reg.findForLocalPath(p.join(tempDir.path, 'Downloads', 'Secret.docx')),
        isNull,
      );

      await reg.cacheWebUrl(dlPath, 'https://docs.google.com/document/d/drive_id_42/edit');
      expect(
        reg.findForLocalPath(dlPath)?.webUrl,
        'https://docs.google.com/document/d/drive_id_42/edit',
      );

      await reg.removeByRemote('MyDrive');
      expect(reg.findForLocalPath(dlPath), isNull);

      await reg.recordDownload(
        localPath: dlPath,
        remote: 'WorkOD',
        remoteType: 'onedrive',
        remotePath: 'Deck.pptx',
      );
      expect(reg.findForLocalPath(dlPath), isNotNull);
      await reg.clearAll();
      expect(reg.findForLocalPath(dlPath), isNull);
    });

    test('FileOpenerService opens Layer 1 (.gdoc), Layer 2 (downloaded), Layer 3 (synced) in browser on cloudAndLocal, respects cloudOnly/off/forceLocal, and falls back offline', () async {
      final storage = _InMemorySecureStorage();
      final rclone = _FakeWebDocRcloneService();
      final openedLocalPaths = <String>[];
      final openedWebUris = <Uri>[];

      final syncDir = Directory(p.join(tempDir.path, 'DriveSync'))..createSync();
      final vaultSyncDir = Directory(p.join(tempDir.path, 'VaultSync'))..createSync();
      final downloadsDir = Directory(p.join(tempDir.path, 'Downloads'))..createSync();

      // Layer 1: local .gdoc stub
      final gdocFile = File(p.join(tempDir.path, 'Roadmap.gdoc'))
        ..writeAsStringSync('{"url": "https://docs.google.com/document/d/1Roadmap12345/edit"}');

      // Layer 2: UnifyCloud-downloaded Google Doc (.docx)
      final downloadedDocx = File(p.join(downloadsDir.path, 'Notes.docx'))
        ..writeAsStringSync('exported docx');

      // Layer 3: UnifyCloud-synced OneDrive spreadsheet (.xlsx)
      final syncedXlsx = File(p.join(syncDir.path, 'Sub', 'Budget.xlsx'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('synced xlsx');

      // Crypt vault synced doc (must NEVER hit web app!)
      final vaultDocx = File(p.join(vaultSyncDir.path, 'Private.docx'))
        ..writeAsStringSync('vault docx');

      // Standalone local doc (no stub, no provenance, no sync rule)
      final standaloneDocx = File(p.join(tempDir.path, 'LocalOnly.docx'))
        ..writeAsStringSync('plain local docx');

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          rcloneServiceProvider.overrideWithValue(rclone),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(nativeWebAppMode: NativeWebAppMode.cloudAndLocal),
            ),
          ),
          cloudAccountsProvider.overrideWith(
            () => _FakeAccountsNotifier(
              const CloudAccountsState(
                remotes: [
                  CloudRemote(name: 'MyDrive', type: 'drive'),
                  CloudRemote(name: 'WorkOD', type: 'onedrive'),
                  CloudRemote(name: 'MyVault', type: 'crypt'),
                ],
              ),
            ),
          ),
          deviceMountsProvider.overrideWith(_FakeMountsNotifier.new),
          syncProvider.overrideWith(
            () => SyncNotifier([
              SyncRule(
                id: 'rule_od',
                name: 'OneDrive Sync',
                localPath: syncDir.path,
                remote: 'WorkOD',
                remotePath: 'Finance',
              ),
              SyncRule(
                id: 'rule_vault',
                name: 'Vault Sync',
                localPath: vaultSyncDir.path,
                remote: 'MyVault',
                remotePath: 'Secrets',
              ),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Seed Layer 2 download provenance via TransferNotifier.downloadFile
      await container.read(transferProvider.notifier).downloadFile(
            srcRemote: 'MyDrive',
            srcPath: 'Docs/Notes.docx',
            customTargetDir: downloadsDir.path,
            fileId: 'notes_id_99',
          );

      final ref = container.read(Provider<Ref>((ref) => ref));
      final opener = FileOpenerService(
        rcloneService: rclone,
        ref: ref,
        getTempDir: () async => tempDir,
        getVaultTempDir: () async => tempDir,
        openFile: (path) async {
          openedLocalPaths.add(path);
          return OpenResult();
        },
        openWebUrl: (uri) async {
          openedWebUris.add(uri);
          return true;
        },
      );

      // 1. Layer 1 (.gdoc) opens directly in browser with 0 network calls.
      final gdocItem = CloudItem(
        name: 'Roadmap.gdoc',
        path: gdocFile.path,
        isDir: false,
        size: gdocFile.lengthSync(),
      );
      expect(
        opener.isLocalWebAppCandidate(remote: 'local', item: gdocItem),
        isTrue,
      );
      await opener.openCloudItem(item: gdocItem, remote: 'local');
      expect(
        openedWebUris.last.toString(),
        'https://docs.google.com/document/d/1Roadmap12345/edit',
      );
      expect(openedLocalPaths, isEmpty);
      expect(rclone.webUrlCalls, isEmpty);

      // 2. Layer 2 (UnifyCloud downloaded .docx) resolves via GetWebOpenURL & caches webUrl.
      rclone.nextWebUrl = const WebOpenUrlResult(
        url: 'https://docs.google.com/document/d/notes_id_99/edit',
      );
      final dlItem = CloudItem(
        name: 'Notes.docx',
        path: downloadedDocx.path,
        isDir: false,
        size: downloadedDocx.lengthSync(),
      );
      expect(
        opener.isLocalWebAppCandidate(remote: 'local', item: dlItem),
        isTrue,
      );
      await opener.openCloudItem(item: dlItem, remote: 'local');
      expect(
        openedWebUris.last.toString(),
        'https://docs.google.com/document/d/notes_id_99/edit',
      );
      expect(rclone.webUrlCalls.length, 1);
      expect(rclone.webUrlCalls.last.fileId, 'notes_id_99');

      // Second open uses cached webUrl with 0 extra network calls!
      await opener.openCloudItem(item: dlItem, remote: 'local');
      expect(rclone.webUrlCalls.length, 1);

      // 3. Layer 3 (UnifyCloud synced OneDrive .xlsx) maps path through SyncRule.
      rclone.nextWebUrl = const WebOpenUrlResult(
        url: 'https://onedrive.live.com/edit.aspx?resid=budget_1',
      );
      final syncedItem = CloudItem(
        name: 'Budget.xlsx',
        path: syncedXlsx.path,
        isDir: false,
        size: syncedXlsx.lengthSync(),
      );
      expect(
        opener.isLocalWebAppCandidate(remote: 'local', item: syncedItem),
        isTrue,
      );
      await opener.openCloudItem(item: syncedItem, remote: 'local');
      expect(
        openedWebUris.last.toString(),
        'https://onedrive.live.com/edit.aspx?resid=budget_1',
      );
      expect(rclone.webUrlCalls.last.remote, 'WorkOD');
      expect(rclone.webUrlCalls.last.filePath, 'Finance/Sub/Budget.xlsx');

      // 4. Offline fallback for Layer 3 synced doc opens local file cleanly.
      rclone.throwOnWebUrl = true;
      await opener.openCloudItem(item: syncedItem, remote: 'local');
      expect(openedLocalPaths.last, syncedXlsx.path);
      rclone.throwOnWebUrl = false;

      // 5. Crypt vault sync rule NEVER calls getWebOpenUrl and opens locally.
      final callsBeforeVault = rclone.webUrlCalls.length;
      final vaultItem = CloudItem(
        name: 'Private.docx',
        path: vaultDocx.path,
        isDir: false,
        size: vaultDocx.lengthSync(),
      );
      expect(
        opener.isLocalWebAppCandidate(remote: 'local', item: vaultItem),
        isFalse,
      );
      await opener.openCloudItem(item: vaultItem, remote: 'local');
      expect(rclone.webUrlCalls.length, callsBeforeVault);
      expect(openedLocalPaths.last, vaultDocx.path);

      // 6. Standalone local .docx opens directly with local system app.
      final standaloneItem = CloudItem(
        name: 'LocalOnly.docx',
        path: standaloneDocx.path,
        isDir: false,
        size: standaloneDocx.lengthSync(),
      );
      expect(
        opener.isLocalWebAppCandidate(remote: 'local', item: standaloneItem),
        isFalse,
      );
      await opener.openCloudItem(item: standaloneItem, remote: 'local');
      expect(openedLocalPaths.last, standaloneDocx.path);

      // 7. forceLocal: true bypasses web app even on cloudAndLocal.
      openedLocalPaths.clear();
      await opener.openCloudItem(
        item: gdocItem,
        remote: 'local',
        forceLocal: true,
      );
      expect(openedLocalPaths, [gdocFile.path]);

      // 8. Mode = cloudOnly: local .gdoc opens locally on tap, while explicit openInWebApp works!
      await container
          .read(settingsProvider.notifier)
          .setNativeWebAppMode(NativeWebAppMode.cloudOnly);
      openedLocalPaths.clear();
      openedWebUris.clear();

      await opener.openCloudItem(item: gdocItem, remote: 'local');
      expect(openedLocalPaths, [gdocFile.path]);
      expect(openedWebUris, isEmpty);

      // Explicit context-menu "Open in web app" still opens in browser on cloudOnly!
      final explicitOk = await opener.openInWebApp(
        remote: 'local',
        item: gdocItem,
      );
      expect(explicitOk, isTrue);
      expect(
        openedWebUris.single.toString(),
        'https://docs.google.com/document/d/1Roadmap12345/edit',
      );

      // Cloud Google Doc STILL opens in browser on cloudOnly.
      openedWebUris.clear();
      rclone.nextWebUrl = const WebOpenUrlResult(
        url: 'https://docs.google.com/document/d/cloud_doc_1/edit',
      );
      await opener.openCloudItem(
        item: const CloudItem(
          name: 'RemoteDoc.docx',
          path: 'RemoteDoc.docx',
          isDir: false,
          size: 100,
          id: 'cloud_doc_1',
        ),
        remote: 'MyDrive',
      );
      expect(
        openedWebUris.single.toString(),
        'https://docs.google.com/document/d/cloud_doc_1/edit',
      );

      // 9. Mode = off: both cloud & local open locally.
      await container
          .read(settingsProvider.notifier)
          .setNativeWebAppMode(NativeWebAppMode.off);
      openedWebUris.clear();
      openedLocalPaths.clear();
      await opener.openCloudItem(item: gdocItem, remote: 'local');
      expect(openedWebUris, isEmpty);
      expect(openedLocalPaths, [gdocFile.path]);
    });
  });

  group('Settings UI: 3-way NativeWebAppMode dropdown', () {
    testWidgets('FilesSettingsSection switches between Cloud and local, Only cloud, and Off', (tester) async {
      late WidgetRef capturedRef;
      final storage = _InMemorySecureStorage();

      await tester.pumpWidget(
        _TestApp(
          overrides: [
            settingsStorageProvider.overrideWithValue(storage),
            settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
            cloudAccountsProvider.overrideWith(
              () => _FakeAccountsNotifier(const CloudAccountsState()),
            ),
            deviceMountsProvider.overrideWith(_FakeMountsNotifier.new),
          ],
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

      final dropdown = find.byKey(
        const ValueKey('settings_native_web_app_mode_dropdown'),
      );
      await tester.ensureVisible(dropdown);
      await tester.pumpAndSettle();
      expect(dropdown, findsOneWidget);
      expect(
        capturedRef.read(settingsProvider).nativeWebAppMode,
        NativeWebAppMode.cloudAndLocal,
      );

      // Switch to Only cloud
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Only cloud').last);
      await tester.pumpAndSettle();
      expect(
        capturedRef.read(settingsProvider).nativeWebAppMode,
        NativeWebAppMode.cloudOnly,
      );

      // Switch to Off
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Off').last);
      await tester.pumpAndSettle();
      expect(
        capturedRef.read(settingsProvider).nativeWebAppMode,
        NativeWebAppMode.off,
      );
    });
  });

  group('Unexportable Google Workspace items (.link.html / My Maps / Forms / Sites)', () {
    test('LocalCloudDocParser trusts Google My Maps, Colab, Looker Studio, Earth and rejects generic google.com paths', () {
      final myMap = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Copia di Lofoten Public.link.html',
        content:
            '<html><head><meta http-equiv="refresh" content="0; url=https://www.google.com/maps/d/edit?mid=1LofotenMap&usp=drivesdk" /></head></html>',
      );
      expect(
        myMap?.toString(),
        'https://www.google.com/maps/d/edit?mid=1LofotenMap&usp=drivesdk',
      );

      final colab = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Notebook.link.html',
        content:
            '<html><head><meta http-equiv="refresh" content="0; url=https://colab.research.google.com/drive/1ColabId123" /></head></html>',
      );
      expect(
        colab?.toString(),
        'https://colab.research.google.com/drive/1ColabId123',
      );

      final looker = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Dashboard.link.html',
        content:
            '<html><head><meta http-equiv="refresh" content="0; url=https://lookerstudio.google.com/reporting/abc" /></head></html>',
      );
      expect(
        looker?.toString(),
        'https://lookerstudio.google.com/reporting/abc',
      );

      // Generic google.com search/redirect URLs must remain rejected.
      final untrustedGooglePath = LocalCloudDocParser.extractCloudWebUrlFromContent(
        fileName: 'Redirect.link.html',
        content:
            '<html><head><meta http-equiv="refresh" content="0; url=https://www.google.com/url?q=https://evil.example.com" /></head></html>',
      );
      expect(untrustedGooglePath, isNull);
    });

    test('FileOpenerService opens Drive .link.html items directly in browser even when nativeWebAppMode is off', () async {
      final tempDir = await Directory.systemTemp.createTemp('uc_link_html_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final fakeRclone = _FakeWebDocRcloneService()
        ..nextWebUrl = const WebOpenUrlResult(
          url: 'https://www.google.com/maps/d/edit?mid=1LofotenMap',
          mimeType: 'application/vnd.google-apps.map',
        );
      final openedWebUris = <Uri>[];
      final openedLocalPaths = <String>[];

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(nativeWebAppMode: NativeWebAppMode.off),
            ),
          ),
          cloudAccountsProvider.overrideWith(
            () => _FakeAccountsNotifier(
              const CloudAccountsState(
                remotes: [
                  CloudRemote(name: 'MyGDrive', type: 'drive'),
                ],
              ),
            ),
          ),
          deviceMountsProvider.overrideWith(_FakeMountsNotifier.new),
          fileOpenerServiceProvider.overrideWith(
            (ref) => FileOpenerService(
              rcloneService: fakeRclone,
              ref: ref,
              getTempDir: () async => tempDir,
              getVaultTempDir: () async => tempDir,
              openFile: (path) async {
                openedLocalPaths.add(path);
                return OpenResult();
              },
              openWebUrl: (uri) async {
                openedWebUris.add(uri);
                return true;
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      const mapLinkItem = CloudItem(
        name: 'Copia di Lofoten Public.link.html',
        path: 'Trips/Copia di Lofoten Public.link.html',
        isDir: false,
        size: 240,
        mimeType: 'application/x-link-html',
        id: 'map_drive_id_42',
      );

      expect(FileOpenerService.isCloudLinkItem(mapLinkItem), isTrue);
      expect(
        FileOpenerService.isNativeWebAppEligible(
          remoteType: 'drive',
          item: mapLinkItem,
        ),
        isTrue,
      );
      expect(
        ThumbnailService.classifyFile(mapLinkItem),
        ThumbnailFileKind.officeDoc,
      );

      final opener = container.read(fileOpenerServiceProvider);
      await opener.openCloudItem(
        item: mapLinkItem,
        remote: 'MyGDrive',
        currentPath: 'Trips',
      );

      expect(
        openedWebUris.map((u) => u.toString()).toList(),
        ['https://www.google.com/maps/d/edit?mid=1LofotenMap'],
      );
      expect(openedLocalPaths, isEmpty);
      expect(fakeRclone.webUrlCalls, hasLength(1));
      expect(fakeRclone.webUrlCalls.single.fileId, 'map_drive_id_42');

      // Explicit forceLocal ("Download & open locally") downloads .link.html instead.
      await opener.openCloudItem(
        item: mapLinkItem,
        remote: 'MyGDrive',
        currentPath: 'Trips',
        forceLocal: true,
      );
      expect(openedLocalPaths, hasLength(1));
      expect(openedLocalPaths.single, endsWith('Copia di Lofoten Public.link.html'));
    });

    test('SharedItem distinguishes exportable vs unexportable Google Workspace items', () {
      const sharedMap = SharedItem(
        remote: 'MyGDrive',
        remoteType: 'drive',
        id: 'map_1',
        name: 'Copia di Lofoten Public',
        path: 'Copia di Lofoten Public',
        isDir: false,
        size: 0,
        mimeType: 'application/vnd.google-apps.map',
        webUrl: 'https://www.google.com/maps/d/edit?mid=1',
        isGoogleNativeDoc: true,
      );
      const sharedForm = SharedItem(
        remote: 'MyGDrive',
        remoteType: 'drive',
        id: 'form_1',
        name: 'Feedback',
        path: 'Feedback',
        isDir: false,
        size: 0,
        mimeType: 'application/vnd.google-apps.form',
        webUrl: 'https://docs.google.com/forms/d/1/edit',
        isGoogleNativeDoc: true,
      );
      const sharedDoc = SharedItem(
        remote: 'MyGDrive',
        remoteType: 'drive',
        id: 'doc_1',
        name: 'Itinerary',
        path: 'Itinerary',
        isDir: false,
        size: 0,
        mimeType: 'application/vnd.google-apps.document',
        webUrl: 'https://docs.google.com/document/d/1/edit',
        isGoogleNativeDoc: true,
      );

      expect(SharedItem.isExportableGoogleNativeMime(sharedMap.mimeType), isFalse);
      expect(sharedMap.exportExtension, isEmpty);
      expect(sharedMap.effectiveDownloadName, 'Copia di Lofoten Public');
      expect(sharedMap.supportsDirectDownload, isFalse);

      expect(SharedItem.isExportableGoogleNativeMime(sharedForm.mimeType), isFalse);
      expect(sharedForm.exportExtension, isEmpty);
      expect(sharedForm.supportsDirectDownload, isFalse);

      expect(SharedItem.isExportableGoogleNativeMime(sharedDoc.mimeType), isTrue);
      expect(sharedDoc.exportExtension, '.docx');
      expect(sharedDoc.effectiveDownloadName, 'Itinerary.docx');
      expect(sharedDoc.supportsDirectDownload, isTrue);
    });
  });
}
