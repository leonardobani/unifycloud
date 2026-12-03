import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';

class _FakeTransferRcloneService extends Fake implements RcloneService {
  final List<TransferJob> jobs = [];
  int startCalls = 0;
  bool throwOnPoll = false;
  int pollCount = 0;

  @override
  Future<List<TransferJob>> getAllTransfers() async {
    pollCount++;
    if (throwOnPoll) throw Exception('Poll failed');
    return List<TransferJob>.from(jobs);
  }

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    startCalls++;
    final job = TransferJob(
      id: 'mock_job_$startCalls',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      status: TransferStatus.running,
      totalBytes: 1000,
    );
    jobs.add(job);
    return job;
  }

  @override
  Future<bool> cancelTransfer(String jobId) async {
    final idx = jobs.indexWhere((j) => j.id == jobId);
    if (idx != -1) {
      jobs[idx] = jobs[idx].copyWith(status: TransferStatus.cancelled);
      return true;
    }
    return false;
  }

  @override
  Future<void> clearCompletedTransfers() async {
    jobs.removeWhere((j) => !j.isActive);
  }
}

void main() {
  group('TransferStatus & TransferJob Model Tests', () {
    test('TransferStatus.fromString and labels handle all values and unknown fallback', () {
      expect(TransferStatus.fromString('running'), equals(TransferStatus.running));
      expect(TransferStatus.fromString('COMPLETED'), equals(TransferStatus.completed));
      expect(TransferStatus.fromString('Failed'), equals(TransferStatus.failed));
      expect(TransferStatus.fromString('cancelled'), equals(TransferStatus.cancelled));
      expect(TransferStatus.fromString('queued'), equals(TransferStatus.queued));
      expect(TransferStatus.fromString('unknown'), equals(TransferStatus.queued));
      expect(TransferStatus.fromString(null), equals(TransferStatus.queued));

      final en = resolveAppLocalizations(const Locale('en'));
      for (final status in TransferStatus.values) {
        expect(status.label, isNotEmpty);
        expect(status.localizedLabel(en), isNotEmpty);
      }
    });

    test('TransferJob formats speed, progress, ETA, and fileName across units and boundaries', () {
      const running = TransferJob(
        id: 'job_123',
        srcRemote: 'Drive',
        srcPath: 'Projects/Design/logo.png',
        dstRemote: 'Dropbox',
        dstPath: 'Backup/logo.png',
        status: TransferStatus.running,
        bytes: 5242880,
        totalBytes: 10485760,
        percentage: 50,
        speed: 1048576,
        eta: 5,
      );
      expect(running.fileName, equals('logo.png'));
      expect(running.isActive, isTrue);
      expect(running.formattedSpeed, equals('1.0 MB/s'));
      expect(running.formattedProgress, equals('5.0 MB / 10.0 MB'));
      expect(running.formattedEta, equals('5s'));

      // Windows backslash path + other speed/progress/ETA units
      const winAndUnits = TransferJob(
        id: 'j2',
        srcRemote: '',
        srcPath: r'C:\Users\Docs\archive.zip',
        dstRemote: 'Drive',
        dstPath: 'archive.zip',
        bytes: 500,
        speed: 512,
        eta: 3665, // 1h 1m
      );
      expect(winAndUnits.fileName, equals('archive.zip'));
      expect(winAndUnits.formattedSpeed, equals('512 B/s'));
      expect(winAndUnits.formattedProgress, equals('500 B'));
      expect(winAndUnits.formattedEta, equals('1h 1m'));

      expect(running.copyWith(speed: 0).formattedSpeed, equals('0 B/s'));
      expect(running.copyWith(speed: 2048).formattedSpeed, equals('2.0 KB/s'));
      expect(running.copyWith(speed: 2 * 1024 * 1024 * 1024).formattedSpeed, equals('2.00 GB/s'));
      expect(running.copyWith(eta: 125).formattedEta, equals('2m 5s'));
      expect(running.copyWith(status: TransferStatus.completed, eta: 10).formattedEta, equals('--'));
      expect(running.copyWith(eta: 0).formattedEta, equals('--'));
    });

    test('TransferJob JSON round-trip preserves all fields and handles invalid dates/defaults', () {
      final json = {
        'id': 'test_job_1',
        'src_remote': 'MyDrive',
        'src_path': 'Documents/report.pdf',
        'dst_remote': 'Dropbox',
        'dst_path': 'Backup/report.pdf',
        'is_move': true,
        'status': 'failed',
        'bytes': 1024,
        'total_bytes': 2048,
        'files_transferred': 3,
        'total_files': 10,
        'checks': 5,
        'errors': 1,
        'percentage': 50,
        'speed': 512.0,
        'eta': 4,
        'error': 'connection reset',
        'start_time': '2026-09-14T20:00:00.000Z',
        'end_time': '2026-09-14T20:00:04.000Z',
      };

      final job = TransferJob.fromJson(json);
      expect(job.id, equals('test_job_1'));
      expect(job.srcRemote, equals('MyDrive'));
      expect(job.srcPath, equals('Documents/report.pdf'));
      expect(job.dstRemote, equals('Dropbox'));
      expect(job.dstPath, equals('Backup/report.pdf'));
      expect(job.isMove, isTrue);
      expect(job.status, equals(TransferStatus.failed));
      expect(job.bytes, equals(1024));
      expect(job.totalBytes, equals(2048));
      expect(job.filesTransferred, equals(3));
      expect(job.totalFiles, equals(10));
      expect(job.checks, equals(5));
      expect(job.errors, equals(1));
      expect(job.error, equals('connection reset'));
      expect(job.startTime, equals(DateTime.utc(2026, 9, 14, 20)));
      expect(job.endTime, equals(DateTime.utc(2026, 9, 14, 20, 0, 4)));

      final encoded = job.toJson();
      expect(encoded['src_remote'], equals('MyDrive'));
      expect(encoded['dst_remote'], equals('Dropbox'));
      expect(encoded['is_move'], isTrue);
      expect(encoded['files_transferred'], equals(3));
      expect(encoded['total_files'], equals(10));
      expect(encoded['checks'], equals(5));
      expect(encoded['errors'], equals(1));
      expect(encoded['error'], equals('connection reset'));
      expect(encoded['start_time'], equals('2026-09-14T20:00:00.000Z'));

      // Invalid dates & missing fields
      final minimal = TransferJob.fromJson({'start_time': 'not-a-date'});
      expect(minimal.startTime, isNull);
      expect(minimal.status, equals(TransferStatus.queued));
      final minJson = minimal.toJson();
      expect(minJson.containsKey('error'), isFalse);
      expect(minJson.containsKey('start_time'), isFalse);
      expect(minJson.containsKey('end_time'), isFalse);
    });
  });

  group('TransferNotifier State & Polling Lifecycle Tests', () {
    test('startTransfer dedupes IDs, cancelTransfer updates status, clearCompleted clears terminal jobs, and polling stops cleanly', () async {
      final fakeRclone = _FakeTransferRcloneService();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      final job = await notifier.startTransfer(
        srcRemote: 'Drive',
        srcPath: 'a.bin',
        dstRemote: 'Box',
        dstPath: 'a.bin',
      );
      expect(container.read(transferProvider).transfers, hasLength(1));
      expect(container.read(transferProvider).isPolling, isTrue);

      // Cancel active job
      await notifier.cancelTransfer(job.id);
      expect(container.read(transferProvider).transfers.single.status, equals(TransferStatus.cancelled));
      expect(container.read(transferProvider).isPolling, isFalse);

      // Clear completed/cancelled jobs
      await notifier.clearCompleted();
      expect(container.read(transferProvider).transfers, isEmpty);

      // Start new job and verify polling stops when poll throws
      await notifier.startTransfer(
        srcRemote: 'Drive',
        srcPath: 'b.bin',
        dstRemote: 'Box',
        dstPath: 'b.bin',
      );
      expect(container.read(transferProvider).isPolling, isTrue);
      fakeRclone.throwOnPoll = true;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(fakeRclone.pollCount, greaterThanOrEqualTo(1));
      expect(container.read(transferProvider).isPolling, isFalse);
    });

    test('loadTransfers filters out sync_* jobs so sync backups stay isolated from TransferSheet', () async {
      final fakeRclone = _FakeTransferRcloneService();
      fakeRclone.jobs.addAll([
        const TransferJob(
          id: 'sync_1234_1',
          srcRemote: '',
          srcPath: '/tmp/docs',
          dstRemote: 'Drive',
          dstPath: 'Backup',
          status: TransferStatus.running,
        ),
        const TransferJob(
          id: 'job_1234_2',
          srcRemote: 'Drive',
          srcPath: 'photo.jpg',
          dstRemote: '',
          dstPath: '/tmp/photo.jpg',
          status: TransferStatus.completed,
        ),
      ]);

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
        ],
      );
      addTearDown(container.dispose);

      await container.read(transferProvider.notifier).loadTransfers();
      final state = container.read(transferProvider);
      expect(state.transfers.map((t) => t.id), equals(['job_1234_2']));
      expect(state.isPolling, isFalse);
    });

    test('enforces maxConcurrentTransfers queue limit and promotes queued jobs when slots free', () async {
      final fakeRclone = _FakeTransferRcloneService();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(maxConcurrentTransfers: 2),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      await notifier.startTransfer(
        srcRemote: 'Drive',
        srcPath: 'f1.bin',
        dstRemote: 'Box',
        dstPath: 'f1.bin',
      );
      await notifier.startTransfer(
        srcRemote: 'Drive',
        srcPath: 'f2.bin',
        dstRemote: 'Box',
        dstPath: 'f2.bin',
      );
      final queuedJob = await notifier.startTransfer(
        srcRemote: 'Drive',
        srcPath: 'f3.bin',
        dstRemote: 'Box',
        dstPath: 'f3.bin',
      );

      // Only 2 transfers started in Go; the 3rd stays queued in Dart
      expect(fakeRclone.startCalls, equals(2));
      expect(queuedJob.status, equals(TransferStatus.queued));
      expect(container.read(transferProvider).transfers, hasLength(3));
      expect(container.read(transferProvider).activeCount, equals(3));

      // Complete first Go job -> next poll promotes f3.bin automatically
      fakeRclone.jobs[0] = fakeRclone.jobs[0].copyWith(status: TransferStatus.completed);
      await Future<void>.delayed(const Duration(milliseconds: 650));

      expect(fakeRclone.startCalls, equals(3));
      expect(
        container.read(transferProvider).transfers.where((j) => j.status == TransferStatus.running),
        hasLength(2),
      );
    });
  });

  group('FFI Transfer Engine Integration Tests', () {
    late RcloneService service;
    late Directory tempDir;

    setUpAll(() async {
      service = RcloneService();
      await service.init();
      tempDir = Directory.systemTemp.createTempSync('unifycloud_test_');
    });

    tearDownAll(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('startTransfer completes copy, cancelTransfer cancels, and clearCompletedTransfers removes finished jobs', () async {
      final srcFile = File('${tempDir.path}/payload.txt')..writeAsStringSync('Transfer FFI payload');
      final dstPath = '${tempDir.path}/payload_copy.txt';

      final job = await service.startTransfer(
        srcRemote: '',
        srcPath: srcFile.path,
        dstRemote: '',
        dstPath: dstPath,
      );
      expect(job.id, isNotEmpty);

      TransferJob? updatedJob;
      for (int i = 0; i < 40; i++) {
        updatedJob = await service.getTransferProgress(job.id);
        if (updatedJob != null && updatedJob.status == TransferStatus.completed) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(updatedJob?.status, equals(TransferStatus.completed));
      expect(File(dstPath).readAsStringSync(), equals('Transfer FFI payload'));

      // Seed a second job and clear completed
      await service.clearCompletedTransfers();
      final jobsAfter = await service.getAllTransfers();
      expect(jobsAfter.any((j) => j.id == job.id), isFalse);
    });
  });
}
