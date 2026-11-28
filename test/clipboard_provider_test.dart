import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/clipboard_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';

class _FakeRcloneService extends Fake implements RcloneService {
  final List<Map<String, dynamic>> startedTransfers = [];
  bool throwOnTransfer = false;
  int failAfterCalls = -1;

  @override
  Future<List<TransferJob>> getAllTransfers() async => const [];

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    if (throwOnTransfer ||
        (failAfterCalls > 0 && startedTransfers.length >= failAfterCalls)) {
      throw Exception('Transfer dispatch failed');
    }
    startedTransfers.add({
      'srcRemote': srcRemote,
      'srcPath': srcPath,
      'dstRemote': dstRemote,
      'dstPath': dstPath,
      'isMove': isMove,
    });
    return TransferJob(
      id: 'job_${startedTransfers.length}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      status: TransferStatus.running,
    );
  }
}

void main() {
  group('ClipboardState Tests', () {
    test('supports empty, single-item, multi-item, and localized labels', () {
      const empty = ClipboardState();
      expect(empty.items, isEmpty);
      expect(empty.item, isNull);
      expect(empty.hasItem, isFalse);
      expect(empty.count, equals(0));
      expect(empty.actionLabel, equals('Copy'));

      const f1 = CloudItem(name: 'a.txt', path: 'a.txt', isDir: false, size: 10);
      const missingRemote = ClipboardState(item: f1);
      expect(missingRemote.items, equals([f1]));
      expect(missingRemote.item, equals(f1));
      expect(missingRemote.hasItem, isFalse); // sourceRemote is null

      const single = ClipboardState(item: f1, sourceRemote: 'Drive', isCut: true);
      expect(single.hasItem, isTrue);
      expect(single.count, equals(1));
      expect(single.actionLabel, equals('Move'));

      final l10n = resolveAppLocalizations(const Locale('en'));
      expect(single.localizedActionLabel(l10n), equals(l10n.move));
      expect(empty.localizedActionLabel(l10n), equals(l10n.copy));
    });
  });

  group('ClipboardNotifier Tests', () {
    const fileA = CloudItem(name: 'a.pdf', path: 'docs/a.pdf', isDir: false, size: 100);
    const fileB = CloudItem(name: 'b.png', path: 'pics/b.png', isDir: false, size: 200);

    test('copy, cut, copyAll, cutAll, and clear manage clipboard state properly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(clipboardProvider.notifier);
      expect(container.read(clipboardProvider).hasItem, isFalse);

      notifier.copy(fileA, 'Drive1');
      var state = container.read(clipboardProvider);
      expect(state.hasItem, isTrue);
      expect(state.isCut, isFalse);
      expect(state.items, equals([fileA]));
      expect(state.sourceRemote, equals('Drive1'));

      notifier.cut(fileB, 'Drive2');
      state = container.read(clipboardProvider);
      expect(state.hasItem, isTrue);
      expect(state.isCut, isTrue);
      expect(state.items, equals([fileB]));
      expect(state.sourceRemote, equals('Drive2'));

      notifier.copyAll([fileA, fileB], 'Dropbox');
      state = container.read(clipboardProvider);
      expect(state.count, equals(2));
      expect(state.isCut, isFalse);

      notifier.cutAll([fileA, fileB], 'OneDrive');
      state = container.read(clipboardProvider);
      expect(state.count, equals(2));
      expect(state.isCut, isTrue);

      notifier.clear();
      state = container.read(clipboardProvider);
      expect(state.hasItem, isFalse);
      expect(state.items, isEmpty);
      expect(state.sourceRemote, isNull);
    });

    test('pasteTo handles empty clipboard, copy retention, cut auto-clear, and failure preservation', () async {
      final fakeRclone = _FakeRcloneService();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipboardProvider.notifier);

      // 1. Empty clipboard returns []
      final emptyJobs = await notifier.pasteTo(targetRemote: 'Dest', targetPath: '');
      expect(emptyJobs, isEmpty);
      expect(fakeRclone.startedTransfers, isEmpty);

      // 2. Copy keeps clipboard intact after pasteTo (supports pasting multiple times)
      notifier.copy(fileA, 'SrcDrive');
      final copyJobs = await notifier.pasteTo(targetRemote: 'DestDrive', targetPath: 'Archive');
      expect(copyJobs, hasLength(1));
      expect(fakeRclone.startedTransfers.single, equals({
        'srcRemote': 'SrcDrive',
        'srcPath': 'docs/a.pdf',
        'dstRemote': 'DestDrive',
        'dstPath': 'Archive/a.pdf',
        'isMove': false,
      }));
      expect(container.read(clipboardProvider).hasItem, isTrue);

      // 3. Cut clears clipboard after pasteTo succeeds
      fakeRclone.startedTransfers.clear();
      notifier.cut(fileB, 'SrcDrive');
      final cutJobs = await notifier.pasteTo(targetRemote: 'DestDrive', targetPath: '');
      expect(cutJobs, hasLength(1));
      expect(fakeRclone.startedTransfers.single['dstPath'], equals('b.png'));
      expect(fakeRclone.startedTransfers.single['isMove'], isTrue);
      expect(container.read(clipboardProvider).hasItem, isFalse);

      // 4. Cut preserves clipboard if startTransfer throws mid-loop
      fakeRclone.failAfterCalls = 1;
      fakeRclone.startedTransfers.clear();
      notifier.cutAll([fileA, fileB], 'SrcDrive');
      await expectLater(
        () => notifier.pasteTo(targetRemote: 'DestDrive', targetPath: 'Target'),
        throwsA(isA<Exception>()),
      );
      expect(container.read(clipboardProvider).hasItem, isTrue);
      expect(container.read(clipboardProvider).isCut, isTrue);
    });
  });
}
