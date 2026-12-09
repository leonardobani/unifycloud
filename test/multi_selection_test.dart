import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/clipboard_provider.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';

class _RcloneServiceMock extends Fake implements RcloneService {
  _RcloneServiceMock({this.itemsToReturn = const []});
  final List<String> deletedPaths = [];
  final List<CloudItem> itemsToReturn;

  @override
  Future<void> deleteFile({
    required String remote,
    required String filePath,
  }) async {
    deletedPaths.add(filePath);
  }

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async {
    return itemsToReturn;
  }
}

class _TransferNotifierMock extends Notifier<TransferState>
    implements TransferNotifier {
  final List<String> transferredPaths = [];
  final List<List<String>> downloadBatchPaths = [];
  bool throwOnBatchDownload = false;

  @override
  TransferState build() => const TransferState();

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    transferredPaths.add(srcPath);
    return TransferJob(
      id: 'job_test_${transferredPaths.length}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      status: TransferStatus.running,
      totalBytes: 1000,
    );
  }

  @override
  Future<TransferJob> downloadFile({
    required String srcRemote,
    required String srcPath,
    String? customTargetDir,
    String? fileId,
    String? remoteDriveId,
    String? mimeType,
    String? webUrl,
  }) async {
    transferredPaths.add(srcPath);
    return TransferJob(
      id: 'download_${transferredPaths.length}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: '',
      dstPath: '/downloads/$srcPath',
      status: TransferStatus.running,
      totalBytes: 2000,
    );
  }

  @override
  Future<List<TransferJob>> downloadFiles({
    required String srcRemote,
    required List<String> srcPaths,
    String? customTargetDir,
    List<CloudItem>? items,
  }) async {
    if (throwOnBatchDownload) throw Exception('disk quota reached');
    downloadBatchPaths.add(srcPaths);
    return srcPaths
        .map(
          (path) => TransferJob(
            id: 'batch_$path',
            srcRemote: srcRemote,
            srcPath: path,
            dstRemote: '',
            dstPath: '/downloads/$path',
          ),
        )
        .toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InteractiveFileExplorerNotifier extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _InteractiveFileExplorerNotifier(this._initialState);
  final FileExplorerState _initialState;
  final List<CloudItem> deletedItems = [];
  bool throwOnDelete = false;

  @override
  FileExplorerState build() => _initialState;

  @override
  void enterSelectionMode() {
    state = state.copyWith(
      selectionModeActive: true,
      selectedPaths: const {},
    );
  }

  @override
  void toggleSelection(String path) {
    final current = Set<String>.from(state.selectedPaths);
    if (!current.remove(path)) current.add(path);
    state = state.copyWith(selectedPaths: current);
  }

  @override
  void selectAll() {
    final allPaths = state.displayItems.map((e) => e.path).toSet();
    state = state.copyWith(
      selectionModeActive: allPaths.isNotEmpty || state.selectionModeActive,
      selectedPaths: allPaths,
    );
  }

  @override
  void clearSelection() {
    state = state.copyWith(
      selectionModeActive: false,
      selectedPaths: const {},
    );
  }

  @override
  Future<void> deleteSelected() async {
    if (throwOnDelete) throw Exception('delete batch failed');
    deletedItems.addAll(state.selectedItems);
    clearSelection();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CloudAccountsNotifierMock extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _CloudAccountsNotifierMock(this._initial);
  final CloudAccountsState _initial;

  @override
  CloudAccountsState build() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const item1 =
      CloudItem(name: 'photo.jpg', path: 'Photos/photo.jpg', isDir: false, size: 1024);
  const item2 = CloudItem(
      name: 'video.mp4', path: 'Photos/video.mp4', isDir: false, size: 5000000);
  const folder =
      CloudItem(name: 'Albums', path: 'Photos/Albums', isDir: true, size: 0);

  group('Multi-Selection Unit Tests', () {
    test('FileExplorerNotifier toggles, selects all, clears and deletes selected',
        () async {
      final mockRclone =
          _RcloneServiceMock(itemsToReturn: const [item1, item2, folder]);
      final container = ProviderContainer(
        overrides: [rcloneServiceProvider.overrideWithValue(mockRclone)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileExplorerProvider.notifier);
      await notifier.openRemote('TestDrive', path: 'Photos');

      notifier.toggleSelection(item1.path);
      expect(container.read(fileExplorerProvider).isSelectionMode, isTrue);
      expect(container.read(fileExplorerProvider).selectedCount, 1);

      notifier.selectAll();
      expect(container.read(fileExplorerProvider).selectedCount, 3);

      notifier.clearSelection();
      expect(container.read(fileExplorerProvider).isSelectionMode, isFalse);

      notifier.toggleSelection(item1.path);
      notifier.toggleSelection(folder.path);
      await notifier.deleteSelected();
      expect(mockRclone.deletedPaths, containsAll([item1.path, folder.path]));
      expect(container.read(fileExplorerProvider).isSelectionMode, isFalse);
    });

    test('ClipboardNotifier copyAll, cutAll, and multi-pasteTo behave strictly',
        () async {
      final transferMock = _TransferNotifierMock();
      final container = ProviderContainer(
        overrides: [transferProvider.overrideWith(() => transferMock)],
      );
      addTearDown(container.dispose);

      final clipboard = container.read(clipboardProvider.notifier);
      clipboard.copyAll(const [item1, item2], 'CloudSrc');
      expect(container.read(clipboardProvider).count, 2);
      expect(container.read(clipboardProvider).isCut, isFalse);

      final copyJobs = await clipboard.pasteTo(
        targetRemote: 'CloudDst',
        targetPath: 'Target',
      );
      expect(copyJobs, hasLength(2));
      expect(container.read(clipboardProvider).hasItem, isTrue);

      clipboard.cutAll(const [item1, item2], 'CloudSrc');
      expect(container.read(clipboardProvider).isCut, isTrue);
      final cutJobs = await clipboard.pasteTo(
        targetRemote: 'CloudDst',
        targetPath: '',
      );
      expect(cutJobs, hasLength(2));
      expect(container.read(clipboardProvider).hasItem, isFalse);
    });
  });

  group('Multi-Selection CAB Actions & Grid Mode Tests', () {
    testWidgets(
        'CAB executes SelectAll/DeselectAll/Close, batch download, copy, cut, and Delete confirmation & error',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final explorer = _InteractiveFileExplorerNotifier(
        const FileExplorerState(
          currentRemote: 'MyDrive',
          currentPath: 'Photos',
          items: [item1, item2, folder],
          selectedPaths: {'Photos/photo.jpg'},
        ),
      );
      final transfer = _TransferNotifierMock();

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsNotifierMock(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
                ),
              ),
            ),
            fileExplorerProvider.overrideWith(() => explorer),
            transferProvider.overrideWith(() => transfer),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const MaterialApp(
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: appLocalizationsDelegates,
                home: FileExplorerScreen(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(FileExplorerScreen)),
      )!;

      // CAB shows 1 selected & hides upload button
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.byIcon(Icons.upload_rounded), findsNothing);
      expect(find.byType(Checkbox), findsNWidgets(3));

      // Select all -> 3 selected -> copy_rounded -> populates clipboard with 3 items
      await tester.tap(find.byIcon(Icons.select_all));
      await tester.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.copy_rounded));
      await tester.pumpAndSettle();
      expect(container.read(clipboardProvider).count, 3);
      expect(container.read(clipboardProvider).isCut, isFalse);
      expect(explorer.state.isSelectionMode, isFalse);

      // Re-select via checklist button + tap items -> cut_rounded -> populates clipboard with isCut = true
      await tester.tap(find.byIcon(Icons.checklist_rounded));
      await tester.pumpAndSettle();
      expect(find.text('0 selected'), findsOneWidget);
      await tester.tap(find.text('photo.jpg'));
      await tester.tap(find.text('video.mp4'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.cut_rounded));
      await tester.pumpAndSettle();
      expect(container.read(clipboardProvider).count, 2);
      expect(container.read(clipboardProvider).isCut, isTrue);

      // Re-select photo.jpg -> tap CAB Download -> dispatches downloadFiles
      await tester.tap(find.byIcon(Icons.checklist_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('photo.jpg'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.download_outlined));
      await tester.pumpAndSettle();
      expect(transfer.downloadBatchPaths, hasLength(1));
      expect(transfer.downloadBatchPaths.single, ['Photos/photo.jpg']);

      // Delete confirmation dialog: Cancel keeps items, error shows SnackBar, Confirm deletes
      ScaffoldMessenger.of(
        tester.element(find.byType(FileExplorerScreen)),
      ).clearSnackBars();
      explorer.toggleSelection('Photos/photo.jpg');
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(l10n.cancel),
        ),
      );
      await tester.pumpAndSettle();
      expect(explorer.deletedItems, isEmpty);

      explorer.throwOnDelete = true;
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, l10n.delete));
      await tester.pumpAndSettle();
      expect(find.textContaining('delete batch failed'), findsOneWidget);

      explorer.throwOnDelete = false;
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, l10n.delete));
      await tester.pumpAndSettle();
      expect(explorer.deletedItems, [item1]);
      expect(explorer.state.isSelectionMode, isFalse);
    });

    testWidgets('Grid view renders checkboxes cleanly in selection mode',
        (tester) async {
      final explorer = _InteractiveFileExplorerNotifier(
        const FileExplorerState(
          currentRemote: 'MyDrive',
          currentPath: 'Photos',
          items: [item1, item2],
          viewMode: FileViewMode.grid,
          selectedPaths: {'Photos/photo.jpg'},
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsNotifierMock(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'MyDrive', type: 'drive')],
                ),
              ),
            ),
            fileExplorerProvider.overrideWith(() => explorer),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: FileExplorerScreen(),
          ),
        ),
      );

      expect(find.byType(Checkbox), findsNWidgets(2));
      expect(find.text('1 selected'), findsOneWidget);
    });
  });
}
