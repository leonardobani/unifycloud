import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/search_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/services/rclone_service.dart';

void main() {
  group('RcloneService FFI Bridge Tests', () {
    late RcloneService service;
    late Directory tempDir;

    setUpAll(() async {
      service = RcloneService();
      tempDir = await Directory.systemTemp.createTemp('unifycloud_ffi_test_');
    });

    tearDownAll(() async {
      if (tempDir.existsSync()) {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    setUp(() async {
      await service.init();
      await service.loadConfigInMemory('');
    });

    test('init() supports memory mode and custom configPath file mode', () async {
      final memRes = await service.init();
      expect(memRes['mode'], equals('memory'));
      expect(memRes['config_path'], isA<String>());

      final customConf = '${tempDir.path}/custom_rclone.conf';
      final fileRes = await service.init(configPath: customConf);
      expect(fileRes['mode'], equals('file'));
      expect(fileRes['config_path'], equals(customConf));

      // Restore memory mode for remaining tests
      await service.init();
    });

    test('LoadConfigInMemory() and ExportConfigInMemory() preserve remote sections and options', () async {
      const sampleIni = '''
[test_ffi_drive]
type = drive
client_id = ffi_client_123

[test_ffi_sftp]
type = sftp
host = ffi.example.com
''';
      final remotes = await service.loadConfigInMemory(sampleIni);
      expect(remotes, containsAll(['test_ffi_drive', 'test_ffi_sftp']));

      final exported = await service.exportConfigInMemory();
      expect(exported, contains('[test_ffi_drive]'));
      expect(exported, contains('client_id = ffi_client_123'));
      expect(exported, contains('[test_ffi_sftp]'));
      expect(exported, contains('host = ffi.example.com'));
    });

    test('SetRemoteConfig(), ListRemotes() and DeleteRemote() perform dynamic CRUD', () async {
      await service.setRemoteConfig(
        remoteName: 'dynamic_dropbox_ffi',
        remoteType: 'dropbox',
        options: {'token': 'db_token_xyz'},
      );

      final remotes = await service.listRemotes();
      expect(
        remotes.any((r) => r.name == 'dynamic_dropbox_ffi' && r.type == 'dropbox'),
        isTrue,
      );

      await service.deleteRemote('dynamic_dropbox_ffi');
      final remotesAfter = await service.listRemotes();
      expect(remotesAfter.any((r) => r.name == 'dynamic_dropbox_ffi'), isFalse);
    });

    test('ListDirectory() lists files and directories with accurate CloudItem metadata', () async {
      final listRoot = Directory('${tempDir.path}/list_probe')..createSync();
      Directory('${listRoot.path}/subdir').createSync();
      File('${listRoot.path}/hello.txt').writeAsStringSync('hello world');

      final items = await service.listDirectory(remote: '', path: listRoot.path);
      expect(items, hasLength(2));

      final dir = items.firstWhere((i) => i.name == 'subdir');
      expect(dir.isDir, isTrue);
      expect(dir.path, contains('subdir'));

      final file = items.firstWhere((i) => i.name == 'hello.txt');
      expect(file.isDir, isFalse);
      expect(file.size, equals(11));
      expect(file.modTime, isNotNull);
      expect(file.mimeType, isNotNull);
    });

    test('MakeDir(), CopyFile() and DeleteFile() execute CRUD on local filesystem', () async {
      final subDirPath = '${tempDir.path}/sub_dir';
      await service.makeDir(remote: '', dirPath: subDirPath);
      expect(Directory(subDirPath).existsSync(), isTrue);

      final sampleFile = File('${tempDir.path}/sample.txt');
      sampleFile.writeAsStringSync('FFI Bridge Test Data');

      final copiedFilePath = '$subDirPath/copied_sample.txt';
      await service.copyFile(
        srcRemote: '',
        srcPath: sampleFile.path,
        dstRemote: '',
        dstPath: copiedFilePath,
      );

      expect(File(copiedFilePath).existsSync(), isTrue);
      expect(File(copiedFilePath).readAsStringSync(), equals('FFI Bridge Test Data'));

      await service.deleteFile(remote: '', filePath: copiedFilePath);
      expect(File(copiedFilePath).existsSync(), isFalse);

      await service.deleteFile(remote: '', filePath: subDirPath);
      expect(Directory(subDirPath).existsSync(), isFalse);
    });

    test('startTransfer (copy & move), getTransferProgress, getAllTransfers, and clearCompletedTransfers work strictly', () async {
      final srcFile = File('${tempDir.path}/large_src.dat');
      final bytes = List.filled(1024 * 50, 65); // 50 KB
      srcFile.writeAsBytesSync(bytes);
      final dstFile = File('${tempDir.path}/large_dst.dat');

      final copyJob = await service.startTransfer(
        srcRemote: '',
        srcPath: srcFile.path,
        dstRemote: '',
        dstPath: dstFile.path,
      );
      expect(copyJob.id, startsWith('job_'));
      expect(copyJob.isMove, isFalse);

      TransferJob? progress;
      for (var i = 0; i < 40; i++) {
        progress = await service.getTransferProgress(copyJob.id);
        if (progress != null && progress.status == TransferStatus.completed) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      expect(progress, isNotNull);
      expect(progress!.status, equals(TransferStatus.completed));
      expect(progress.percentage, equals(100));
      expect(progress.totalBytes, equals(bytes.length));
      expect(dstFile.readAsBytesSync(), equals(bytes));

      final allJobs = await service.getAllTransfers();
      expect(allJobs.any((j) => j.id == copyJob.id), isTrue);

      await service.clearCompletedTransfers();
      expect(await service.getTransferProgress(copyJob.id), isNull);

      // isMove = true removes source and places destination
      final moveSrc = File('${tempDir.path}/move_src.txt')..writeAsStringSync('move-me');
      final moveDst = File('${tempDir.path}/move_dst.txt');
      final moveJob = await service.startTransfer(
        srcRemote: '',
        srcPath: moveSrc.path,
        dstRemote: '',
        dstPath: moveDst.path,
        isMove: true,
      );
      expect(moveJob.isMove, isTrue);

      TransferJob? moveProg;
      for (var i = 0; i < 40; i++) {
        moveProg = await service.getTransferProgress(moveJob.id);
        if (moveProg != null && !moveProg.isActive) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(moveProg?.status, equals(TransferStatus.completed));
      expect(moveSrc.existsSync(), isFalse);
      expect(moveDst.readAsStringSync(), equals('move-me'));
      await service.clearCompletedTransfers();
    });

    test('startSync supports copy and mirror sync modes via FFI', () async {
      final syncSrc = Directory('${tempDir.path}/sync_src_ffi')..createSync();
      final syncDst = Directory('${tempDir.path}/sync_dst_ffi')..createSync();
      File('${syncSrc.path}/keep.txt').writeAsStringSync('keep');
      File('${syncDst.path}/extra.txt').writeAsStringSync('extra');

      // Copy mode retains extra.txt
      final copySync = await service.startSync(
        srcRemote: '',
        srcPath: syncSrc.path,
        dstRemote: '',
        dstPath: syncDst.path,
        mode: 'copy',
      );
      expect(copySync.id, startsWith('sync_'));

      TransferJob? copyProg;
      for (var i = 0; i < 40; i++) {
        copyProg = await service.getTransferProgress(copySync.id);
        if (copyProg != null && !copyProg.isActive) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(copyProg?.status, equals(TransferStatus.completed));
      expect(File('${syncDst.path}/keep.txt').readAsStringSync(), equals('keep'));
      expect(File('${syncDst.path}/extra.txt').existsSync(), isTrue);

      // Sync mode mirrors source and removes extra.txt
      final mirrorSync = await service.startSync(
        srcRemote: '',
        srcPath: syncSrc.path,
        dstRemote: '',
        dstPath: syncDst.path,
      );
      TransferJob? mirrorProg;
      for (var i = 0; i < 40; i++) {
        mirrorProg = await service.getTransferProgress(mirrorSync.id);
        if (mirrorProg != null && !mirrorProg.isActive) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(mirrorProg?.status, equals(TransferStatus.completed));
      expect(File('${syncDst.path}/extra.txt').existsSync(), isFalse);
      await service.clearCompletedTransfers();
    });

    test('cancelTransfer handles missing jobs and cancelling a transfer', () async {
      expect(await service.cancelTransfer('non_existent_job_id'), isFalse);

      final srcFile = File('${tempDir.path}/cancel_src.dat');
      srcFile.writeAsBytesSync(List.filled(1024 * 10, 66));
      final dstFile = File('${tempDir.path}/cancel_dst.dat');

      final job = await service.startTransfer(
        srcRemote: '',
        srcPath: srcFile.path,
        dstRemote: '',
        dstPath: dstFile.path,
      );

      final success = await service.cancelTransfer(job.id);
      expect(success, isTrue);

      final updated = await service.getTransferProgress(job.id);
      expect(updated, isNotNull);
      expect(updated!.isActive, isFalse);
      await service.clearCompletedTransfers();
    });

    test('getRemoteAbout() returns valid quota for local remote and null for unknown remote', () async {
      await service.setRemoteConfig(
        remoteName: 'DiscoLocaleTest',
        remoteType: 'local',
        options: {'root': tempDir.path},
      );

      final quota = await service.getRemoteAbout('DiscoLocaleTest');
      expect(quota, isNotNull);
      expect(quota!.total, greaterThan(0));
      expect(quota.free, greaterThan(0));
      expect(quota.hasData, isTrue);

      final rootItems = await service.listDirectory(remote: 'DiscoLocaleTest');
      expect(rootItems, isNotNull);

      expect(await service.getRemoteAbout('missing_remote_xyz'), isNull);
      await service.deleteRemote('DiscoLocaleTest');
    });

    test('Error handling throws informative Exceptions on invalid targets and public link failures', () async {
      await expectLater(
        () => service.listDirectory(remote: 'non_existent_remote_12345'),
        throwsA(isA<Exception>()),
      );

      await expectLater(
        () => service.copyFile(
          srcRemote: '',
          srcPath: '${tempDir.path}/not_found_file.txt',
          dstRemote: '',
          dstPath: '${tempDir.path}/dst.txt',
        ),
        throwsA(isA<Exception>()),
      );

      await expectLater(
        () => service.createPublicLink(
          remote: '',
          filePath: 'missing.txt',
        ),
        throwsA(
          predicate((e) =>
              e is Exception &&
              (e.toString().contains("doesn't support") ||
                  e.toString().contains('failed'))),
        ),
      );
    });

    test('startSearch(), getSearchStatus(), cancelSearch(), and clearSearch() work via FFI', () async {
      final searchDir = Directory('${tempDir.path}/ffi_search_root');
      final subDir = Directory('${searchDir.path}/nested')..createSync(recursive: true);
      File('${searchDir.path}/alpha.pdf').writeAsStringSync('pdf-content');
      File('${subDir.path}/beta_report.pdf').writeAsStringSync('nested-pdf');
      File('${subDir.path}/notes.txt').writeAsStringSync('text');

      await service.setRemoteConfig(
        remoteName: 'SearchFfiLocal',
        remoteType: 'local',
        options: {'root': searchDir.path},
      );

      try {
        final started = await service.startSearch(
          const SearchRequest(
            remotes: ['SearchFfiLocal'],
            query: '*.pdf',
            includeDirs: false,
          ),
        );
        expect(started.jobId, startsWith('search_'));

        var snapshot = await service.getSearchStatus(started.jobId);
        for (var i = 0; i < 40 && snapshot.status.isActive; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          snapshot = await service.getSearchStatus(started.jobId);
        }

        expect(snapshot.status, equals(SearchStatus.completed));
        expect(snapshot.results.length, equals(2));
        expect(snapshot.results.every((r) => r.remote == 'SearchFfiLocal'), isTrue);
        expect(
          snapshot.results.map((r) => r.name),
          containsAll(['alpha.pdf', 'beta_report.pdf']),
        );

        await service.clearSearch(started.jobId);
        await expectLater(
          () => service.getSearchStatus(started.jobId),
          throwsA(isA<Exception>()),
        );

        // Explicitly exercise cancelSearch()
        final cancelStarted = await service.startSearch(
          const SearchRequest(
            remotes: ['SearchFfiLocal'],
            query: 'alpha',
          ),
        );
        final cancelOk = await service.cancelSearch(cancelStarted.jobId);
        expect(cancelOk, isTrue);
        final afterCancel = await service.getSearchStatus(cancelStarted.jobId);
        expect(
          afterCancel.status,
          anyOf(SearchStatus.cancelled, SearchStatus.completed),
        );
        await service.clearSearch(cancelStarted.jobId);
      } finally {
        await service.deleteRemote('SearchFfiLocal');
      }
    });
  });
}
