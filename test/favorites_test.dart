import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/favorite_item.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';

class _InMemorySecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> store = {};
  int writeCalls = 0;
  bool throwOnRead = false;
  bool throwOnWrite = false;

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
    if (throwOnRead) throw Exception('Storage read error');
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
    if (throwOnWrite) throw Exception('Storage write error');
    writeCalls++;
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }
}

void main() {
  group('FavoriteItem Model Tests', () {
    test('serializes, deserializes, handles missing/malformed JSON, and converts toCloudItem', () {
      final item = FavoriteItem(
        remote: 'MyDrive',
        path: 'Docs/report.pdf',
        name: 'report.pdf',
        isDir: false,
        size: 4096,
        mimeType: 'application/pdf',
        pinnedAt: DateTime.utc(2026, 11, 27, 12),
      );

      final json = item.toJson();
      expect(json['mime_type'], equals('application/pdf'));
      final decoded = FavoriteItem.fromJson(json);
      expect(decoded, equals(item));
      expect(decoded.hashCode, equals(item.hashCode));
      expect(decoded.storageId, equals('MyDrive:Docs/report.pdf'));

      // Equality excludes pinnedAt, differs on other fields
      expect(
        decoded,
        equals(
          FavoriteItem(
            remote: 'MyDrive',
            path: 'Docs/report.pdf',
            name: 'report.pdf',
            isDir: false,
            size: 4096,
            mimeType: 'application/pdf',
            pinnedAt: DateTime.utc(2030),
          ),
        ),
      );
      expect(
        decoded,
        isNot(
          equals(
            FavoriteItem(
              remote: 'Other',
              path: 'Docs/report.pdf',
              name: 'report.pdf',
              isDir: false,
              size: 4096,
              mimeType: 'application/pdf',
              pinnedAt: DateTime.utc(2026, 11, 27, 12),
            ),
          ),
        ),
      );
      expect(
        decoded,
        isNot(
          equals(
            FavoriteItem(
              remote: 'MyDrive',
              path: 'Docs/report.pdf',
              name: 'report.pdf',
              isDir: true,
              size: 4096,
              mimeType: 'application/pdf',
              pinnedAt: DateTime.utc(2026, 11, 27, 12),
            ),
          ),
        ),
      );

      final cloudItem = decoded.toCloudItem();
      expect(cloudItem.name, equals('report.pdf'));
      expect(cloudItem.path, equals('Docs/report.pdf'));
      expect(cloudItem.isDir, isFalse);
      expect(cloudItem.size, equals(4096));
      expect(cloudItem.mimeType, equals('application/pdf'));

      // Omitting mimeType and handling malformed pinned_at
      final minimal = FavoriteItem.fromJson({'pinned_at': 'bad-date'});
      expect(minimal.remote, equals(''));
      expect(minimal.pinnedAt, equals(DateTime.fromMillisecondsSinceEpoch(0)));
      expect(minimal.toJson().containsKey('mime_type'), isFalse);
    });
  });

  group('FavoritesNotifier Tests', () {
    test('toggles, resolves canonicalPath, validates remote, and persists JSON cleanly', () async {
      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(favoritesProvider.notifier);
      const file = CloudItem(
        name: 'notes.txt',
        path: 'notes.txt',
        isDir: false,
        size: 120,
      );

      // Empty/whitespace remote rejected
      expect(
        await notifier.toggleFavorite(remote: '   ', item: file),
        isFalse,
      );
      expect(container.read(favoritesProvider), isEmpty);
      expect(storage.writeCalls, equals(0));

      expect(
        FavoritesNotifier.canonicalPath('notes.txt', '/Work/2026/'),
        equals('Work/2026/notes.txt'),
      );

      final pinned = await notifier.toggleFavorite(
        remote: ' MyDrive ',
        item: file,
        currentPath: 'Work/2026',
      );
      expect(pinned, isTrue);
      expect(container.read(favoritesProvider), hasLength(1));
      expect(container.read(favoritesProvider).first.remote, equals('MyDrive'));
      expect(
        container.read(favoritesProvider).first.path,
        equals('Work/2026/notes.txt'),
      );
      expect(
        notifier.isPinned('MyDrive', 'notes.txt', currentPath: 'Work/2026'),
        isTrue,
      );
      expect(
        notifier.isPinned('MyDrive', 'Work/2026/notes.txt'),
        isTrue,
      );

      // Verify serialized JSON in storage
      final savedList = jsonDecode(storage.store[FavoritesNotifier.favoritesStorageKey]!) as List;
      expect(savedList, hasLength(1));
      expect((savedList.first as Map)['remote'], equals('MyDrive'));

      // Re-create container to confirm load from storage
      final container2 = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container2.dispose);
      container2.read(favoritesProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container2.read(favoritesProvider), hasLength(1));
      expect(
        container2.read(favoritesProvider).first.path,
        equals('Work/2026/notes.txt'),
      );

      // Unpin toggles off
      final unpinned = await notifier.toggleFavorite(
        remote: 'MyDrive',
        item: file,
        currentPath: 'Work/2026',
      );
      expect(unpinned, isFalse);
      expect(container.read(favoritesProvider), isEmpty);
    });

    test('removeFavorite, removeByRemote, invalid-entry filtering, and error tolerance work properly', () async {
      final storage = _InMemorySecureStorage();
      // Pre-seed storage including an invalid entry missing remote
      storage.store[FavoritesNotifier.favoritesStorageKey] = jsonEncode([
        {
          'remote': 'DriveA',
          'path': 'a.pdf',
          'name': 'a.pdf',
          'is_dir': false,
          'pinned_at': DateTime.utc(2026, 11, 27).toIso8601String(),
        },
        {
          'remote': '',
          'path': 'bad.pdf',
          'name': 'bad.pdf',
          'is_dir': false,
        },
        {
          'remote': 'DriveB',
          'path': 'b.pdf',
          'name': 'b.pdf',
          'is_dir': false,
          'pinned_at': DateTime.utc(2026, 11, 27).toIso8601String(),
        },
      ]);

      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(favoritesProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(favoritesProvider), hasLength(2));

      // removeFavorite non-matching is a no-op (no write)
      final writesBefore = storage.writeCalls;
      await notifier.removeFavorite('DriveA', 'missing.pdf');
      expect(storage.writeCalls, equals(writesBefore));

      // removeFavorite matching removes and persists
      await notifier.removeFavorite('DriveA', 'a.pdf');
      expect(container.read(favoritesProvider).map((f) => f.remote), equals(['DriveB']));
      expect(storage.writeCalls, equals(writesBefore + 1));

      // removeByRemote non-matching is a no-op
      await notifier.removeByRemote('NonExistent');
      expect(storage.writeCalls, equals(writesBefore + 1));

      // removeByRemote matching removes and persists
      await notifier.removeByRemote('DriveB');
      expect(container.read(favoritesProvider), isEmpty);
      expect(storage.writeCalls, equals(writesBefore + 2));

      // Storage write/read exceptions do not crash
      storage.throwOnWrite = true;
      await expectLater(
        notifier.toggleFavorite(
          remote: 'DriveC',
          item: const CloudItem(name: 'c.txt', path: 'c.txt', isDir: false, size: 1),
        ),
        completion(isTrue),
      );

      storage.throwOnRead = true;
      final badContainer = ProviderContainer(
        overrides: [settingsStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(badContainer.dispose);
      badContainer.read(favoritesProvider);
      await Future<void>.delayed(Duration.zero);
      expect(badContainer.read(favoritesProvider), isEmpty);
    });
  });
}
