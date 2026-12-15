import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/pane_drag_data.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/clipboard_provider.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/widgets/commander_action_bar.dart';
import 'package:unifycloud/src/ui/widgets/file_explorer_pane_view.dart';

class _FakeDualPaneRclone extends Fake implements RcloneService {
  final List<Map<String, dynamic>> transfers = [];
  bool throwOnTransfer = false;

  @override
  Future<List<TransferJob>> getAllTransfers() async => [];

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async =>
      const [];

  @override
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    if (throwOnTransfer) throw Exception('backend transfer error');
    transfers.add({
      'srcRemote': srcRemote,
      'srcPath': srcPath,
      'dstRemote': dstRemote,
      'dstPath': dstPath,
      'isMove': isMove,
    });
    return TransferJob(
      id: 'dp_${transfers.length}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      isMove: isMove,
      status: TransferStatus.running,
    );
  }
}

class _CloudAccountsNotifierMock extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _CloudAccountsNotifierMock(this._state);
  final CloudAccountsState _state;

  @override
  CloudAccountsState build() => _state;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyPaneNotifier extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _SpyPaneNotifier(this._initial);
  final FileExplorerState _initial;
  int refreshCalls = 0;
  final List<({String remote, String path})> openRemoteCalls = [];

  @override
  FileExplorerState build() => _initial;

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }

  @override
  void prefetchFolderOnHover(String folderPath) {}

  @override
  Future<void> openRemote(String remote, {String path = ''}) async {
    openRemoteCalls.add((remote: remote, path: path));
    state = state.copyWith(currentRemote: remote, currentPath: path);
  }

  @override
  void clearSelection() {
    state = state.copyWith(selectionModeActive: false, selectedPaths: const {});
  }

  @override
  void toggleSelection(String path) {
    final next = Set<String>.from(state.selectedPaths);
    if (!next.remove(path)) next.add(path);
    state = state.copyWith(selectedPaths: next);
  }

  @override
  Future<List<TransferJob>> transferItemsDirectly({
    required List<CloudItem> items,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    final srcRemote = state.currentRemote;
    if (srcRemote == null || srcRemote.isEmpty || dstRemote.isEmpty) {
      throw StateError('Both source and destination remotes must be selected');
    }
    final transfer = ref.read(transferProvider.notifier);
    final jobs = <TransferJob>[];
    for (final item in items) {
      final cleanDst = dstPath.endsWith('/') && dstPath.isNotEmpty
          ? dstPath.substring(0, dstPath.length - 1)
          : dstPath;
      final fullDst = cleanDst.isEmpty ? item.name : '$cleanDst/${item.name}';
      final job = await transfer.startTransfer(
        srcRemote: srcRemote,
        srcPath: item.path,
        dstRemote: dstRemote,
        dstPath: fullDst,
        isMove: isMove,
      );
      jobs.add(job);
    }
    return jobs;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const item1 =
      CloudItem(name: 'photo.jpg', path: 'photo.jpg', isDir: false, size: 5000);
  const item2 =
      CloudItem(name: 'doc.pdf', path: 'Archives/doc.pdf', isDir: false, size: 2000);
  const folder1 =
      CloudItem(name: 'Backup', path: 'Backup', isDir: true, size: 0);

  const remoteDrive = CloudRemote(name: 'GoogleDrive', type: 'drive');
  const remoteOneDrive = CloudRemote(name: 'OneDrive', type: 'onedrive');
  const remoteLocal = CloudRemote(name: 'Disco Locale', type: 'local');

  group('Real FileExplorerNotifier & DualPane Unit Tests', () {
    test('Real FileExplorerNotifier.transferItemsDirectly dispatches copy/move and guards missing remote',
        () async {
      final fakeRclone = _FakeDualPaneRclone();
      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
        ],
      );
      addTearDown(container.dispose);

      final left = container.read(fileExplorerProvider.notifier);
      final right = container.read(secondaryFileExplorerProvider.notifier);

      // Missing source remote guard returns empty list cleanly
      expect(
        await left.transferItemsDirectly(
          items: const [item1],
          dstRemote: 'OneDrive',
          dstPath: 'Dest',
        ),
        isEmpty,
      );
      expect(fakeRclone.transfers, isEmpty);

      await left.openRemote('GoogleDrive', path: 'Work');
      await right.openRemote('OneDrive', path: 'Personal');
      expect(container.read(fileExplorerProvider).currentRemote, 'GoogleDrive');
      expect(
        container.read(secondaryFileExplorerProvider).currentRemote,
        'OneDrive',
      );

      final jobs = await left.transferItemsDirectly(
        items: const [item1],
        dstRemote: 'OneDrive',
        dstPath: 'Personal',
        isMove: true,
      );
      expect(jobs, hasLength(1));
      expect(fakeRclone.transfers.single['srcRemote'], 'GoogleDrive');
      expect(fakeRclone.transfers.single['dstRemote'], 'OneDrive');
      expect(fakeRclone.transfers.single['dstPath'], 'Personal/photo.jpg');
      expect(fakeRclone.transfers.single['isMove'], isTrue);
    });

    test('dualPaneActiveProvider toggles, resolveDualPaneActive enforces 600px floor & orientation, and AppSettings serializes dual_pane_mode', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(dualPaneActiveProvider), isTrue);
      container.read(dualPaneActiveProvider.notifier).toggle();
      expect(container.read(dualPaneActiveProvider), isFalse);

      // >= 600px portrait (e.g. unfolded foldable / tablet / split desktop)
      expect(
        resolveDualPaneActive(
          mode: DualPaneMode.always,
          isLandscape: false,
          viewportWidth: 640,
        ),
        isTrue,
      );
      expect(
        resolveDualPaneActive(
          mode: DualPaneMode.landscapeOnly,
          isLandscape: false,
          viewportWidth: 640,
        ),
        isFalse,
      );
      expect(
        resolveDualPaneActive(
          mode: DualPaneMode.landscapeOnly,
          isLandscape: false,
          viewportWidth: 640,
          sessionOverride: true,
        ),
        isTrue,
      );

      // >= 600px landscape (every modern phone in landscape, e.g. 667x375)
      expect(
        resolveDualPaneActive(
          mode: DualPaneMode.landscapeOnly,
          isLandscape: true,
          viewportWidth: 667,
        ),
        isTrue,
      );
      expect(
        resolveDualPaneActive(
          mode: DualPaneMode.always,
          isLandscape: true,
          viewportWidth: 667,
        ),
        isTrue,
      );
      expect(
        resolveDualPaneActive(
          mode: DualPaneMode.off,
          isLandscape: true,
          viewportWidth: 667,
        ),
        isFalse,
      );

      // < 600px narrow screens always fall back safely to single-pane
      expect(
        resolveDualPaneActive(
          mode: DualPaneMode.always,
          isLandscape: false,
          viewportWidth: 390,
        ),
        isFalse,
      );
      expect(
        resolveDualPaneActive(
          mode: DualPaneMode.landscapeOnly,
          isLandscape: true,
          viewportWidth: 550,
        ),
        isFalse,
      );
      expect(
        resolveDualPaneActive(
          mode: DualPaneMode.always,
          isLandscape: false,
          viewportWidth: 390,
          sessionOverride: true,
        ),
        isFalse,
      );

      const s = AppSettings(dualPaneEnabled: false);
      expect(AppSettings.fromJson(s.toJson()).dualPaneEnabled, isFalse);
      expect(AppSettings.fromJson(s.toJson()).dualPaneMode, DualPaneMode.off);

      const always = AppSettings(dualPaneMode: DualPaneMode.always);
      expect(
        AppSettings.fromJson(always.toJson()).dualPaneMode,
        DualPaneMode.always,
      );
    });
  });

  group('Dual-Pane Responsive, CommanderActionBar & DragTarget Tests', () {
    testWidgets(
        'Phones in landscape (>=600px) and portrait tablets (>=600px) support dual pane, while narrow portrait phones (<600px) safely stay single-pane',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final leftNotifier = _SpyPaneNotifier(
        const FileExplorerState(
          currentRemote: 'GoogleDrive',
          currentPath: 'Projects',
          items: [item1],
        ),
      );
      final rightNotifier = _SpyPaneNotifier(
        const FileExplorerState(
          currentRemote: 'OneDrive',
          currentPath: 'Archives',
          items: [folder1],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsNotifierMock(
                const CloudAccountsState(
                  remotes: [remoteDrive, remoteOneDrive, remoteLocal],
                ),
              ),
            ),
            fileExplorerProvider.overrideWith(() => leftNotifier),
            secondaryFileExplorerProvider.overrideWith(() => rightNotifier),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: FileExplorerScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FileExplorerPaneView), findsNWidgets(2));
      expect(find.byType(CommanderActionBar), findsOneWidget);
      expect(find.text('Copy to right ->'), findsOneWidget);
      expect(find.text('<- Copy to left'), findsOneWidget);

      // Toggle off & back on via AppBar splitscreen button
      await tester.tap(find.byIcon(Icons.splitscreen).first);
      await tester.pumpAndSettle();
      expect(find.byType(FileExplorerPaneView), findsOneWidget);
      await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(FileExplorerPaneView), findsNWidgets(2));

      // Clear session override so orientation-driven landscapeOnly applies cleanly
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FileExplorerScreen)),
      );
      container.read(dualPaneActiveProvider.notifier).clearOverride();
      await tester.pumpAndSettle();

      // Compact phone in landscape (667x375, >= 600px and < 900px) renders dual pane!
      tester.view.physicalSize = const Size(667, 375);
      await tester.pumpAndSettle();
      expect(find.byType(FileExplorerPaneView), findsNWidgets(2));
      expect(find.byType(CommanderActionBar), findsOneWidget);

      // Portrait tablet / foldable (640x800, >= 600px) defaults to single pane under
      // landscapeOnly, and exposes the toggle in the overflow menu to activate dual pane
      tester.view.physicalSize = const Size(640, 800);
      await tester.pumpAndSettle();
      expect(find.byType(FileExplorerPaneView), findsOneWidget);
      expect(find.byType(CommanderActionBar), findsNothing);

      await tester.tap(find.byKey(const ValueKey('explorer_overflow_menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enable dual pane (Commander)'));
      await tester.pumpAndSettle();
      expect(find.byType(FileExplorerPaneView), findsNWidgets(2));
      expect(find.byType(CommanderActionBar), findsOneWidget);

      // Narrow portrait phone (390x740, < 600px) safely falls back to single pane
      // (even with sessionOverride active or Yes mode) and hides the Commander toggle!
      container.read(settingsProvider.notifier).state =
          const AppSettings(dualPaneMode: DualPaneMode.always);
      tester.view.physicalSize = const Size(390, 740);
      await tester.pumpAndSettle();
      expect(find.byType(FileExplorerPaneView), findsOneWidget);
      expect(find.byType(CommanderActionBar), findsNothing);
      expect(find.byIcon(Icons.view_sidebar_outlined), findsNothing);
      expect(find.byIcon(Icons.splitscreen), findsNothing);
      await tester.tap(find.byKey(const ValueKey('explorer_overflow_menu')));
      await tester.pumpAndSettle();
      expect(find.text('Enable dual pane (Commander)'), findsNothing);
      expect(tester.takeException(), isNull);

      // Standalone CommanderActionBar at < 680 renders very-compact IconButtons with tooltips
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            fileExplorerProvider.overrideWith(
              () => _SpyPaneNotifier(
                const FileExplorerState(
                  currentRemote: 'GoogleDrive',
                  currentPath: 'Projects',
                  items: [item1],
                ),
              ),
            ),
            secondaryFileExplorerProvider.overrideWith(
              () => _SpyPaneNotifier(
                const FileExplorerState(
                  currentRemote: 'OneDrive',
                  currentPath: 'Archives',
                  items: [folder1],
                ),
              ),
            ),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              body: SizedBox(
                width: 600,
                child: CommanderActionBar(
                  leftProvider: fileExplorerProvider,
                  rightProvider: secondaryFileExplorerProvider,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Copy ->'), findsOneWidget);
      expect(find.byTooltip('Move ->'), findsOneWidget);
      expect(find.byTooltip('<- Move'), findsOneWidget);
      expect(find.byTooltip('<- Copy'), findsOneWidget);
    });

    testWidgets(
        'CommanderActionBar covers Move right, Copy/Move left, Swap, Refresh, and missing remote guards',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final fakeRclone = _FakeDualPaneRclone();
      final leftNotifier = _SpyPaneNotifier(
        const FileExplorerState(
          currentRemote: 'GoogleDrive',
          currentPath: 'Work',
          items: [item1],
          selectedPaths: {'photo.jpg'},
        ),
      );
      final rightNotifier = _SpyPaneNotifier(
        const FileExplorerState(
          currentRemote: 'OneDrive',
          currentPath: 'Archives',
          items: [item2],
        ),
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsNotifierMock(
                const CloudAccountsState(
                  remotes: [remoteDrive, remoteOneDrive],
                ),
              ),
            ),
            fileExplorerProvider.overrideWith(() => leftNotifier),
            secondaryFileExplorerProvider.overrideWith(() => rightNotifier),
          ],
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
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

      Future<void> tapBar(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      // 1. Move right (uses left selectedPaths) -> dispatches transfer, leaves clipboard empty, avoids premature start-time refresh
      await tapBar(find.text(l10n.moveRightWithCount(1)));
      expect(fakeRclone.transfers.last['isMove'], isTrue);
      expect(fakeRclone.transfers.last['dstRemote'], 'OneDrive');
      expect(fakeRclone.transfers.last['dstPath'], 'Archives/photo.jpg');
      expect(container.read(clipboardProvider).hasItem, isFalse);
      expect(rightNotifier.refreshCalls, 0);

      // Clear previous SnackBar
      await tester.pump(const Duration(seconds: 3));

      // 2. Copy left (uses right displayItems) -> avoids premature start-time refresh
      await tapBar(find.text(l10n.copyLeft));
      expect(fakeRclone.transfers.last['srcRemote'], 'OneDrive');
      expect(fakeRclone.transfers.last['dstRemote'], 'GoogleDrive');
      expect(fakeRclone.transfers.last['dstPath'], 'Work/doc.pdf');
      expect(fakeRclone.transfers.last['isMove'], isFalse);
      expect(leftNotifier.refreshCalls, 0);

      await tester.pump(const Duration(seconds: 3));

      // 3. Move left
      await tapBar(find.text(l10n.moveLeft));
      expect(fakeRclone.transfers.last['isMove'], isTrue);
      expect(fakeRclone.transfers.last['dstRemote'], 'GoogleDrive');

      // Clear previous SnackBar before tapping bottom CommanderActionBar buttons
      ScaffoldMessenger.of(
        tester.element(find.byType(CommanderActionBar)),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      // 4. Refresh both panes icon button
      await tapBar(find.byTooltip(l10n.refreshBothPanesTooltip));
      expect(leftNotifier.refreshCalls, 1);
      expect(rightNotifier.refreshCalls, 1);

      // 5. Swap panes icon button swaps remotes & paths
      await tapBar(find.byTooltip(l10n.swapPanesTooltip));
      expect(leftNotifier.state.currentRemote, 'OneDrive');
      expect(leftNotifier.state.currentPath, 'Archives');
      expect(rightNotifier.state.currentRemote, 'GoogleDrive');
      expect(rightNotifier.state.currentPath, 'Work');

      // 6. Empty folder guard on CommanderActionBar
      ScaffoldMessenger.of(
        tester.element(find.byType(CommanderActionBar)),
      ).clearSnackBars();
      leftNotifier.state = const FileExplorerState(currentRemote: 'OneDrive');
      await tester.pumpAndSettle();
      await tapBar(find.text(l10n.copyRight));
      expect(find.text(l10n.noFilesToTransfer), findsOneWidget);

      // 7. Missing source / destination remote guards on standalone CommanderActionBar
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            fileExplorerProvider.overrideWith(
              () => _SpyPaneNotifier(const FileExplorerState()),
            ),
            secondaryFileExplorerProvider.overrideWith(
              () => _SpyPaneNotifier(
                const FileExplorerState(currentRemote: 'OneDrive'),
              ),
            ),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              body: CommanderActionBar(
                leftProvider: fileExplorerProvider,
                rightProvider: secondaryFileExplorerProvider,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.copyRight));
      await tester.pumpAndSettle();
      expect(find.text(l10n.selectCloudFirstLeft), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            fileExplorerProvider.overrideWith(
              () => _SpyPaneNotifier(
                const FileExplorerState(
                  currentRemote: 'GoogleDrive',
                  items: [item1],
                ),
              ),
            ),
            secondaryFileExplorerProvider.overrideWith(
              () => _SpyPaneNotifier(const FileExplorerState()),
            ),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              body: CommanderActionBar(
                leftProvider: fileExplorerProvider,
                rightProvider: secondaryFileExplorerProvider,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.copyRight));
      await tester.pumpAndSettle();
      expect(find.text(l10n.selectDestinationCloudRight), findsOneWidget);
    });

    testWidgets(
        'Drag-and-drop handles pane drop, folder DragTarget drop, and same-directory rejection guard',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final fakeRclone = _FakeDualPaneRclone();
      final leftNotifier = _SpyPaneNotifier(
        const FileExplorerState(
          currentRemote: 'GoogleDrive',
          currentPath: 'SameDir',
          items: [item1],
        ),
      );
      final rightNotifier = _SpyPaneNotifier(
        const FileExplorerState(
          currentRemote: 'OneDrive',
          currentPath: 'DestinationFolder',
          items: [folder1],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(fakeRclone),
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsNotifierMock(
                const CloudAccountsState(
                  remotes: [remoteDrive, remoteOneDrive],
                ),
              ),
            ),
            fileExplorerProvider.overrideWith(() => leftNotifier),
            secondaryFileExplorerProvider.overrideWith(() => rightNotifier),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: FileExplorerScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(FileExplorerScreen)),
      )!;

      final draggableFinder = find.byWidgetPredicate(
        (w) => w is Draggable<PaneDragData>,
      );

      // 1. Drop onto folder item ('Backup') in right pane -> dstPath becomes Backup/photo.jpg!
      final backupTarget = find.ancestor(
        of: find.text('Backup'),
        matching: find.byWidgetPredicate((w) => w is DragTarget<PaneDragData>),
      ).first;
      final g1 = await tester.startGesture(
        tester.getCenter(draggableFinder.first),
        kind: PointerDeviceKind.mouse,
      );
      await g1.moveTo(tester.getCenter(backupTarget));
      await tester.pump();
      await g1.up();
      await tester.pumpAndSettle();

      expect(fakeRclone.transfers, hasLength(1));
      expect(fakeRclone.transfers.single['srcRemote'], 'GoogleDrive');
      expect(fakeRclone.transfers.single['dstRemote'], 'OneDrive');
      expect(fakeRclone.transfers.single['dstPath'], 'Backup/photo.jpg');

      await tester.pump(const Duration(seconds: 3));

      // 2. Dropping onto same remote + same folder shows filesAlreadyInDirectory without dispatching transfer
      rightNotifier.state = const FileExplorerState(
        currentRemote: 'GoogleDrive',
        currentPath: 'SameDir',
      );
      await tester.pumpAndSettle();

      final rightPaneTarget = find.byWidgetPredicate(
        (w) => w is DragTarget<PaneDragData>,
      ).last;
      final g2 = await tester.startGesture(
        tester.getCenter(draggableFinder.first),
        kind: PointerDeviceKind.mouse,
      );
      await g2.moveTo(tester.getCenter(rightPaneTarget));
      await tester.pump();
      await g2.up();
      await tester.pumpAndSettle();

      expect(fakeRclone.transfers, hasLength(1));
      expect(find.text(l10n.filesAlreadyInDirectory), findsOneWidget);
    });
  });
}
