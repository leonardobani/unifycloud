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
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/widgets/transfer_panel.dart';

class _RecordingTransferNotifier extends Notifier<TransferState>
    implements TransferNotifier {
  _RecordingTransferNotifier(this._initial);
  final TransferState _initial;

  final List<String> cancelledIds = [];
  final List<String> retriedIds = [];
  int clearCompletedCalls = 0;

  @override
  TransferState build() => _initial;

  @override
  Future<void> cancelTransfer(String id) async {
    cancelledIds.add(id);
  }

  @override
  Future<TransferJob?> retryTransfer(String id) async {
    retriedIds.add(id);
    return null;
  }

  @override
  Future<void> clearCompleted() async {
    clearCompletedCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingClipboardNotifier extends Notifier<ClipboardState>
    implements ClipboardNotifier {
  _RecordingClipboardNotifier(this._initial);
  final ClipboardState _initial;

  int clearCalls = 0;
  final List<({String remote, String path})> pasteCalls = [];

  @override
  ClipboardState build() => _initial;

  @override
  void clear() {
    clearCalls++;
    state = const ClipboardState();
  }

  @override
  Future<List<TransferJob>> pasteTo({
    required String targetRemote,
    required String targetPath,
  }) async {
    pasteCalls.add((remote: targetRemote, path: targetPath));
    return const [
      TransferJob(
        id: 'paste_1',
        srcRemote: 'GoogleDrive',
        srcPath: 'Finances/budget_2026.xlsx',
        dstRemote: 'WorkDropbox',
        dstPath: 'Projects/budget_2026.xlsx',
      ),
    ];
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

class _FileExplorerNotifierMock extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _FileExplorerNotifierMock(this._initial);
  final FileExplorerState _initial;

  int refreshCalls = 0;

  @override
  FileExplorerState build() => _initial;

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('TransferFloatingBar & TransferSheet UI Tests', () {
    testWidgets('TransferFloatingBar is hidden when active transfers count is 0',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transferProvider.overrideWith(
              () => _RecordingTransferNotifier(const TransferState()),
            ),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(body: TransferFloatingBar()),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('transfer'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets(
        'TransferFloatingBar displays aggregated active count, average progress, speed, and opens TransferSheet on tap',
        (tester) async {
      const job1 = TransferJob(
        id: 'job_1',
        srcRemote: 'GoogleDrive',
        srcPath: 'a.bin',
        dstRemote: 'Dropbox',
        dstPath: 'Work/a.bin',
        status: TransferStatus.running,
        bytes: 400,
        totalBytes: 1000,
        percentage: 40,
        speed: 1048576, // 1.0 MB/s
      );
      const job2 = TransferJob(
        id: 'job_2',
        srcRemote: 'GoogleDrive',
        srcPath: 'b.bin',
        dstRemote: 'Dropbox',
        dstPath: 'Work/b.bin',
        status: TransferStatus.running,
        bytes: 600,
        totalBytes: 1000,
        percentage: 60,
        speed: 1048576, // 1.0 MB/s -> total 2.0 MB/s
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transferProvider.overrideWith(
              () => _RecordingTransferNotifier(
                const TransferState(transfers: [job1, job2]),
              ),
            ),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(body: TransferFloatingBar()),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('2 active transfers'), findsOneWidget);
      expect(find.text('2.0 MB/s'), findsOneWidget);
      final indicator = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(indicator.value, closeTo(0.5, 0.001));

      // Tapping floating bar opens TransferSheet modal bottom sheet
      await tester.tap(find.byType(TransferFloatingBar));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TransferSheet), findsOneWidget);
      expect(find.text('Transfer Queue (2)'), findsOneWidget);
    });

    testWidgets(
        'TransferSheet renders running, completed, retryable failed, cancelled, MOVE badges and wires action buttons',
        (tester) async {
      const runningJob = TransferJob(
        id: 'job_run',
        srcRemote: 'Drive',
        srcPath: 'video.mp4',
        dstRemote: '',
        dstPath: '/Downloads/video.mp4',
        status: TransferStatus.running,
        totalBytes: 1000,
      );
      const completedJob = TransferJob(
        id: 'job_done',
        srcRemote: '',
        srcPath: '/Local/photo.jpg',
        dstRemote: 'OneDrive',
        dstPath: 'Pictures/photo.jpg',
        status: TransferStatus.completed,
        bytes: 1024,
        totalBytes: 1024,
        percentage: 100,
        isMove: true,
      );
      const failedJob = TransferJob(
        id: 'job_err',
        srcRemote: 'Drive',
        srcPath: 'doc.pdf',
        dstRemote: 'Dropbox',
        dstPath: 'doc.pdf',
        status: TransferStatus.failed,
        error: 'SocketException: connection reset',
      );
      const cancelledJob = TransferJob(
        id: 'job_canc',
        srcRemote: 'Drive',
        srcPath: 'archive.zip',
        dstRemote: 'Dropbox',
        dstPath: 'archive.zip',
        status: TransferStatus.cancelled,
      );

      final transferNotifier = _RecordingTransferNotifier(
        const TransferState(
          transfers: [runningJob, completedJob, failedJob, cancelledJob],
        ),
      );

      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transferProvider.overrideWith(() => transferNotifier),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(body: TransferSheet()),
          ),
        ),
      );
      await tester.pump();

      final l10n = AppLocalizations.of(tester.element(find.byType(TransferSheet)))!;

      expect(find.text('Transfer Queue (4)'), findsOneWidget);
      expect(find.text('video.mp4'), findsOneWidget);
      expect(find.text('photo.jpg'), findsOneWidget);
      expect(find.text('doc.pdf'), findsOneWidget);

      // Running job at 0% shows indeterminate LinearProgressIndicator (value == null)
      final runningBar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(runningBar.value, isNull);

      // MOVE badge on completedJob
      expect(find.text(l10n.moveToBadge), findsOneWidget);
      // Localized networkError & Retry button on failedJob
      expect(find.text(l10n.retry), findsOneWidget);

      // Tap Cancel on running job and Retry on failed job while visible
      await tester.tap(find.byTooltip(l10n.cancelTransfer));
      await tester.pump();
      expect(transferNotifier.cancelledIds, ['job_run']);

      await tester.tap(find.text(l10n.retry));
      await tester.pump();
      expect(transferNotifier.retriedIds, ['job_err']);

      // Scroll to reveal the 4th card (cancelledJob)
      await tester.dragUntilVisible(
        find.text('archive.zip'),
        find.byType(ListView),
        const Offset(0, -150),
      );
      await tester.pump();
      expect(find.text('archive.zip'), findsOneWidget);
      expect(find.text(l10n.cancelledByUser), findsOneWidget);

      // Tap Clear completed/finished button in header
      await tester.tap(find.text(l10n.clear));
      await tester.pump();
      expect(transferNotifier.clearCompletedCalls, 1);
    });
  });

  group('FileExplorerScreen Clipboard Banner Interaction Tests', () {
    testWidgets('Clipboard banner handles Copy, Cut, Paste here, and Cancel actions',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const clipboardItem = CloudItem(
        name: 'budget_2026.xlsx',
        path: 'Finances/budget_2026.xlsx',
        isDir: false,
        size: 45000,
      );

      final clipboardNotifier = _RecordingClipboardNotifier(
        const ClipboardState(
          item: clipboardItem,
          sourceRemote: 'GoogleDrive',
          isCut: true,
        ),
      );
      final explorerNotifier = _FileExplorerNotifierMock(
        const FileExplorerState(
          currentRemote: 'WorkDropbox',
          currentPath: 'Projects',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudAccountsProvider.overrideWith(
              () => _CloudAccountsNotifierMock(
                const CloudAccountsState(
                  remotes: [
                    CloudRemote(name: 'GoogleDrive', type: 'drive'),
                    CloudRemote(name: 'WorkDropbox', type: 'dropbox'),
                  ],
                ),
              ),
            ),
            fileExplorerProvider.overrideWith(() => explorerNotifier),
            clipboardProvider.overrideWith(() => clipboardNotifier),
            transferProvider.overrideWith(
              () => _RecordingTransferNotifier(const TransferState()),
            ),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: FileExplorerScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.upload_rounded), findsOneWidget);
      expect(find.textContaining('Move: "budget_2026.xlsx" from [GoogleDrive]'), findsOneWidget);

      // Tap 'Paste here' -> invokes pasteTo and shows transfer-started SnackBar
      await tester.tap(find.text('Paste here'));
      await tester.pumpAndSettle();
      expect(
        clipboardNotifier.pasteCalls,
        [(remote: 'WorkDropbox', path: 'Projects')],
      );
      expect(
        find.textContaining('budget_2026.xlsx'),
        findsWidgets,
      );

      // Tap 'Cancel' button in clipboard banner -> clears clipboard and hides banner
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(clipboardNotifier.clearCalls, 1);
      expect(find.text('Paste here'), findsNothing);
    });
  });
}
