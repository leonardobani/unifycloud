import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';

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
}

class RecordedOpenCall {
  const RecordedOpenCall({
    required this.item,
    required this.remote,
    required this.currentPath,
    required this.isQuickPeek,
  });

  final CloudItem item;
  final String? remote;
  final String? currentPath;
  final bool isQuickPeek;
}

class FakeFileOpenerService extends FileOpenerService {
  FakeFileOpenerService({required super.rcloneService});
  final List<RecordedOpenCall> recordedOpens = [];

  @override
  Future<void> openCloudItem({
    BuildContext? context,
    required CloudItem item,
    String? remote,
    String? currentPath,
    bool isQuickPeek = false,
  }) async {
    recordedOpens.add(
      RecordedOpenCall(
        item: item,
        remote: remote,
        currentPath: currentPath,
        isQuickPeek: isQuickPeek,
      ),
    );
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
    bool isQuickPeek = false,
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
      final cachedDir = Directory(p.join(tempDir.path, 'unifycloud_previews', 'MyDrive'));
      cachedDir.createSync(recursive: true);
      final cachedFile = File(p.join(cachedDir.path, 'document.pdf'))
        ..writeAsBytesSync(List.filled(256, 0));

      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return mockResult;
        },
      );

      await service.openCloudItem(
        item: const CloudItem(name: 'document.pdf', path: 'document.pdf', size: 256, isDir: false),
        remote: 'MyDrive',
      );

      expect(mockRclone.copyCalls, isEmpty);
      expect(openedFiles, equals([cachedFile.path]));
    });

    test('downloads file to preview cache when uncached or size mismatches', () async {
      final cachedDir = Directory(p.join(tempDir.path, 'unifycloud_previews', 'MyDrive'));
      cachedDir.createSync(recursive: true);
      File(p.join(cachedDir.path, 'document.pdf')).writeAsBytesSync(List.filled(50, 0));

      final service = FileOpenerService(
        rcloneService: mockRclone,
        getTempDir: () async => tempDir,
        openFile: (path) async {
          openedFiles.add(path);
          return mockResult;
        },
      );

      await service.openCloudItem(
        item: const CloudItem(name: 'document.pdf', path: 'Work/document.pdf', size: 256, isDir: false),
        remote: 'MyDrive',
        currentPath: '/Work',
      );

      expect(mockRclone.startTransferCalls, hasLength(1));
      expect(mockRclone.startTransferCalls.first['srcRemote'], equals('MyDrive'));
      expect(mockRclone.startTransferCalls.first['srcPath'], equals('Work/document.pdf'));
      expect(mockRclone.startTransferCalls.first['dstRemote'], equals(''));
      final expectedPath = p.join(cachedDir.path, 'document.pdf');
      expect(mockRclone.startTransferCalls.first['dstPath'], equals(expectedPath));
      expect(openedFiles, equals([expectedPath]));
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
        ],
        child: const MaterialApp(home: FileExplorerScreen()),
      );
    }

    testWidgets('tapping file, 3-dots menu, and right-click pass exact remote, currentPath, and isQuickPeek',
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

      // 1. Tap PDF -> opens with system viewer (isQuickPeek defaults to false)
      await tester.tap(find.text('manual.pdf'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedOpens, hasLength(1));
      expect(fakeFileOpener.recordedOpens.last.item.name, equals('manual.pdf'));
      expect(fakeFileOpener.recordedOpens.last.remote, equals('MyDrive'));
      expect(fakeFileOpener.recordedOpens.last.currentPath, equals('Work'));
      expect(fakeFileOpener.recordedOpens.last.isQuickPeek, isFalse);

      // 2. Tap non-PDF -> opens with isQuickPeek = false
      await tester.tap(find.text('notes.txt'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedOpens, hasLength(2));
      expect(fakeFileOpener.recordedOpens.last.item.name, equals('notes.txt'));
      expect(fakeFileOpener.recordedOpens.last.isQuickPeek, isFalse);

      // 3. 3-dots menu "Open with system app" -> opens with isQuickPeek = false
      await tester.tap(find.byTooltip('Options for manual.pdf'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open with system app'));
      await tester.pumpAndSettle();
      expect(fakeFileOpener.recordedOpens, hasLength(3));
      expect(fakeFileOpener.recordedOpens.last.item.name, equals('manual.pdf'));
      expect(fakeFileOpener.recordedOpens.last.isQuickPeek, isFalse);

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
}
