import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_error.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';

class MockRcloneService extends Fake implements RcloneService {
  final List<TransferJob> _jobs = [];
  int _counter = 0;

  @override
  Future<List<TransferJob>> getAllTransfers() async => List.unmodifiable(_jobs);

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    _counter++;
    final job = TransferJob(
      id: 'job_$_counter',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      status: TransferStatus.running,
      totalBytes: 1000,
    );
    _jobs.add(job);
    return job;
  }

  void failJob(String id, String error) {
    final idx = _jobs.indexWhere((j) => j.id == id);
    if (idx != -1) {
      _jobs[idx] = _jobs[idx].copyWith(
        status: TransferStatus.failed,
        error: error,
      );
    }
  }

  @override
  Future<bool> cancelTransfer(String jobId) async {
    final idx = _jobs.indexWhere((j) => j.id == jobId);
    if (idx != -1) {
      _jobs[idx] = _jobs[idx].copyWith(status: TransferStatus.cancelled);
      return true;
    }
    return false;
  }

  @override
  Future<void> clearCompletedTransfers() async {
    _jobs.removeWhere((j) => !j.isActive);
  }
}

void main() {
  group('Critical Errors Classification (CloudErrorType)', () {
    test('classifies network disconnection and timeout errors across variants', () {
      final samples = [
        'dial tcp: lookup oauth2.googleapis.com: no such host',
        'read tcp 192.168.1.5:43212->142.250.180.170:443: i/o timeout',
        'connect: connection refused',
        'SocketException: OS Error: Network is unreachable, errno = 101',
        'context deadline exceeded (Client.Timeout exceeded while awaiting headers)',
        'failed host lookup: drive.google.com',
        'connection reset by peer',
        'device appears OFFLINE',
        'TLS handshake failed',
      ];

      for (final error in samples) {
        final classified = CloudErrorType.fromError(error);
        expect(
          classified,
          equals(CloudErrorType.network),
          reason: 'Failed for error message: $error',
        );
        expect(classified.canRetry, isTrue);
        expect(classified.icon, equals(Icons.wifi_off_rounded));
        expect(classified.userFriendlyMessage, contains('No connection'));
      }
    });

    test('classifies disk space and storage quota errors across variants', () {
      final samples = [
        'write /home/user/Downloads/big_file.zip: no space left on device',
        'failed to write chunk: ENOSPC',
        'Google Drive API error: storage quota exceeded for user',
        'insufficient storage to complete operation',
        'device disk full, cannot allocate 1048576 bytes',
        'out of disk space',
      ];

      for (final error in samples) {
        final classified = CloudErrorType.fromError(error);
        expect(
          classified,
          equals(CloudErrorType.diskSpace),
          reason: 'Failed for error message: $error',
        );
        expect(classified.canRetry, isFalse);
        expect(classified.icon, equals(Icons.disc_full_rounded));
        expect(classified.userFriendlyMessage, contains('Insufficient storage'));
      }
    });

    test('classifies revoked or expired auth tokens across variants', () {
      final samples = [
        'oauth2: cannot fetch token: 400 Bad Request Response: {"error": "invalid_grant"}',
        'token has been revoked by the user or administrator',
        'HTTP 401 Unauthorized: token expired',
        'status code 401',
        'invalid_token supplied',
        'dropbox api: access denied, re-authenticate account',
        'failed when making oauth client',
      ];

      for (final error in samples) {
        final classified = CloudErrorType.fromError(error);
        expect(
          classified,
          equals(CloudErrorType.authExpired),
          reason: 'Failed for error message: $error',
        );
        expect(classified.canRetry, isFalse);
        expect(classified.icon, equals(Icons.lock_reset_rounded));
        expect(classified.userFriendlyMessage, contains('Reconnect'));
      }
    });

    test('classifies notFound, permissionDenied, generic, null, and overlapping precedence', () {
      // notFound variants
      for (final err in ['directory not found', 'file not found', 'object not found', 'HTTP 404']) {
        final t = CloudErrorType.fromError(err);
        expect(t, equals(CloudErrorType.notFound));
        expect(t.canRetry, isTrue);
        expect(t.icon, equals(Icons.find_in_page_rounded));
        expect(t.userFriendlyMessage, contains('not found'));
      }

      // permissionDenied variants
      for (final err in [
        '403 Forbidden: access denied to resource',
        'Permission Denied',
        'access forbidden',
        'status code 403',
      ]) {
        final t = CloudErrorType.fromError(err);
        expect(t, equals(CloudErrorType.permissionDenied));
        expect(t.canRetry, isTrue);
        expect(t.icon, equals(Icons.block_rounded));
        expect(t.userFriendlyMessage, contains('Permission denied'));
      }

      // generic, null, empty, Exception
      for (final err in [null, '', 'unexpected nil pointer', Exception('boom')]) {
        final t = CloudErrorType.fromError(err);
        expect(t, equals(CloudErrorType.generic));
        expect(t.canRetry, isTrue);
        expect(t.icon, equals(Icons.error_outline_rounded));
        expect(t.userFriendlyMessage, contains('An error occurred'));
      }

      // Precedence: diskSpace > authExpired > network > notFound > permissionDenied
      expect(
        CloudErrorType.fromError('401 Unauthorized due to timeout'),
        equals(CloudErrorType.authExpired),
      );
      expect(
        CloudErrorType.fromError('no space left while 401 unauthorized'),
        equals(CloudErrorType.diskSpace),
      );
    });

    test('localizedMessage returns distinct non-empty localized strings for all 6 types', () {
      final en = resolveAppLocalizations(const Locale('en'));
      final it = resolveAppLocalizations(const Locale('it'));

      final enMessages = CloudErrorType.values.map((t) => t.localizedMessage(en)).toSet();
      final itMessages = CloudErrorType.values.map((t) => t.localizedMessage(it)).toSet();

      expect(enMessages, hasLength(CloudErrorType.values.length));
      expect(itMessages, hasLength(CloudErrorType.values.length));
      expect(CloudErrorType.network.localizedMessage(en), isNot(equals(CloudErrorType.network.localizedMessage(it))));
    });
  });

  group('TransferJob Error Getters', () {
    test('exposes classification, retry hint, English and localized error messages', () {
      final l10n = resolveAppLocalizations(const Locale('en'));

      const networkJob = TransferJob(
        id: 'job_net',
        srcRemote: 'gdrive',
        srcPath: 'docs/test.pdf',
        dstRemote: '',
        dstPath: '/local/test.pdf',
        status: TransferStatus.failed,
        error: 'dial tcp: i/o timeout while downloading',
      );
      expect(networkJob.errorType, equals(CloudErrorType.network));
      expect(networkJob.canRetry, isTrue);
      expect(networkJob.friendlyErrorMessage, contains('No connection'));
      expect(networkJob.localizedErrorMessage(l10n), equals(l10n.errorNetwork));

      const quotaJob = TransferJob(
        id: 'job_disk',
        srcRemote: 'gdrive',
        srcPath: 'movies/video.mkv',
        dstRemote: '',
        dstPath: '/local/video.mkv',
        status: TransferStatus.failed,
        error: 'write /local/video.mkv: no space left on device',
      );
      expect(quotaJob.errorType, equals(CloudErrorType.diskSpace));
      expect(quotaJob.canRetry, isFalse);
      expect(quotaJob.friendlyErrorMessage, contains('Insufficient storage'));
      expect(quotaJob.localizedErrorMessage(l10n), equals(l10n.errorDiskSpace));

      const authJob = TransferJob(
        id: 'job_auth',
        srcRemote: 'onedrive',
        srcPath: 'sheet.xlsx',
        dstRemote: '',
        dstPath: '/local/sheet.xlsx',
        status: TransferStatus.failed,
        error: 'invalid_grant: refresh token expired',
      );
      expect(authJob.errorType, equals(CloudErrorType.authExpired));
      expect(authJob.canRetry, isFalse);
      expect(authJob.friendlyErrorMessage, contains('Reconnect'));
      expect(authJob.localizedErrorMessage(l10n), equals(l10n.errorAuthExpired));
    });
  });

  group('TransferNotifier Retry Functionality', () {
    test('retryTransfer restarts failed job, updates provider state, and starts polling', () async {
      final mockRclone = MockRcloneService();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(mockRclone),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);

      final job = await notifier.startTransfer(
        srcRemote: 'gdrive',
        srcPath: 'photos/vacation.jpg',
        dstRemote: 'dropbox',
        dstPath: 'backup/vacation.jpg',
        isMove: true,
      );
      expect(job.id, equals('job_1'));

      mockRclone.failJob('job_1', 'no such host: connectivity lost');
      await notifier.loadTransfers();

      final stateAfterFailure = container.read(transferProvider);
      expect(stateAfterFailure.isPolling, isFalse);
      final failedJob = stateAfterFailure.transfers.first;
      expect(failedJob.status, equals(TransferStatus.failed));
      expect(failedJob.canRetry, isTrue);

      final retriedJob = await notifier.retryTransfer(failedJob.id);
      expect(retriedJob, isNotNull);
      expect(retriedJob!.id, equals('job_2'));
      expect(retriedJob.srcRemote, equals('gdrive'));
      expect(retriedJob.srcPath, equals('photos/vacation.jpg'));
      expect(retriedJob.dstRemote, equals('dropbox'));
      expect(retriedJob.dstPath, equals('backup/vacation.jpg'));
      expect(retriedJob.isMove, isTrue);
      expect(retriedJob.status, equals(TransferStatus.running));

      final stateAfterRetry = container.read(transferProvider);
      expect(stateAfterRetry.isPolling, isTrue);
      expect(stateAfterRetry.transfers.any((t) => t.id == 'job_2' && t.isActive), isTrue);
    });

    test('retryTransfer returns null for non-existent job', () async {
      final mockRclone = MockRcloneService();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(mockRclone),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(transferProvider.notifier);
      final res = await notifier.retryTransfer('non_existent_id');
      expect(res, isNull);
    });
  });
}
