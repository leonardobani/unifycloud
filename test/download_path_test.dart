import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';

class FakeRcloneService extends Fake implements RcloneService {
  final List<Map<String, dynamic>> recordedCalls = [];

  @override
  Future<List<TransferJob>> getAllTransfers() async => [];

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    recordedCalls.add({
      'srcRemote': srcRemote,
      'srcPath': srcPath,
      'dstRemote': dstRemote,
      'dstPath': dstPath,
      'isMove': isMove,
    });

    return TransferJob(
      id: 'job_test_${recordedCalls.length}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      totalBytes: 1024,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Custom Download Path Integration in TransferNotifier', () {
    late Directory tempBaseDir;
    late FakeRcloneService fakeRclone;

    setUp(() async {
      tempBaseDir = await Directory.systemTemp.createTemp('unify_download_test_');
      fakeRclone = FakeRcloneService();
    });

    tearDown(() async {
      if (tempBaseDir.existsSync()) {
        try {
          tempBaseDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('downloadFile uses settingsProvider.customDownloadPath when configured', () async {
      final customDir = Directory(p.join(tempBaseDir.path, 'MyCustomDownloads'));
      expect(customDir.existsSync(), isFalse);

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              AppSettings(customDownloadPath: customDir.path),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      final job = await notifier.downloadFile(
        srcRemote: 'GoogleDrive',
        srcPath: 'Documents/Report.pdf',
      );

      expect(customDir.existsSync(), isTrue);
      final expectedDstPath = p.join(customDir.path, 'Report.pdf');
      expect(job.dstPath, equals(expectedDstPath));
      expect(fakeRclone.recordedCalls, hasLength(1));
      expect(fakeRclone.recordedCalls.single, equals({
        'srcRemote': 'GoogleDrive',
        'srcPath': 'Documents/Report.pdf',
        'dstRemote': '',
        'dstPath': expectedDstPath,
        'isMove': false,
      }));
    });

    test('downloadFile falls back to systemTemp when customDownloadPath is null or whitespace', () async {
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings(customDownloadPath: '   ')),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      final job = await notifier.downloadFile(
        srcRemote: 'Dropbox',
        srcPath: '/Photos/Vacation.jpg',
      );

      expect(fakeRclone.recordedCalls, hasLength(1));
      expect(p.isWithin(Directory.systemTemp.path, job.dstPath), isTrue);
      expect(p.basename(job.dstPath), equals('Vacation.jpg'));
      expect(job.srcRemote, equals('Dropbox'));
    });

    test('downloadFile sanitizes path traversal filenames within target directory', () async {
      final customDir = Directory(p.join(tempBaseDir.path, 'SafeDownloads'));
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(
            () => SettingsNotifier(AppSettings(customDownloadPath: customDir.path)),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      final job = await notifier.downloadFile(
        srcRemote: 'Drive',
        srcPath: '../../etc/passwd\x00',
      );

      expect(p.isWithin(customDir.path, job.dstPath), isTrue);
      expect(p.basename(job.dstPath), equals('passwd'));
    });

    test('downloadFile respects customTargetDir override parameter over settings', () async {
      final settingsDir = Directory(p.join(tempBaseDir.path, 'SettingsDir'));
      final overrideDir = Directory(p.join(tempBaseDir.path, 'OverrideDir'));

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              AppSettings(customDownloadPath: settingsDir.path),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      final job = await notifier.downloadFile(
        srcRemote: 'OneDrive',
        srcPath: 'archive.zip',
        customTargetDir: overrideDir.path,
      );

      expect(overrideDir.existsSync(), isTrue);
      expect(settingsDir.existsSync(), isFalse);
      expect(job.dstPath, equals(p.join(overrideDir.path, 'archive.zip')));
    });

    test('downloadFiles handles empty lists and batches multiple downloads cleanly', () async {
      final customDir = Directory(p.join(tempBaseDir.path, 'BatchDownloads'));

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              AppSettings(customDownloadPath: customDir.path),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      expect(
        await notifier.downloadFiles(srcRemote: 'GoogleDrive', srcPaths: const []),
        isEmpty,
      );

      final jobs = await notifier.downloadFiles(
        srcRemote: 'GoogleDrive',
        srcPaths: const [
          'Docs/file1.txt',
          'Docs/file2.png',
          'Docs/file3.pdf',
        ],
      );

      expect(jobs, hasLength(3));
      expect(customDir.existsSync(), isTrue);
      expect(jobs[0].dstPath, equals(p.join(customDir.path, 'file1.txt')));
      expect(jobs[1].dstPath, equals(p.join(customDir.path, 'file2.png')));
      expect(jobs[2].dstPath, equals(p.join(customDir.path, 'file3.pdf')));
      expect(fakeRclone.recordedCalls, hasLength(3));
    });
  });
}
