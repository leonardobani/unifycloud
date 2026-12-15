import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';

class _FakeRcloneServiceForUpload extends Fake implements RcloneService {
  final List<Map<String, dynamic>> recordedTransfers = [];
  final List<Map<String, String>> recordedMakeDirs = [];
  bool throwOnTransfer = false;

  @override
  Future<List<TransferJob>> getAllTransfers() async => [];

  @override
  Future<void> makeDir({required String remote, required String dirPath}) async {
    recordedMakeDirs.add({'remote': remote, 'dirPath': dirPath});
  }

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    if (throwOnTransfer) {
      throw Exception('transfer rpc rejected');
    }
    recordedTransfers.add({
      'srcRemote': srcRemote,
      'srcPath': srcPath,
      'dstRemote': dstRemote,
      'dstPath': dstPath,
      'isMove': isMove,
    });

    return TransferJob(
      id: 'job_upload_${recordedTransfers.length}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      totalBytes: 2048,
    );
  }
}

class _FakeFileExplorerNotifier extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _FakeFileExplorerNotifier(this._initial);
  final FileExplorerState _initial;

  int refreshCalls = 0;

  @override
  FileExplorerState build() => _initial;

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCloudAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _FakeCloudAccountsNotifier(this._initial);
  final CloudAccountsState _initial;

  @override
  CloudAccountsState build() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockUploadTransferNotifier extends TransferNotifier {
  final List<({String dstRemote, String dstPath, String dialogTitle})>
      pickFilesCalls = [];
  final List<({String dstRemote, String dstPath, String dialogTitle})>
      pickFolderCalls = [];
  List<TransferJob> jobsToReturn = const [];
  Object? errorToThrow;

  @override
  TransferState build() => const TransferState();

  @override
  Future<List<TransferJob>> pickAndUploadFiles({
    required String dstRemote,
    required String dstPath,
    String dialogTitle = 'Select files to upload to Cloud',
  }) async {
    pickFilesCalls.add((
      dstRemote: dstRemote,
      dstPath: dstPath,
      dialogTitle: dialogTitle,
    ));
    if (errorToThrow != null) throw errorToThrow!;
    return jobsToReturn;
  }

  @override
  Future<List<TransferJob>> pickAndUploadFolder({
    required String dstRemote,
    required String dstPath,
    String dialogTitle = 'Select folder to upload to Cloud',
  }) async {
    pickFolderCalls.add((
      dstRemote: dstRemote,
      dstPath: dstPath,
      dialogTitle: dialogTitle,
    ));
    if (errorToThrow != null) throw errorToThrow!;
    return jobsToReturn;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TransferNotifier.uploadDirectory, uploadFile & uploadFiles Tests', () {
    late Directory tempBaseDir;
    late _FakeRcloneServiceForUpload fakeRclone;

    setUp(() async {
      tempBaseDir = await Directory.systemTemp.createTemp('unify_upload_folder_');
      fakeRclone = _FakeRcloneServiceForUpload();
    });

    tearDown(() async {
      if (tempBaseDir.existsSync()) {
        try {
          tempBaseDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('uploadDirectory scans recursively, creates subdirs, preserves hierarchy, and updates state',
        () async {
      final projectDir = Directory(p.join(tempBaseDir.path, 'ProjectFolder'))
        ..createSync(recursive: true);
      final readme = File(p.join(projectDir.path, 'readme.txt'))
        ..writeAsStringSync('Hello World');
      final srcDir = Directory(p.join(projectDir.path, 'src'))
        ..createSync(recursive: true);
      final mainDart = File(p.join(srcDir.path, 'main.dart'))
        ..writeAsStringSync('void main() {}');
      final assetsDir = Directory(p.join(srcDir.path, 'assets'))
        ..createSync(recursive: true);
      final iconPng = File(p.join(assetsDir.path, 'icon.png'))
        ..writeAsStringSync('PNG_DATA');
      Directory(p.join(projectDir.path, 'empty_sub')).createSync(recursive: true);

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      final jobs = await notifier.uploadDirectory(
        directory: projectDir,
        dstRemote: 'GoogleDrive',
        dstPath: 'WorkDocs',
      );

      expect(jobs, hasLength(3));
      expect(container.read(transferProvider).transfers, hasLength(3));
      expect(
        fakeRclone.recordedMakeDirs.map((d) => d['dirPath']),
        containsAll([
          'WorkDocs/ProjectFolder',
          'WorkDocs/ProjectFolder/src',
          'WorkDocs/ProjectFolder/src/assets',
          'WorkDocs/ProjectFolder/empty_sub',
        ]),
      );

      expect(
        fakeRclone.recordedTransfers.map((t) => t['dstPath']),
        containsAll([
          'WorkDocs/ProjectFolder/readme.txt',
          'WorkDocs/ProjectFolder/src/main.dart',
          'WorkDocs/ProjectFolder/src/assets/icon.png',
        ]),
      );
      expect(
        fakeRclone.recordedTransfers.map((t) => t['srcPath']),
        containsAll([readme.path, mainDart.path, iconPng.path]),
      );
      expect(
        fakeRclone.recordedTransfers.every((t) => t['isMove'] == false),
        isTrue,
      );
    });

    test('uploadDirectory with empty folder creates remote directory and returns empty list',
        () async {
      final emptyDir = Directory(p.join(tempBaseDir.path, 'EmptyFolder'))
        ..createSync(recursive: true);

      final container = ProviderContainer(
        overrides: [rcloneServiceProvider.overrideWithValue(fakeRclone)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      final jobs = await notifier.uploadDirectory(
        directory: emptyDir,
        dstRemote: 'OneDrive',
        dstPath: '',
      );

      expect(jobs, isEmpty);
      expect(fakeRclone.recordedTransfers, isEmpty);
      expect(
        fakeRclone.recordedMakeDirs.any(
          (d) => d['remote'] == 'OneDrive' && d['dirPath'] == 'EmptyFolder',
        ),
        isTrue,
      );
    });

    test('uploadDirectory throws FileSystemException if directory does not exist',
        () async {
      final nonExistent = Directory(p.join(tempBaseDir.path, 'NonExistent'));

      final container = ProviderContainer(
        overrides: [rcloneServiceProvider.overrideWithValue(fakeRclone)],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(transferProvider.notifier).uploadDirectory(
              directory: nonExistent,
              dstRemote: 'Dropbox',
              dstPath: 'Backups',
            ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('uploadFile & uploadFiles handle root, nested dstPath, and propagate startTransfer failure',
        () async {
      final f1 = File(p.join(tempBaseDir.path, 'notes.pdf'))
        ..writeAsStringSync('PDF');
      final f2 = File(p.join(tempBaseDir.path, 'photo.png'))
        ..writeAsStringSync('PNG');

      final container = ProviderContainer(
        overrides: [rcloneServiceProvider.overrideWithValue(fakeRclone)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      final rootJob = await notifier.uploadFile(
        file: f1,
        dstRemote: 'GoogleDrive',
        dstPath: '',
      );
      expect(rootJob.dstPath, 'notes.pdf');

      final batchJobs = await notifier.uploadFiles(
        files: [f1, f2],
        dstRemote: 'Dropbox',
        dstPath: 'Photos',
      );
      expect(batchJobs, hasLength(2));
      expect(batchJobs[0].dstPath, 'Photos/notes.pdf');
      expect(batchJobs[1].dstPath, 'Photos/photo.png');

      fakeRclone.throwOnTransfer = true;
      await expectLater(
        notifier.uploadFile(file: f1, dstRemote: 'GoogleDrive', dstPath: 'Docs'),
        throwsException,
      );
    });
  });

  group('FileExplorerScreen Upload Popup & End-to-End Selection Tests', () {
    testWidgets(
        'Upload File and Upload Folder invoke pickAndUploadFiles/Folder, refresh directory, handle cancellation & errors',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final explorerNotifier = _FakeFileExplorerNotifier(
        const FileExplorerState(
          currentRemote: 'GoogleDrive',
          currentPath: 'Work',
          items: [
            CloudItem(name: 'File1.txt', path: 'File1.txt', isDir: false, size: 100),
          ],
        ),
      );
      final uploadNotifier = _MockUploadTransferNotifier();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fileExplorerProvider.overrideWith(() => explorerNotifier),
            transferProvider.overrideWith(() => uploadNotifier),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'GoogleDrive', type: 'drive')],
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

      // 1. Tap Upload -> Cancel does not trigger picker
      await tester.tap(find.byTooltip(l10n.uploadFromDevice));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text(l10n.cancel));
      await tester.pumpAndSettle();
      expect(uploadNotifier.pickFilesCalls, isEmpty);
      expect(uploadNotifier.pickFolderCalls, isEmpty);

      // 2. Tap 'Upload file' -> returns 1 job -> shows SnackBar without premature start-time refresh
      uploadNotifier.jobsToReturn = const [
        TransferJob(
          id: 'u1',
          srcRemote: '',
          srcPath: '/tmp/a.txt',
          dstRemote: 'GoogleDrive',
          dstPath: 'Work/a.txt',
        ),
      ];
      await tester.tap(find.byTooltip(l10n.uploadFromDevice));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.uploadFile));
      await tester.pumpAndSettle();

      expect(uploadNotifier.pickFilesCalls, hasLength(1));
      expect(uploadNotifier.pickFilesCalls.first.dstRemote, 'GoogleDrive');
      expect(uploadNotifier.pickFilesCalls.first.dstPath, 'Work');
      expect(explorerNotifier.refreshCalls, 0);
      expect(find.text(l10n.filesAddedToUploadQueue(1)), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));

      // 3. Tap 'Upload entire folder' when user cancels OS picker (empty list) -> no premature refresh or upload SnackBar
      uploadNotifier.jobsToReturn = const [];
      await tester.tap(find.byTooltip(l10n.uploadFromDevice));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.uploadFolder));
      await tester.pumpAndSettle();

      expect(uploadNotifier.pickFolderCalls, hasLength(1));
      expect(explorerNotifier.refreshCalls, 0);

      // 4. Folder upload error -> displays error SnackBar safely
      uploadNotifier.errorToThrow = Exception('permission denied reading folder');
      await tester.tap(find.byTooltip(l10n.uploadFromDevice));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.uploadFolder));
      await tester.pumpAndSettle();

      expect(find.textContaining('permission denied reading folder'), findsOneWidget);
    });
  });
}
