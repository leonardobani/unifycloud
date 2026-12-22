import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/utils/url_utils.dart';

class _ExternalOpenSettingsNotifier extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(
        quickPeekEnabledTypes: {},
        dualPaneMode: DualPaneMode.off,
      );
}

class _DualPaneExternalOpenOffSettingsNotifier extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(
        quickPeekEnabledTypes: {},
        dualPaneMode: DualPaneMode.landscapeOnly,
        nativeWebAppMode: NativeWebAppMode.off,
      );
}

class MockRcloneService extends RcloneService {
  final List<Map<String, dynamic>> copyCalls = [];
  final List<Map<String, dynamic>> startTransferCalls = [];
  final List<String> cancelledJobIds = [];
  bool throwOnCopy = false;
  bool keepDownloadPending = false;
  int _nextJobNum = 1;

  @override
  Future<void> copyFile({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
  }) async {
    copyCalls.add({
      'srcRemote': srcRemote,
      'srcPath': srcPath,
      'dstRemote': dstRemote,
      'dstPath': dstPath,
    });
    if (throwOnCopy) {
      throw Exception('Copy download failed');
    }
    final f = File(dstPath);
    if (!f.existsSync()) {
      f.createSync(recursive: true);
      f.writeAsBytesSync(List.filled(100, 1));
    }
  }

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    final jobId = 'open_job_${_nextJobNum++}';
    startTransferCalls.add({
      'id': jobId,
      'srcRemote': srcRemote,
      'srcPath': srcPath,
      'dstRemote': dstRemote,
      'dstPath': dstPath,
    });
    if (throwOnCopy) {
      throw Exception('Copy download failed');
    }
    final f = File(dstPath);
    if (!f.existsSync()) {
      f.createSync(recursive: true);
      f.writeAsBytesSync(List.filled(100, 1));
    }
    return TransferJob(
      id: jobId,
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      status: keepDownloadPending
          ? TransferStatus.running
          : TransferStatus.completed,
      percentage: keepDownloadPending ? 25 : 100,
    );
  }

  @override
  Future<TransferJob?> getTransferProgress(String jobId) async {
    final call = startTransferCalls.where((c) => c['id'] == jobId).firstOrNull;
    if (call == null) return null;
    final cancelled = cancelledJobIds.contains(jobId);
    final status = cancelled
        ? TransferStatus.cancelled
        : (keepDownloadPending
            ? TransferStatus.running
            : TransferStatus.completed);
    return TransferJob(
      id: jobId,
      srcRemote: call['srcRemote'] as String,
      srcPath: call['srcPath'] as String,
      dstRemote: call['dstRemote'] as String,
      dstPath: call['dstPath'] as String,
      status: status,
      percentage: status == TransferStatus.completed ? 100 : 25,
    );
  }

  @override
  Future<bool> cancelTransfer(String jobId) async {
    cancelledJobIds.add(jobId);
    return true;
  }

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async =>
      const [];
}

class RecordedOpenCall {
  const RecordedOpenCall({
    required this.item,
    required this.remote,
    required this.currentPath,
    this.forceLocal = false,
  });

  final CloudItem item;
  final String? remote;
  final String? currentPath;
  final bool forceLocal;
}

class FakeFileOpenerService extends FileOpenerService {
  FakeFileOpenerService({required super.rcloneService, super.ref});
  final List<RecordedOpenCall> recordedOpens = [];
  final List<RecordedOpenCall> recordedWebOpens = [];

  @override
  Future<void> openCloudItem({
    BuildContext? context,
    required CloudItem item,
    String? remote,
    String? currentPath,
    bool forceLocal = false,
  }) async {
    recordedOpens.add(
      RecordedOpenCall(
        item: item,
        remote: remote,
        currentPath: currentPath,
        forceLocal: forceLocal,
      ),
    );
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
    recordedWebOpens.add(
      RecordedOpenCall(
        item: item,
        remote: remote,
        currentPath: currentPath,
      ),
    );
    return true;
  }
}

class FakeFileExplorerNotifier extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  FakeFileExplorerNotifier(this._initial);
  final FileExplorerState _initial;

  @override
  FileExplorerState build() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CancelableSlowFileOpenerService extends FileOpenerService {
  _CancelableSlowFileOpenerService({
    required super.rcloneService,
    required this.completer,
  });

  final Completer<void> completer;
  int cancelCalls = 0;

  @override
  Future<void> openCloudItem({
    BuildContext? context,
    required CloudItem item,
    String? remote,
    String? currentPath,
    bool forceLocal = false,
  }) =>
      completer.future;

  @override
  Future<void> cancelCurrentOpen() async {
    cancelCalls++;
  }
}

class FakeCloudAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  FakeCloudAccountsNotifier(this._initial);
  final CloudAccountsState _initial;

  @override
  CloudAccountsState build() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Path & Filename Sanitization Helpers', () {
    test('resolveRemoteItemPath resolves relative and subfolder paths without prefix duplication', () {
      expect(resolveRemoteItemPath('doc.pdf', ''), equals('doc.pdf'));
      expect(resolveRemoteItemPath('doc.pdf', '/'), equals('doc.pdf'));
      expect(resolveRemoteItemPath('doc.pdf', 'folder'), equals('folder/doc.pdf'));
      expect(resolveRemoteItemPath('folder/doc.pdf', 'folder'), equals('folder/doc.pdf'));
      expect(resolveRemoteItemPath('folder/doc.pdf', '/folder'), equals('folder/doc.pdf'));
      expect(resolveRemoteItemPath('/folder/doc.pdf', '/folder/'), equals('folder/doc.pdf'));
      expect(resolveRemoteItemPath('a/b/c.pdf', '/a/b'), equals('a/b/c.pdf'));
      expect(resolveRemoteItemPath('c.pdf', '/a/b'), equals('a/b/c.pdf'));
    });

    test('sanitizeLocalFileName strips traversal, backslashes, null bytes, trailing slashes, and dot segments', () {
      expect(sanitizeLocalFileName('../../evil.txt'), equals('evil.txt'));
      expect(sanitizeLocalFileName(r'..\..\win\secret.pdf'), equals('secret.pdf'));
      expect(sanitizeLocalFileName('evil\x00.txt'), equals('evil.txt'));
      expect(sanitizeLocalFileName('folder/sub/'), equals('sub'));
      expect(sanitizeLocalFileName('.'), equals('file'));
      expect(sanitizeLocalFileName('..'), equals('file'));
      expect(sanitizeLocalFileName('   ', fallback: 'preview_file'), equals('preview_file'));
      expect(sanitizeLocalFileName('', fallback: 'custom'), equals('custom'));
    });
  });

  group('FileOpenerService Unit Tests', () {
    late Directory tempDir;
    late MockRcloneService mockRclone;
    late List<String> openedFiles;
    late OpenResult mockResult;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('unify_file_opener_unit_');
      mockRclone = MockRcloneService();
      openedFiles = [];
      mockResult = OpenResult();
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('opens file without downloading if already cached with matching size', () async {
      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return mockResult;
        },
      );

      const item = CloudItem(
        name: 'document.pdf',
        path: 'document.pdf',
        size: 256,
        isDir: false,
      );
      final cachedFile = await service.getCachedFile(
        remote: 'MyDrive',
        item: item,
        fullSrcPath: 'document.pdf',
      );
      cachedFile.writeAsBytesSync(List.filled(256, 0));

      await service.openCloudItem(
        item: item,
        remote: 'MyDrive',
      );

      expect(mockRclone.copyCalls, isEmpty);
      expect(mockRclone.startTransferCalls, isEmpty);
      expect(openedFiles, equals([cachedFile.path]));
    });

    test('downloads file to preview cache when uncached or size mismatches', () async {
      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return mockResult;
        },
      );

      const item = CloudItem(
        name: 'document.pdf',
        path: 'Work/document.pdf',
        size: 256,
        isDir: false,
      );
      final expectedFile = await service.getCachedFile(
        remote: 'MyDrive',
        item: item,
        fullSrcPath: 'Work/document.pdf',
      );
      expectedFile.writeAsBytesSync(List.filled(50, 0));

      await service.openCloudItem(
        item: item,
        remote: 'MyDrive',
        currentPath: '/Work',
      );

      expect(mockRclone.startTransferCalls, hasLength(1));
      expect(mockRclone.startTransferCalls.first['srcRemote'], equals('MyDrive'));
      expect(mockRclone.startTransferCalls.first['srcPath'], equals('Work/document.pdf'));
      expect(mockRclone.startTransferCalls.first['dstRemote'], equals(''));
      expect(mockRclone.startTransferCalls.first['dstPath'], equals(expectedFile.path));
      expect(openedFiles, equals([expectedFile.path]));
    });

    test('cancelCurrentOpen aborts download transfer, removes partial file, and skips open',
        () async {
      mockRclone.keepDownloadPending = true;
      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return mockResult;
        },
      );

      final future = service.openCloudItem(
        item: const CloudItem(
          name: 'big.iso',
          path: 'Work/big.iso',
          size: 4096,
          isDir: false,
        ),
        remote: 'MyDrive',
        currentPath: '',
      );

      await Future<void>.delayed(const Duration(milliseconds: 80));
      await service.cancelCurrentOpen();
      await future;

      expect(mockRclone.cancelledJobIds, equals(['open_job_1']));
      expect(openedFiles, isEmpty);
      final partial = File(p.join(tempDir.path, 'unifycloud_previews', 'MyDrive', 'big.iso'));
      expect(partial.existsSync(), isFalse);
    });

    test('ignores directories when openCloudItem is called', () async {
      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return mockResult;
        },
      );

      await service.openCloudItem(
        item: const CloudItem(name: 'MyFolder', path: 'MyFolder', size: 0, isDir: true),
        remote: 'MyDrive',
      );

      expect(mockRclone.copyCalls, isEmpty);
      expect(openedFiles, isEmpty);
    });

    test('sanitizes remote name and traversal filenames for preview cache', () async {
      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        openFile: (path) async => mockResult,
      );

      final cached = await service.getCachedFile(
        remote: 'My Drive (Work) / 2026',
        item: const CloudItem(name: '../../evil\x00.txt', path: '../../evil.txt', size: 10, isDir: false),
      );
      final previewRoot = p.join(tempDir.path, 'unifycloud_previews', 'My_Drive__Work____2026');
      expect(p.isWithin(previewRoot, cached.path), isTrue);
      expect(p.basename(cached.path), equals('evil.txt'));
    });

    test('opens local files directly across alias remote names and relative currentPath', () async {
      final subDir = Directory(p.join(tempDir.path, 'local_sub'))..createSync();
      final absFile = File(p.join(tempDir.path, 'abs.txt'))..writeAsStringSync('abs');
      final relFile = File(p.join(subDir.path, 'rel.txt'))..writeAsStringSync('rel');

      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return mockResult;
        },
      );

      await service.openCloudItem(
        item: CloudItem(name: 'abs.txt', path: absFile.path, size: 3, isDir: false),
        remote: 'DiscoLocale',
      );
      await service.openCloudItem(
        item: const CloudItem(name: 'rel.txt', path: 'rel.txt', size: 3, isDir: false),
        remote: 'LocalDisk',
        currentPath: subDir.path,
      );

      expect(mockRclone.copyCalls, isEmpty);
      expect(openedFiles, equals([absFile.path, relFile.path]));
    });

    testWidgets('resolves local remote via cloudAccountsProvider and shows SnackBars for all OpenResult and error branches',
        (tester) async {
      final subDir = Directory(p.join(tempDir.path, 'vault_local'))..createSync();
      final localFile = File(p.join(subDir.path, 'secret.txt'))..writeAsStringSync('hi');

      late OpenResult nextResult;
      late BuildContext capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(mockRclone),
            cloudAccountsProvider.overrideWith(
              () => FakeCloudAccountsNotifier(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'Telefono', type: 'local')],
                ),
              ),
            ),
            fileExplorerProvider.overrideWith(
              () => FakeFileExplorerNotifier(
                FileExplorerState(currentRemote: 'Telefono', currentPath: subDir.path),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(capturedContext);
      final opener = FileOpenerService(
        rcloneService: mockRclone,
        ref: container.read(fileOpenerServiceProvider).ref,
        getTempDir: () async => tempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return nextResult;
        },
      );

      // 1. Custom-named local remote reads remote & currentPath from fileExplorerProvider
      nextResult = OpenResult(type: ResultType.noAppToOpen);
      await opener.openCloudItem(
        context: capturedContext,
        item: const CloudItem(name: 'secret.txt', path: 'secret.txt', size: 2, isDir: false),
      );
      await tester.pump();
      expect(openedFiles, equals([localFile.path]));
      expect(find.textContaining('secret.txt'), findsOneWidget);
      ScaffoldMessenger.of(capturedContext).clearSnackBars();

      // 2. permissionDenied
      nextResult = OpenResult(type: ResultType.permissionDenied);
      await opener.openCloudItem(
        context: capturedContext,
        item: const CloudItem(name: 'secret.txt', path: 'secret.txt', size: 2, isDir: false),
      );
      await tester.pump();
      expect(find.text('Permission denied to open file with system app.'), findsOneWidget);
      ScaffoldMessenger.of(capturedContext).clearSnackBars();

      // 3. 'there are some errors' maps to noDefaultAppFound
      nextResult = OpenResult(type: ResultType.error, message: 'there are some errors');
      await opener.openCloudItem(
        context: capturedContext,
        item: const CloudItem(name: 'secret.txt', path: 'secret.txt', size: 2, isDir: false),
      );
      await tester.pump();
      expect(find.textContaining('No default application found'), findsOneWidget);
      ScaffoldMessenger.of(capturedContext).clearSnackBars();

      // 4. Custom error message preserved
      nextResult = OpenResult(type: ResultType.fileNotFound, message: 'Missing target');
      await opener.openCloudItem(
        context: capturedContext,
        item: const CloudItem(name: 'secret.txt', path: 'secret.txt', size: 2, isDir: false),
      );
      await tester.pump();
      expect(find.textContaining('Missing target'), findsOneWidget);
      ScaffoldMessenger.of(capturedContext).clearSnackBars();

      // 5. Empty remote with missing local file shows noCloudSelected
      await opener.openCloudItem(
        context: capturedContext,
        remote: '',
        currentPath: '',
        item: const CloudItem(name: 'missing.bin', path: 'missing.bin', size: 10, isDir: false),
      );
      await tester.pump();
      expect(find.text('No cloud selected.'), findsOneWidget);
      ScaffoldMessenger.of(capturedContext).clearSnackBars();

      // 6. Remote download error queues errorOpeningFile SnackBar after downloading SnackBar
      mockRclone.throwOnCopy = true;
      await opener.openCloudItem(
        context: capturedContext,
        remote: 'CloudDrive',
        currentPath: '',
        item: const CloudItem(name: 'remote.bin', path: 'remote.bin', size: 10, isDir: false),
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.textContaining('Copy download failed'), findsOneWidget);
    });
  });

  group('FileExplorerScreen File Opening Integration Tests', () {
    Widget buildExplorerApp({
      required MockRcloneService mockRclone,
      required FakeFileOpenerService fakeFileOpener,
      required List<CloudItem> items,
    }) {
      return ProviderScope(
        overrides: [
          rcloneServiceProvider.overrideWithValue(mockRclone),
          fileOpenerServiceProvider.overrideWithValue(fakeFileOpener),
          fileExplorerProvider.overrideWith(
            () => FakeFileExplorerNotifier(
              FileExplorerState(
                currentRemote: 'MyDrive',
                currentPath: 'Work',
                items: items,
              ),
            ),
          ),
          cloudAccountsProvider.overrideWith(
            () => FakeCloudAccountsNotifier(
              const CloudAccountsState(
                remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
              ),
            ),
          ),
          settingsProvider.overrideWith(
            _ExternalOpenSettingsNotifier.new,
          ),
        ],
        child: const MaterialApp(home: FileExplorerScreen()),
      );
    }

    testWidgets('tapping file, 3-dots menu, and right-click pass exact remote and currentPath',
        (tester) async {
      final mockRclone = MockRcloneService();
      final fakeFileOpener = FakeFileOpenerService(rcloneService: mockRclone);

      const pdfItem = CloudItem(name: 'manual.pdf', path: 'Work/manual.pdf', size: 5000, isDir: false);
      const txtItem = CloudItem(name: 'notes.txt', path: 'Work/notes.txt', size: 200, isDir: false);

      await tester.pumpWidget(
        buildExplorerApp(
          mockRclone: mockRclone,
          fakeFileOpener: fakeFileOpener,
          items: const [pdfItem, txtItem],
        ),
      );
      await tester.pumpAndSettle();

      // 1. Tap PDF -> opens with system viewer
      await tester.tap(find.text('manual.pdf'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedOpens, hasLength(1));
      expect(fakeFileOpener.recordedOpens.last.item.name, equals('manual.pdf'));
      expect(fakeFileOpener.recordedOpens.last.remote, equals('MyDrive'));
      expect(fakeFileOpener.recordedOpens.last.currentPath, equals('Work'));

      // 2. Tap non-PDF -> opens with system viewer
      await tester.tap(find.text('notes.txt'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedOpens, hasLength(2));
      expect(fakeFileOpener.recordedOpens.last.item.name, equals('notes.txt'));

      // 3. 3-dots menu "Open with system app"
      await tester.tap(find.byTooltip('Options for manual.pdf'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open with system app'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedOpens, hasLength(3));
      expect(fakeFileOpener.recordedOpens.last.item.name, equals('manual.pdf'));

      // 4. Right-click context menu "Open with system app"
      await tester.tap(find.text('notes.txt'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open with system app'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedOpens, hasLength(4));
      expect(fakeFileOpener.recordedOpens.last.item.name, equals('notes.txt'));
      expect(fakeFileOpener.recordedOpens.last.remote, equals('MyDrive'));
      expect(fakeFileOpener.recordedOpens.last.currentPath, equals('Work'));
    });

    testWidgets(
        'FileExplorerScreen displays cancelable circular progress dialog and closes immediately on Cancel',
        (tester) async {
      final mockRclone = MockRcloneService();
      final completer = Completer<void>();
      final slowOpener = _CancelableSlowFileOpenerService(
        rcloneService: mockRclone,
        completer: completer,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(mockRclone),
            fileOpenerServiceProvider.overrideWithValue(slowOpener),
            fileExplorerProvider.overrideWith(
              () => FakeFileExplorerNotifier(
                const FileExplorerState(
                  currentRemote: 'MyDrive',
                  currentPath: 'Work',
                  items: [
                    CloudItem(
                      name: 'movie.mkv',
                      path: 'Work/movie.mkv',
                      size: 102400,
                      isDir: false,
                    ),
                  ],
                ),
              ),
            ),
            cloudAccountsProvider.overrideWith(
              () => FakeCloudAccountsNotifier(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
                ),
              ),
            ),
            settingsProvider.overrideWith(
              _ExternalOpenSettingsNotifier.new,
            ),
          ],
          child: const MaterialApp(
            home: FileExplorerScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('movie.mkv'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final cancelBtn = find.byKey(const ValueKey('file_open_cancel_button'));
      expect(cancelBtn, findsOneWidget);

      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();

      expect(slowOpener.cancelCalls, equals(1));
      expect(find.byType(AlertDialog), findsNothing);

      completer.complete();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'Dual-Pane Commander Mode isolates file opening across Left and Right panes and prioritizes Open in web app for Drive .link.html',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final mockRclone = MockRcloneService();
      late FakeFileOpenerService fakeFileOpener;

      const leftMapLink = CloudItem(
        name: 'Copia di Lofoten Public.link.html',
        path: 'Trips/Copia di Lofoten Public.link.html',
        size: 235,
        isDir: false,
        mimeType: 'application/x-link-html',
        id: 'map_id_1',
      );
      const rightArchive = CloudItem(
        name: 'backup_2026.tar.gz',
        path: 'Snapshots/backup_2026.tar.gz',
        size: 40960,
        isDir: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(mockRclone),
            fileOpenerServiceProvider.overrideWith((ref) {
              fakeFileOpener = FakeFileOpenerService(
                rcloneService: mockRclone,
                ref: ref,
              );
              return fakeFileOpener;
            }),
            fileExplorerProvider.overrideWith(
              () => FakeFileExplorerNotifier(
                const FileExplorerState(
                  currentRemote: 'MyDrive',
                  currentPath: 'Trips',
                  items: [leftMapLink],
                ),
              ),
            ),
            secondaryFileExplorerProvider.overrideWith(
              () => FakeFileExplorerNotifier(
                const FileExplorerState(
                  currentRemote: 'BackupS3',
                  currentPath: 'Snapshots',
                  items: [rightArchive],
                ),
              ),
            ),
            cloudAccountsProvider.overrideWith(
              () => FakeCloudAccountsNotifier(
                const CloudAccountsState(
                  remotes: [
                    CloudRemote(name: 'MyDrive', type: 'drive'),
                    CloudRemote(name: 'BackupS3', type: 's3'),
                  ],
                ),
              ),
            ),
            settingsProvider.overrideWith(
              _DualPaneExternalOpenOffSettingsNotifier.new,
            ),
          ],
          child: const MaterialApp(home: FileExplorerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Tap file in Right Pane -> dispatches BackupS3 + Snapshots (never Left Pane's MyDrive/Trips)
      await tester.tap(find.text('backup_2026.tar.gz'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedOpens, hasLength(1));
      expect(fakeFileOpener.recordedOpens.single.remote, 'BackupS3');
      expect(fakeFileOpener.recordedOpens.single.currentPath, 'Snapshots');
      expect(
        fakeFileOpener.recordedOpens.single.item.name,
        'backup_2026.tar.gz',
      );

      // 2. Right-click Drive .link.html in Left Pane -> shows "Open in web app" first even with NativeWebAppMode.off
      await tester.tap(
        find.text('Copia di Lofoten Public.link.html'),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Open in web app'), findsOneWidget);
      expect(find.text('Download & open locally'), findsOneWidget);

      await tester.tap(find.text('Open in web app'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedWebOpens, hasLength(1));
      expect(fakeFileOpener.recordedWebOpens.single.remote, 'MyDrive');
      expect(fakeFileOpener.recordedWebOpens.single.currentPath, 'Trips');

      // 3. Right-click Drive .link.html -> "Download & open locally" dispatches forceLocal: true
      await tester.tap(
        find.text('Copia di Lofoten Public.link.html'),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download & open locally'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedOpens, hasLength(2));
      expect(fakeFileOpener.recordedOpens.last.remote, 'MyDrive');
      expect(fakeFileOpener.recordedOpens.last.currentPath, 'Trips');
      expect(fakeFileOpener.recordedOpens.last.forceLocal, isTrue);
    });

    test('isPdf accurately detects PDF files by extension or mimeType', () {
      expect(
        FileOpenerService.isPdf(const CloudItem(name: 'doc.pdf', path: 'doc.pdf', size: 10, isDir: false)),
        isTrue,
      );
      expect(
        FileOpenerService.isPdf(const CloudItem(name: 'REPORT.PDF', path: 'REPORT.PDF', size: 10, isDir: false)),
        isTrue,
      );
      expect(
        FileOpenerService.isPdf(
          const CloudItem(
            name: 'unknown_ext',
            path: 'unknown_ext',
            size: 10,
            isDir: false,
            mimeType: 'application/pdf',
          ),
        ),
        isTrue,
      );
      expect(
        FileOpenerService.isPdf(const CloudItem(name: 'photo.jpg', path: 'photo.jpg', size: 10, isDir: false)),
        isFalse,
      );
      expect(
        FileOpenerService.isPdf(const CloudItem(name: 'code.dart', path: 'code.dart', size: 10, isDir: false)),
        isFalse,
      );
    });
  });

  group('Preview Cache Isolation, Staleness & Policy Eviction Tests', () {
    late Directory tempDir;
    late Directory vaultTempDir;
    late MockRcloneService mockRclone;
    late List<String> openedFiles;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('unify_preview_policy_');
      vaultTempDir = Directory.systemTemp.createTempSync('unify_vault_policy_');
      mockRclone = MockRcloneService();
      openedFiles = [];
    });

    tearDown(() {
      for (final d in [tempDir, vaultTempDir]) {
        if (d.existsSync()) {
          try {
            d.deleteSync(recursive: true);
          } catch (_) {}
        }
      }
    });

    test('same-name files in different folders do not collide in preview cache', () async {
      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        getVaultTempDir: () async => vaultTempDir,
        openFile: (path) async => OpenResult(),
      );

      final workFile = await service.getCachedFile(
        remote: 'MyDrive',
        item: const CloudItem(name: 'report.pdf', path: 'Work/report.pdf', size: 10, isDir: false),
        fullSrcPath: 'Work/report.pdf',
      );
      final personalFile = await service.getCachedFile(
        remote: 'MyDrive',
        item: const CloudItem(name: 'report.pdf', path: 'Personal/report.pdf', size: 10, isDir: false),
        fullSrcPath: 'Personal/report.pdf',
      );

      expect(workFile.path, isNot(equals(personalFile.path)));
      expect(p.basename(workFile.path), equals('report.pdf'));
      expect(p.basename(personalFile.path), equals('report.pdf'));
    });

    test('crypt vault previews are isolated in vault temp dir and wiped by clearVaultPreviews', () async {
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(mockRclone),
          cloudAccountsProvider.overrideWith(
            () => FakeCloudAccountsNotifier(
              const CloudAccountsState(
                remotes: [
                  CloudRemote(name: 'SecretVault', type: 'crypt'),
                  CloudRemote(name: 'MyDrive', type: 'drive'),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final service = FileOpenerService(
        rcloneService: mockRclone,
        ref: container.read(fileOpenerServiceProvider).ref,
        getTempDir: () async => tempDir,
        getVaultTempDir: () async => vaultTempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return OpenResult();
        },
      );

      await service.openCloudItem(
        remote: 'SecretVault',
        item: const CloudItem(name: 'keys.txt', path: 'keys.txt', size: 5, isDir: false),
      );
      await service.openCloudItem(
        remote: 'MyDrive',
        item: const CloudItem(name: 'readme.txt', path: 'readme.txt', size: 5, isDir: false),
      );

      final vaultRoot = p.join(vaultTempDir.path, FileOpenerService.vaultCacheFolderName);
      final regularRoot = p.join(tempDir.path, FileOpenerService.regularCacheFolderName);
      expect(p.isWithin(vaultRoot, openedFiles[0]), isTrue);
      expect(p.isWithin(regularRoot, openedFiles[1]), isTrue);

      await service.clearVaultPreviews();
      expect(Directory(vaultRoot).existsSync(), isFalse);
      expect(File(openedFiles[1]).existsSync(), isTrue);
    });

    test('stale cached preview with newer remote modTime is re-downloaded even with same size', () async {
      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        getVaultTempDir: () async => vaultTempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return OpenResult();
        },
      );

      final olderTime = DateTime.utc(2025, 1, 1, 12);
      final newerTime = DateTime.utc(2026, 6, 1, 12);
      final item = CloudItem(
        name: 'notes.txt',
        path: 'notes.txt',
        size: 10,
        isDir: false,
        modTime: newerTime,
      );

      final cachedFile = await service.getCachedFile(
        remote: 'MyDrive',
        item: item,
        fullSrcPath: 'notes.txt',
      );
      cachedFile.writeAsBytesSync(List.filled(10, 65));
      cachedFile.setLastModifiedSync(olderTime);

      await service.openCloudItem(remote: 'MyDrive', item: item);
      expect(mockRclone.startTransferCalls, hasLength(1));
    });

    test('enforcePreviewCachePolicy supports both time-based TTL and size-based LRU eviction', () async {
      final now = DateTime.utc(2026, 12, 3, 12);
      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        getVaultTempDir: () async => vaultTempDir,
        openFile: (path) async => OpenResult(),
        clock: () => now,
      );

      final oldFile = await service.getCachedFile(
        remote: 'MyDrive',
        item: const CloudItem(name: 'old.bin', path: 'old.bin', size: 1000, isDir: false),
        fullSrcPath: 'old.bin',
      );
      oldFile.writeAsBytesSync(List.filled(1000, 1));
      oldFile.setLastModifiedSync(now.subtract(const Duration(hours: 10)));

      final midFile = await service.getCachedFile(
        remote: 'MyDrive',
        item: const CloudItem(name: 'mid.bin', path: 'mid.bin', size: 1000, isDir: false),
        fullSrcPath: 'mid.bin',
      );
      midFile.writeAsBytesSync(List.filled(1000, 2));
      midFile.setLastModifiedSync(now.subtract(const Duration(hours: 3)));

      final freshFile = await service.getCachedFile(
        remote: 'MyDrive',
        item: const CloudItem(name: 'fresh.bin', path: 'fresh.bin', size: 1000, isDir: false),
        fullSrcPath: 'fresh.bin',
      );
      freshFile.writeAsBytesSync(List.filled(1000, 3));
      freshFile.setLastModifiedSync(now.subtract(const Duration(minutes: 30)));

      // 1. Time mode (maxAgeHours = 6): deletes oldFile (10h), retains midFile (3h) & freshFile (30m)
      await service.enforcePreviewCachePolicy(
        mode: PreviewCacheEvictionMode.time,
        maxAgeHours: 6,
      );
      expect(oldFile.existsSync(), isFalse);
      expect(midFile.existsSync(), isTrue);
      expect(freshFile.existsSync(), isTrue);

      // 2. Size mode (maxBytesOverride = 1200): evicts LRU midFile (3h), retains freshFile (1000 <= 1200)
      await service.enforcePreviewCachePolicy(
        mode: PreviewCacheEvictionMode.size,
        maxBytesOverride: 1200,
      );
      expect(midFile.existsSync(), isFalse);
      expect(freshFile.existsSync(), isTrue);
    });

    test('getRegularPreviewCacheStats includes disk thumbnails and findCachedRegularPreview checks modTime', () async {
      final now = DateTime.utc(2026, 12, 7, 12);
      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        getVaultTempDir: () async => vaultTempDir,
        openFile: (path) async => OpenResult(),
        clock: () => now,
      );

      final item = CloudItem(
        name: 'photo.jpg',
        path: 'photo.jpg',
        size: 500,
        isDir: false,
        modTime: now.subtract(const Duration(minutes: 10)),
      );
      final cached = await service.getCachedFile(
        remote: 'MyDrive',
        item: item,
        fullSrcPath: 'photo.jpg',
      );
      cached.writeAsBytesSync(List.filled(500, 7));
      cached.setLastModifiedSync(now.subtract(const Duration(minutes: 5)));

      // Add a disk thumbnail file in the sibling thumbnail cache folder.
      final thumbDir = Directory(
        p.join(tempDir.path, FileOpenerService.thumbnailCacheFolderName, 'MyDrive'),
      )..createSync(recursive: true);
      File(p.join(thumbDir.path, 'abc.thumb'))
          .writeAsBytesSync(List.filled(300, 9));

      final stats = await service.getRegularPreviewCacheStats();
      expect(stats.fileCount, 2);
      expect(stats.totalBytes, 800);

      // Fresh remote modTime -> hit
      expect(
        await service.findCachedRegularPreview(
          remote: 'MyDrive',
          item: item,
          fullSrcPath: 'photo.jpg',
        ),
        isNotNull,
      );

      // Newer remote modTime with identical byte size -> stale miss
      final updatedItem = CloudItem(
        name: 'photo.jpg',
        path: 'photo.jpg',
        size: 500,
        isDir: false,
        modTime: now,
      );
      expect(
        await service.findCachedRegularPreview(
          remote: 'MyDrive',
          item: updatedItem,
          fullSrcPath: 'photo.jpg',
        ),
        isNull,
      );
    });

    test('UrlUtils rejects control characters and enforces HTTPS helper', () {
      expect(
        UrlUtils.isValidWebUrl(Uri.parse('https://docs.google.com/document/d/1')),
        isTrue,
      );
      expect(
        UrlUtils.isValidHttpsUrl(Uri.parse('https://docs.google.com/document/d/1')),
        isTrue,
      );
      expect(
        UrlUtils.isValidHttpsUrl(Uri.parse('http://docs.google.com/document/d/1')),
        isFalse,
      );
      expect(
        UrlUtils.isValidWebUrl(Uri(scheme: 'https', host: 'example.com', path: '/a\nb')),
        isFalse,
      );
    });
  });
}
