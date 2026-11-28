import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';

class _FakeRcloneService extends Fake implements RcloneService {
  final Map<String, List<CloudItem>> directoryData = {};
  final List<Map<String, dynamic>> copyCalls = [];
  final List<Map<String, String>> deleteCalls = [];
  final List<Map<String, String>> makeDirCalls = [];
  final List<Map<String, dynamic>> transferCalls = [];

  bool throwOnList = false;
  bool throwOnDelete = false;
  bool throwOnMakeDir = false;
  bool throwOnCopy = false;

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async {
    if (throwOnList) throw Exception('List failed');
    return List<CloudItem>.from(directoryData['$remote:$path'] ?? const []);
  }

  @override
  Future<void> makeDir({required String remote, required String dirPath}) async {
    if (throwOnMakeDir) throw Exception('Mkdir failed');
    makeDirCalls.add({'remote': remote, 'dirPath': dirPath});
  }

  @override
  Future<void> deleteFile({required String remote, required String filePath}) async {
    if (throwOnDelete) throw Exception('Delete failed');
    deleteCalls.add({'remote': remote, 'filePath': filePath});
  }

  @override
  Future<void> copyFile({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
  }) async {
    if (throwOnCopy) throw Exception('Copy failed');
    copyCalls.add({
      'srcRemote': srcRemote,
      'srcPath': srcPath,
      'dstRemote': dstRemote,
      'dstPath': dstPath,
    });
  }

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
    transferCalls.add({
      'srcRemote': srcRemote,
      'srcPath': srcPath,
      'dstRemote': dstRemote,
      'dstPath': dstPath,
      'isMove': isMove,
    });
    return TransferJob(
      id: 't_${transferCalls.length}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
    );
  }
}

void main() {
  group('FileExplorerState Breadcrumbs & Sorting Tests', () {
    test('breadcrumbs builds Home, remote root, and nested segments skipping empty slashes', () {
      const noRemote = FileExplorerState();
      expect(noRemote.breadcrumbs, hasLength(1));
      expect(noRemote.breadcrumbs.first.isRoot, isTrue);

      const nested = FileExplorerState(
        currentRemote: 'MyDrive',
        currentPath: '/Docs//2026/Invoices/',
      );
      final crumbs = nested.breadcrumbs;
      expect(crumbs.map((b) => b.label), equals(['Home', 'MyDrive', 'Docs', '2026', 'Invoices']));
      expect(crumbs.map((b) => b.path), equals(['', '', 'Docs', 'Docs/2026', 'Docs/2026/Invoices']));
    });

    test('displayItems filters hidden/search and sorts directories-first across all 6 FileSortModes', () {
      final tOld = DateTime.utc(2025);
      final tNew = DateTime.utc(2026, 6);

      final items = [
        CloudItem(name: '.hidden', path: '.hidden', isDir: false, size: 1, modTime: tNew),
        CloudItem(name: 'zeta.txt', path: 'zeta.txt', isDir: false, size: 100, modTime: tOld),
        CloudItem(name: 'alpha.txt', path: 'alpha.txt', isDir: false, size: 500, modTime: tNew),
        const CloudItem(name: 'no_date.txt', path: 'no_date.txt', isDir: false, size: 250),
        const CloudItem(name: 'FolderB', path: 'FolderB', isDir: true, size: 0),
        const CloudItem(name: 'FolderA', path: 'FolderA', isDir: true, size: 0),
      ];

      // Hidden off + nameAsc
      final base = FileExplorerState(currentRemote: 'Drive', items: items);
      expect(
        base.displayItems.map((i) => i.name),
        equals(['FolderA', 'FolderB', 'alpha.txt', 'no_date.txt', 'zeta.txt']),
      );

      // Hidden on + nameDesc
      expect(
        base.copyWith(showHiddenFiles: true, sortMode: FileSortMode.nameDesc).displayItems.map((i) => i.name),
        equals(['FolderB', 'FolderA', 'zeta.txt', 'no_date.txt', 'alpha.txt', '.hidden']),
      );

      // sizeAsc / sizeDesc (dirs stay first)
      expect(
        base.copyWith(sortMode: FileSortMode.sizeAsc).displayItems.skip(2).map((i) => i.name),
        equals(['zeta.txt', 'no_date.txt', 'alpha.txt']),
      );
      expect(
        base.copyWith(sortMode: FileSortMode.sizeDesc).displayItems.skip(2).map((i) => i.name),
        equals(['alpha.txt', 'no_date.txt', 'zeta.txt']),
      );

      // dateAsc / dateDesc put null modTime last
      expect(
        base.copyWith(sortMode: FileSortMode.dateAsc).displayItems.skip(2).map((i) => i.name),
        equals(['zeta.txt', 'alpha.txt', 'no_date.txt']),
      );
      expect(
        base.copyWith(sortMode: FileSortMode.dateDesc).displayItems.skip(2).map((i) => i.name),
        equals(['alpha.txt', 'zeta.txt', 'no_date.txt']),
      );

      // searchQuery
      expect(
        base.copyWith(searchQuery: 'LPHA').displayItems.map((i) => i.name),
        equals(['alpha.txt']),
      );
    });
  });

  group('FileExplorerNotifier Operations & Error Handling Tests', () {
    test('navigation, refresh error handling, view/sort modes, and settings showHiddenFiles sync', () async {
      final fakeRclone = _FakeRcloneService()
        ..directoryData['Drive:'] = const [
          CloudItem(name: '.env', path: '.env', isDir: false, size: 5),
          CloudItem(name: 'Docs', path: 'Docs', isDir: true, size: 0),
        ]
        ..directoryData['Drive:Docs/Sub'] = const [
          CloudItem(name: 'file.pdf', path: 'Docs/Sub/file.pdf', isDir: false, size: 10),
        ];

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileExplorerProvider.notifier);

      // refresh with null remote is a safe no-op
      await notifier.refresh();
      expect(container.read(fileExplorerProvider).currentRemote, isNull);

      // navigateUp when empty is a safe no-op
      await notifier.navigateUp();
      expect(container.read(fileExplorerProvider).currentPath, equals(''));

      await notifier.openRemote('Drive');
      expect(container.read(fileExplorerProvider).displayItems.map((i) => i.name), equals(['Docs']));

      // Toggling showHiddenFiles in settings updates explorer state reactively
      await container.read(settingsProvider.notifier).setShowHiddenFiles(true);
      expect(
        container.read(fileExplorerProvider).displayItems.map((i) => i.name),
        equals(['Docs', '.env']),
      );

      // navigateTo & navigateUp
      await notifier.navigateTo('Docs/Sub');
      expect(container.read(fileExplorerProvider).currentPath, equals('Docs/Sub'));
      expect(container.read(fileExplorerProvider).items.single.name, equals('file.pdf'));

      await notifier.navigateUp();
      expect(container.read(fileExplorerProvider).currentPath, equals('Docs'));

      await notifier.navigateUp();
      expect(container.read(fileExplorerProvider).currentPath, equals(''));

      // viewMode & sortMode
      notifier.setViewMode(FileViewMode.grid);
      notifier.setSortMode(FileSortMode.sizeDesc);
      expect(container.read(fileExplorerProvider).viewMode, equals(FileViewMode.grid));
      expect(container.read(fileExplorerProvider).sortMode, equals(FileSortMode.sizeDesc));

      // selectAll on empty list does not force selectionModeActive
      await notifier.openRemote('Drive', path: 'Empty');
      notifier.selectAll();
      expect(container.read(fileExplorerProvider).isSelectionMode, isFalse);

      // refresh error populates state.error
      fakeRclone.throwOnList = true;
      await notifier.refresh();
      expect(container.read(fileExplorerProvider).isLoading, isFalse);
      expect(container.read(fileExplorerProvider).error, contains('List failed'));
    });

    test('createDirectory, deleteItem, renameItem, deleteSelected, and transferItemsDirectly handle root/nested and errors', () async {
      final fakeRclone = _FakeRcloneService()
        ..directoryData['Drive:'] = const [
          CloudItem(name: 'root.txt', path: 'root.txt', isDir: false, size: 10),
        ]
        ..directoryData['Drive:Work'] = const [
          CloudItem(name: 'draft.txt', path: 'Work/draft.txt', isDir: false, size: 10),
          CloudItem(name: 'rel.txt', path: 'rel.txt', isDir: false, size: 12),
        ];

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileExplorerProvider.notifier);

      // Null-remote no-ops
      await notifier.createDirectory('x');
      await notifier.deleteItem(const CloudItem(name: 'a', path: 'a', isDir: false, size: 1));
      await notifier.renameItem(const CloudItem(name: 'a', path: 'a', isDir: false, size: 1), 'b');
      await notifier.deleteSelected();
      expect(
        await notifier.transferItemsDirectly(
          items: const [CloudItem(name: 'a', path: 'a', isDir: false, size: 1)],
          dstRemote: 'Other',
          dstPath: '',
        ),
        isEmpty,
      );

      // Root operations
      await notifier.openRemote('Drive');
      await notifier.createDirectory('NewFolder');
      expect(fakeRclone.makeDirCalls.last, equals({'remote': 'Drive', 'dirPath': 'NewFolder'}));

      await notifier.renameItem(
        const CloudItem(name: 'root.txt', path: 'root.txt', isDir: false, size: 10),
        'renamed.txt',
      );
      expect(fakeRclone.copyCalls.last['dstPath'], equals('renamed.txt'));
      expect(fakeRclone.deleteCalls.last['filePath'], equals('root.txt'));

      // Nested operations
      await notifier.navigateTo('Work');
      await notifier.createDirectory('Sub');
      expect(fakeRclone.makeDirCalls.last, equals({'remote': 'Drive', 'dirPath': 'Work/Sub'}));

      await notifier.renameItem(
        const CloudItem(name: 'draft.txt', path: 'Work/draft.txt', isDir: false, size: 10),
        'final.txt',
      );
      expect(fakeRclone.copyCalls.last['dstPath'], equals('Work/final.txt'));
      expect(fakeRclone.deleteCalls.last['filePath'], equals('Work/draft.txt'));

      await notifier.deleteItem(
        const CloudItem(name: 'final.txt', path: 'Work/final.txt', isDir: false, size: 10),
      );
      expect(fakeRclone.deleteCalls.last['filePath'], equals('Work/final.txt'));

      // transferItemsDirectly (move clears selection and prefixes relative path)
      notifier.enterSelectionMode();
      notifier.toggleSelection('rel.txt');
      final jobs = await notifier.transferItemsDirectly(
        items: const [
          CloudItem(name: 'rel.txt', path: 'rel.txt', isDir: false, size: 12),
          CloudItem(name: 'draft.txt', path: 'Work/draft.txt', isDir: false, size: 10),
        ],
        dstRemote: 'Backup',
        dstPath: 'Dest',
        isMove: true,
      );
      expect(jobs, hasLength(2));
      expect(fakeRclone.transferCalls[0]['srcPath'], equals('Work/rel.txt'));
      expect(fakeRclone.transferCalls[0]['dstPath'], equals('Dest/rel.txt'));
      expect(fakeRclone.transferCalls[0]['isMove'], isTrue);
      expect(fakeRclone.transferCalls[1]['srcPath'], equals('Work/draft.txt'));
      expect(container.read(fileExplorerProvider).isSelectionMode, isFalse);

      // Error paths set state.error and rethrow
      fakeRclone.throwOnMakeDir = true;
      await expectLater(() => notifier.createDirectory('Fail'), throwsException);
      expect(container.read(fileExplorerProvider).error, contains('Mkdir failed'));

      fakeRclone.throwOnDelete = true;
      notifier.toggleSelection('rel.txt');
      await expectLater(notifier.deleteSelected, throwsException);
      expect(container.read(fileExplorerProvider).error, contains('Delete failed'));
    });

    test('DualPaneActiveNotifier set() and toggle() update state', () {
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings(dualPaneEnabled: false)),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(dualPaneActiveProvider), isFalse);
      container.read(dualPaneActiveProvider.notifier).toggle();
      expect(container.read(dualPaneActiveProvider), isTrue);
      container.read(dualPaneActiveProvider.notifier).set(false);
      expect(container.read(dualPaneActiveProvider), isFalse);
    });
  });
}
