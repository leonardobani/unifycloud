import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/pane_drag_data.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';

void main() {
  group('StorageQuota Model Tests', () {
    test('computes effectiveTotal, effectiveUsed, effectiveFree across partial and overflow fields', () {
      // Total missing (-1) derived from used + free
      const derivedTotal = StorageQuota(used: 300, free: 700);
      expect(derivedTotal.hasData, isTrue);
      expect(derivedTotal.effectiveTotal, equals(1000));
      expect(derivedTotal.effectiveUsed, equals(300));
      expect(derivedTotal.effectiveFree, equals(700));
      expect(derivedTotal.usedPercentage, closeTo(0.3, 0.0001));

      // Free missing (-1) derived from total - used
      const derivedFree = StorageQuota(total: 1000, used: 250);
      expect(derivedFree.effectiveFree, equals(750));
      expect(derivedFree.usedPercentage, closeTo(0.25, 0.0001));

      // Used missing (-1) derived from total - free, clamped at 0 when free > total
      const freeExceedsTotal = StorageQuota(total: 500, free: 800);
      expect(freeExceedsTotal.effectiveUsed, equals(0));

      // Used > total clamps free to 0 and percentage to 1.0
      const overQuota = StorageQuota(total: 500, used: 900);
      expect(overQuota.effectiveFree, equals(0));
      expect(overQuota.usedPercentage, equals(1.0));

      // Zero or empty quota
      const empty = StorageQuota();
      expect(empty.hasData, isFalse);
      expect(empty.usedPercentage, equals(0.0));
      expect(const StorageQuota(total: 0, used: 0, free: 0).usedPercentage, equals(0.0));
    });

    test('formatBytes formats B, KB, MB, GB, TB, PB and negative values accurately', () {
      expect(StorageQuota.formatBytes(-5), equals('--'));
      expect(StorageQuota.formatBytes(-1), equals('--'));
      expect(StorageQuota.formatBytes(0), equals('0 B'));
      expect(StorageQuota.formatBytes(512), equals('512.0 B'));
      expect(StorageQuota.formatBytes(1024), equals('1.0 KB'));
      expect(StorageQuota.formatBytes(1024 * 1024 * 5), equals('5.0 MB'));
      expect(StorageQuota.formatBytes(1024 * 1024 * 1024 * 2), equals('2.0 GB'));
      expect(StorageQuota.formatBytes(1024 * 1024 * 1024 * 1024 * 3), equals('3.0 TB'));
      expect(StorageQuota.formatBytes(1024 * 1024 * 1024 * 1024 * 1024 * 2), equals('2.0 PB'));
    });

    test('fromJson defaults missing fields to -1 and toJson round-trips', () {
      final defaulted = StorageQuota.fromJson({});
      expect(defaulted.total, equals(-1));
      expect(defaulted.used, equals(-1));
      expect(defaulted.free, equals(-1));
      expect(defaulted.hasData, isFalse);

      final parsed = StorageQuota.fromJson({'total': 2048, 'used': 512, 'free': 1536});
      expect(parsed.toJson(), equals({'total': 2048, 'used': 512, 'free': 1536}));
      expect(parsed.toString(), contains('total: 2048'));
    });
  });

  group('CloudRemote & CloudItem Model Tests', () {
    test('CloudRemote fromJson/toJson/copyWith handle optional description, remote, and quota', () {
      final minimal = CloudRemote.fromJson({});
      expect(minimal.name, equals(''));
      expect(minimal.type, equals(''));
      expect(minimal.description, isNull);
      expect(minimal.remote, isNull);
      expect(minimal.quota, isNull);

      final full = CloudRemote.fromJson({
        'name': 'Vault',
        'type': 'crypt',
        'description': 'Encrypted drive',
        'remote': 'MyDrive:/vault',
        'quota': {'total': 1000, 'used': 200, 'free': 800},
      });
      expect(full.isCrypt, isTrue);
      expect(full.description, equals('Encrypted drive'));
      expect(full.quota?.effectiveTotal, equals(1000));

      final json = full.toJson();
      expect(json['description'], equals('Encrypted drive'));
      expect(json['remote'], equals('MyDrive:/vault'));
      expect((json['quota'] as Map)['used'], equals(200));

      final copied = full.copyWith(description: 'Updated');
      expect(copied.description, equals('Updated'));
      expect(copied.isCrypt, isTrue); // derived from type == 'crypt'
      expect(copied.toString(), contains('Vault'));
    });

    test('CloudItem fromJson handles missing fields, valid/invalid mod_time, and toJson omits nulls', () {
      final invalidDate = CloudItem.fromJson({
        'name': 'notes.txt',
        'path': 'docs/notes.txt',
        'is_dir': false,
        'size': 42,
        'mod_time': 'not-an-iso-date',
      });
      expect(invalidDate.name, equals('notes.txt'));
      expect(invalidDate.modTime, isNull);
      expect(invalidDate.toJson(), equals({
        'name': 'notes.txt',
        'path': 'docs/notes.txt',
        'is_dir': false,
        'size': 42,
      }));

      final valid = CloudItem.fromJson({
        'name': 'report.pdf',
        'path': 'report.pdf',
        'is_dir': false,
        'size': 1024,
        'mod_time': '2026-11-28T10:00:00.000Z',
        'mime_type': 'application/pdf',
        'id': 'file_123',
      });
      expect(valid.modTime, equals(DateTime.utc(2026, 11, 28, 10)));
      final json = valid.toJson();
      expect(json['mime_type'], equals('application/pdf'));
      expect(json['id'], equals('file_123'));
      expect(json['mod_time'], equals('2026-11-28T10:00:00.000Z'));
      expect(valid.toString(), contains('report.pdf'));
    });
  });

  group('RcloneResponse Model Tests', () {
    test('parses success with data, success with null data, failure discarding data, and throws on bad JSON', () {
      final ok = RcloneResponse<int>.fromJson(
        '{"success": true, "data": 42}',
        (d) => d as int,
      );
      expect(ok.success, isTrue);
      expect(ok.data, equals(42));
      expect(ok.error, isNull);

      final okNullData = RcloneResponse<int>.fromJson(
        '{"success": true}',
        (d) => d as int,
      );
      expect(okNullData.success, isTrue);
      expect(okNullData.data, isNull);

      final fail = RcloneResponse<int>.fromJson(
        '{"success": false, "error": "boom", "data": 99}',
        (d) => d as int,
      );
      expect(fail.success, isFalse);
      expect(fail.error, equals('boom'));
      expect(fail.data, isNull);

      expect(
        () => RcloneResponse<int>.fromJson('{invalid', (d) => d as int),
        throwsFormatException,
      );
    });
  });

  group('PaneDragData Model Tests', () {
    test('exposes count, primaryName, and isMove defaults/overrides', () {
      final emptyDrag = PaneDragData(
        sourceRemote: 'DriveA',
        sourcePath: 'folder',
        items: const [],
        sourceProvider: fileExplorerProvider,
      );
      expect(emptyDrag.count, equals(0));
      expect(emptyDrag.primaryName, equals(''));
      expect(emptyDrag.isMove, isFalse);

      final multiDrag = PaneDragData(
        sourceRemote: 'DriveA',
        sourcePath: 'folder',
        items: const [
          CloudItem(name: 'first.txt', path: 'folder/first.txt', isDir: false, size: 10),
          CloudItem(name: 'second.txt', path: 'folder/second.txt', isDir: false, size: 20),
        ],
        sourceProvider: secondaryFileExplorerProvider,
        isMove: true,
      );
      expect(multiDrag.count, equals(2));
      expect(multiDrag.primaryName, equals('first.txt'));
      expect(multiDrag.isMove, isTrue);
      expect(multiDrag.sourceRemote, equals('DriveA'));
      expect(multiDrag.sourcePath, equals('folder'));
      expect(multiDrag.sourceProvider, equals(secondaryFileExplorerProvider));
    });
  });
}
