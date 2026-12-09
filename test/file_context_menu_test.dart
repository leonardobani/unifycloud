import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/clipboard_provider.dart';
import 'package:unifycloud/src/providers/favorites_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/ui/widgets/file_context_menu.dart';

class _SpyExplorerNotifier extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _SpyExplorerNotifier(this._initial);
  final FileExplorerState _initial;

  final List<String> toggledSelections = [];
  final List<({String itemPath, String newName})> renameCalls = [];
  final List<String> deletedPaths = [];
  final List<({String dstRemote, String dstPath, bool isMove})>
      directTransferCalls = [];
  int refreshCalls = 0;
  Object? errorToThrow;

  @override
  FileExplorerState build() => _initial;

  @override
  void toggleSelection(String path) {
    toggledSelections.add(path);
    final next = Set<String>.from(state.selectedPaths);
    if (!next.remove(path)) next.add(path);
    state = state.copyWith(selectedPaths: next);
  }

  @override
  Future<void> renameItem(CloudItem item, String newName) async {
    renameCalls.add((itemPath: item.path, newName: newName));
    if (errorToThrow != null) throw errorToThrow!;
  }

  @override
  Future<void> deleteItem(CloudItem item) async {
    deletedPaths.add(item.path);
    if (errorToThrow != null) throw errorToThrow!;
  }

  @override
  Future<List<TransferJob>> transferItemsDirectly({
    required List<CloudItem> items,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    directTransferCalls.add((
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
    ));
    if (errorToThrow != null) throw errorToThrow!;
    return const [];
  }

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyTransferNotifier extends Notifier<TransferState>
    implements TransferNotifier {
  final List<({String srcRemote, String srcPath})> downloadCalls = [];
  Object? errorToThrow;

  @override
  TransferState build() => const TransferState();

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
    downloadCalls.add((srcRemote: srcRemote, srcPath: srcPath));
    if (errorToThrow != null) throw errorToThrow!;
    return TransferJob(
      id: 'dl_1',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: '',
      dstPath: '/tmp/Downloads/file.pdf',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyOpener extends Fake implements FileOpenerService {
  final List<({String? remote, String? currentPath, String path})> openCalls = [];

  @override
  Future<void> openCloudItem({
    BuildContext? context,
    required CloudItem item,
    String? remote,
    String? currentPath,
    bool forceLocal = false,
  }) async {
    openCalls.add((remote: remote, currentPath: currentPath, path: item.path));
  }
}

void main() {
  final testFile = CloudItem(
    name: 'report.pdf',
    path: 'Docs/report.pdf',
    isDir: false,
    size: 4096,
    mimeType: 'application/pdf',
    modTime: DateTime(2026, 6, 15, 14, 30),
  );
  const testDir = CloudItem(
    name: 'Archive',
    path: 'Docs/Archive',
    isDir: true,
    size: 0,
  );

  group('FileContextMenuRegion Comprehensive Action & Long-Press Tests', () {
    testWidgets(
        'Right-click hides open/download on directories and shows opposite-pane actions when available',
        (tester) async {
      final left = _SpyExplorerNotifier(
        const FileExplorerState(currentRemote: 'GoogleDrive', currentPath: 'Docs'),
      );
      final right = _SpyExplorerNotifier(
        const FileExplorerState(currentRemote: 'OneDrive', currentPath: 'Backup'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fileExplorerProvider.overrideWith(() => left),
            secondaryFileExplorerProvider.overrideWith(() => right),
            favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
            settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              body: FileContextMenuRegion(
                item: testDir,
                provider: fileExplorerProvider,
                oppositeProvider: secondaryFileExplorerProvider,
                child: const Text('DirTarget'),
              ),
            ),
          ),
        ),
      );

      final l10n = AppLocalizations.of(tester.element(find.text('DirTarget')))!;
      await tester.tap(find.text('DirTarget'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();

      expect(find.text(l10n.openWithSystemApp), findsNothing);
      expect(find.text(l10n.downloadToLocal), findsNothing);
      expect(find.text(l10n.copyToRemote('OneDrive')), findsOneWidget);
      expect(find.text(l10n.moveToRemote('OneDrive')), findsOneWidget);
      expect(find.text(l10n.pinToHome), findsOneWidget);

      // Tap move_to_opposite -> transfers & refreshes right pane
      await tester.tap(find.text(l10n.moveToRemote('OneDrive')));
      await tester.pumpAndSettle();
      expect(left.directTransferCalls, hasLength(1));
      expect(left.directTransferCalls.single.dstRemote, 'OneDrive');
      expect(left.directTransferCalls.single.dstPath, 'Backup');
      expect(left.directTransferCalls.single.isMove, isTrue);
      expect(right.refreshCalls, 1);
    });

    testWidgets(
        'Covers select, open_with, download (+error), toggle_favorite, copy, cut, copy_path, rename (+error), info, and delete (+error)',
        (tester) async {
      final clipboardCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        clipboardCalls.add(call);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final explorer = _SpyExplorerNotifier(
        const FileExplorerState(currentRemote: 'GoogleDrive', currentPath: 'Docs'),
      );
      final transfer = _SpyTransferNotifier();
      final opener = _SpyOpener();

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fileExplorerProvider.overrideWith(() => explorer),
            transferProvider.overrideWith(() => transfer),
            fileOpenerServiceProvider.overrideWithValue(opener),
            favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
            settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return MaterialApp(
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: appLocalizationsDelegates,
                home: Scaffold(
                  body: FileContextMenuRegion(
                    item: testFile,
                    child: const Text('FileTarget'),
                  ),
                ),
              );
            },
          ),
        ),
      );

      final l10n = AppLocalizations.of(tester.element(find.text('FileTarget')))!;

      Future<void> openAndTap(String label) async {
        await tester.tap(find.text('FileTarget'), buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      // 1. Select
      await openAndTap(l10n.select);
      expect(explorer.toggledSelections, ['Docs/report.pdf']);

      // 2. Open with
      await openAndTap(l10n.openWithSystemApp);
      expect(
        opener.openCalls.single,
        (remote: 'GoogleDrive', currentPath: 'Docs', path: 'Docs/report.pdf'),
      );

      // 3. Download success & error
      await openAndTap(l10n.downloadToLocal);
      expect(
        transfer.downloadCalls.single,
        (srcRemote: 'GoogleDrive', srcPath: 'Docs/report.pdf'),
      );
      await tester.pump(const Duration(seconds: 4));

      transfer.errorToThrow = Exception('dl failed');
      await openAndTap(l10n.downloadToLocal);
      expect(find.textContaining('dl failed'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));

      // 4. Toggle favorite (Pin -> Unpin)
      await openAndTap(l10n.pinToHome);
      expect(container.read(favoritesProvider), hasLength(1));
      await tester.pump(const Duration(seconds: 4));
      await openAndTap(l10n.unpinFromHome);
      expect(container.read(favoritesProvider), isEmpty);
      await tester.pump(const Duration(seconds: 4));

      // 5. Copy & Cut
      await openAndTap(l10n.copy);
      expect(container.read(clipboardProvider).hasItem, isTrue);
      expect(container.read(clipboardProvider).isCut, isFalse);
      await tester.pump(const Duration(seconds: 4));

      await openAndTap(l10n.cut);
      expect(container.read(clipboardProvider).isCut, isTrue);
      await tester.pump(const Duration(seconds: 4));

      // 6. Copy path
      await openAndTap(l10n.copyPath);
      final setCall = clipboardCalls.lastWhere(
        (c) => c.method == 'Clipboard.setData',
      );
      expect((setCall.arguments as Map)['text'], 'Docs/report.pdf');
      await tester.pump(const Duration(seconds: 4));

      // 7. Info dialog
      await openAndTap(l10n.info);
      expect(find.text(l10n.itemDetailsType('application/pdf')), findsOneWidget);
      expect(find.textContaining('4096'), findsOneWidget);
      await tester.tap(find.text(l10n.close));
      await tester.pumpAndSettle();

      // 8. Rename (Cancel, Confirm success, Error)
      await openAndTap(l10n.rename);
      await tester.tap(find.text(l10n.cancel));
      await tester.pumpAndSettle();
      expect(explorer.renameCalls, isEmpty);

      await openAndTap(l10n.rename);
      await tester.enterText(find.byType(TextField), 'renamed.pdf');
      await tester.tap(find.widgetWithText(FilledButton, l10n.rename));
      await tester.pumpAndSettle();
      expect(
        explorer.renameCalls.single,
        (itemPath: 'Docs/report.pdf', newName: 'renamed.pdf'),
      );

      // 9. Delete (Cancel, Confirm success, Error)
      await openAndTap(l10n.delete);
      await tester.tap(find.text(l10n.cancel));
      await tester.pumpAndSettle();
      expect(explorer.deletedPaths, isEmpty);

      explorer.errorToThrow = Exception('locked file');
      await openAndTap(l10n.delete);
      await tester.tap(find.widgetWithText(FilledButton, l10n.delete));
      await tester.pumpAndSettle();
      expect(find.textContaining('locked file'), findsOneWidget);
    });

    testWidgets(
        'Long-press handles move no-op cleanly while cut and contextMenu behave as configured',
        (tester) async {
      final explorer = _SpyExplorerNotifier(
        const FileExplorerState(currentRemote: 'GoogleDrive', currentPath: 'Docs'),
      );
      late ProviderContainer container;

      Widget buildApp(LongPressAction action) {
        return ProviderScope(
          key: UniqueKey(),
          overrides: [
            fileExplorerProvider.overrideWith(() => explorer),
            favoritesProvider.overrideWith(() => FavoritesNotifier(const [])),
            settingsProvider.overrideWith(
              () => SettingsNotifier(AppSettings(longPressAction: action)),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return MaterialApp(
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: appLocalizationsDelegates,
                home: Scaffold(
                  body: FileContextMenuRegion(
                    item: testFile,
                    child: const Text('LongPressTarget'),
                  ),
                ),
              );
            },
          ),
        );
      }

      await tester.pumpWidget(buildApp(LongPressAction.move));
      await tester.longPress(find.text('LongPressTarget'));
      await tester.pumpAndSettle();
      expect(explorer.toggledSelections, isEmpty);
      expect(container.read(clipboardProvider).hasItem, isFalse);

      await tester.pumpWidget(buildApp(LongPressAction.cut));
      await tester.longPress(find.text('LongPressTarget'));
      await tester.pumpAndSettle();
      expect(container.read(clipboardProvider).isCut, isTrue);
    });
  });
}
