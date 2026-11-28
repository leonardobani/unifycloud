import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/widgets/file_context_menu.dart';
import 'package:unifycloud/src/ui/widgets/share_link_dialog.dart';

class _MockShareRcloneService extends Fake implements RcloneService {
  String? mockLinkToReturn;
  Exception? errorToThrow;
  String? lastRemote;
  String? lastFilePath;

  @override
  Future<String> createPublicLink({
    required String remote,
    required String filePath,
    bool unlink = false,
  }) async {
    lastRemote = remote;
    lastFilePath = filePath;
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    return mockLinkToReturn ?? 'https://drive.google.com/file/d/test12345/view';
  }
}

class _FakeFileExplorerNotifier extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _FakeFileExplorerNotifier(this._initial);
  final FileExplorerState _initial;

  @override
  FileExplorerState build() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCloudAccountsNotifier extends Notifier<CloudAccountsState>
    implements CloudAccountsNotifier {
  _FakeCloudAccountsNotifier(this._initial);
  final CloudAccountsState _initial;

  @override
  CloudAccountsState build() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('ShareLinkDialog Widget Tests', () {
    const testFile = CloudItem(
      path: 'documents/presentation.pdf',
      name: 'presentation.pdf',
      size: 2048,
      isDir: false,
    );

    const testFolder = CloudItem(
      path: 'shared_photos',
      name: 'shared_photos',
      size: 0,
      isDir: true,
    );

    testWidgets('renders file & folder variants and inline copy keeps dialog open',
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

      await tester.pumpWidget(
        const MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: ShareLinkDialog(
              item: testFile,
              link: 'https://drive.google.com/file/d/abc123xyz',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Shareable Link'), findsOneWidget);
      expect(find.text('presentation.pdf'), findsOneWidget);
      expect(
        find.text('Anyone with this link will be able to access this file:'),
        findsOneWidget,
      );
      expect(
        find.text('https://drive.google.com/file/d/abc123xyz'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.insert_drive_file_rounded), findsOneWidget);

      // Tapping inline suffix copy IconButton copies link & keeps dialog open
      await tester.tap(find.byTooltip('Copy Link'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareLinkDialog), findsOneWidget);
      final copyCall =
          clipboardCalls.lastWhere((c) => c.method == 'Clipboard.setData');
      expect(
        (copyCall.arguments as Map)['text'],
        'https://drive.google.com/file/d/abc123xyz',
      );
      expect(find.text('Link copied to clipboard!'), findsOneWidget);

      // Folder variant renders folder icon & copy
      await tester.pumpWidget(
        const MaterialApp(
          key: ValueKey('folder_variant'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: ShareLinkDialog(
              item: testFolder,
              link: 'https://onedrive.live.com/?id=folder123',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('shared_photos'), findsOneWidget);
      expect(
        find.text('Anyone with this link will be able to access this folder:'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.folder_rounded), findsOneWidget);
    });

    testWidgets(
        'Copy Link button copies & closes dialog, Close leaves clipboard untouched, and Open handles invalid URLs',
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

      Future<void> openWithLink(String link) async {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => ShareLinkDialog.show(
                    context,
                    item: testFile,
                    link: link,
                  ),
                  child: const Text('Open Dialog'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Dialog'));
        await tester.pumpAndSettle();
      }

      // 1. Copy Link copies and pops dialog
      await openWithLink('https://dropbox.com/s/sample_link');
      await tester.tap(find.widgetWithText(FilledButton, 'Copy Link'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareLinkDialog), findsNothing);
      expect(
        (clipboardCalls.lastWhere((c) => c.method == 'Clipboard.setData').arguments
            as Map)['text'],
        'https://dropbox.com/s/sample_link',
      );
      expect(find.text('Link copied to clipboard!'), findsOneWidget);

      // 2. Close pops without modifying clipboard
      clipboardCalls.clear();
      await openWithLink('https://dropbox.com/s/sample_link');
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareLinkDialog), findsNothing);
      expect(clipboardCalls.any((c) => c.method == 'Clipboard.setData'), isFalse);

      // 3. Open with disallowed scheme shows invalidUrlOrBrowser SnackBar safely
      await openWithLink('ftp://unsupported.example/file');
      final l10n =
          AppLocalizations.of(tester.element(find.byType(ShareLinkDialog)))!;
      await tester.tap(find.widgetWithText(OutlinedButton, l10n.open));
      await tester.pumpAndSettle();
      expect(find.text(l10n.invalidUrlOrBrowser), findsOneWidget);

      // 4. Open with malformed URI triggers catch -> errorOpenBrowserGeneric SnackBar
      await openWithLink('http://[::1');
      await tester.tap(find.widgetWithText(OutlinedButton, l10n.open));
      await tester.pumpAndSettle();
      expect(find.textContaining('FormatException'), findsOneWidget);
    });
  });

  group('FileContextMenu & Explorer 3-Dots Share Link Tests', () {
    const testFile = CloudItem(
      path: 'contracts/document.pdf',
      name: 'document.pdf',
      size: 4096,
      isDir: false,
    );

    testWidgets(
        'Context menu share link handles success, unsupported provider, empty link, and generic error',
        (tester) async {
      final mockRclone = _MockShareRcloneService();
      const explorerState = FileExplorerState(
        currentRemote: 'gdrive_work',
        currentPath: 'contracts',
        items: [testFile],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(mockRclone),
            fileExplorerProvider
                .overrideWith(() => _FakeFileExplorerNotifier(explorerState)),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              body: FileContextMenuRegion(
                item: testFile,
                child: Text('Right click target'),
              ),
            ),
          ),
        ),
      );

      final l10n = AppLocalizations.of(
        tester.element(find.text('Right click target')),
      )!;

      // 1. Success opens ShareLinkDialog with full resolved path (avoid duplicating currentPath)
      mockRclone.mockLinkToReturn = 'https://drive.google.com/file/d/test-doc-123';
      await tester.tap(find.text('Right click target'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.createShareLink));
      await tester.pumpAndSettle();

      expect(mockRclone.lastRemote, 'gdrive_work');
      expect(mockRclone.lastFilePath, 'contracts/document.pdf');
      expect(find.byType(ShareLinkDialog), findsOneWidget);
      await tester.tap(find.text(l10n.close));
      await tester.pumpAndSettle();

      // 2. Empty/whitespace link shows noLinkReturnedByProvider SnackBar
      mockRclone.mockLinkToReturn = '   ';
      await tester.tap(find.text('Right click target'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.createShareLink));
      await tester.pumpAndSettle();
      expect(find.byType(ShareLinkDialog), findsNothing);
      expect(find.text(l10n.noLinkReturnedByProvider), findsOneWidget);

      // Clear active 2s SnackBar cleanly before triggering next SnackBar
      await tester.pump(const Duration(seconds: 3));

      // 3. Provider not supported error shows publicLinksNotSupported
      mockRclone.errorToThrow = Exception("local doesn't support public links");
      await tester.tap(find.text('Right click target'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.createShareLink));
      await tester.pumpAndSettle();
      expect(find.text(l10n.publicLinksNotSupported), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));

      // 4. Generic error shows errorCreatingShareLink
      mockRclone.errorToThrow = Exception('network reset');
      await tester.tap(find.text('Right click target'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.createShareLink));
      await tester.pumpAndSettle();
      expect(find.textContaining('network reset'), findsOneWidget);
    });

    testWidgets('3-dots menu in FileExplorerScreen creates and displays share link',
        (tester) async {
      final mockRclone = _MockShareRcloneService()
        ..mockLinkToReturn = 'https://onedrive.live.com/redir?resid=notes-file';

      const notes = CloudItem(
        path: 'notes.txt',
        name: 'notes.txt',
        size: 512,
        isDir: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rcloneServiceProvider.overrideWithValue(mockRclone),
            fileExplorerProvider.overrideWith(
              () => _FakeFileExplorerNotifier(
                const FileExplorerState(
                  currentRemote: 'my_onedrive',
                  items: [notes],
                ),
              ),
            ),
            cloudAccountsProvider.overrideWith(
              () => _FakeCloudAccountsNotifier(
                const CloudAccountsState(
                  remotes: [CloudRemote(name: 'my_onedrive', type: 'onedrive')],
                ),
              ),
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

      await tester.tap(find.byTooltip('Options for notes.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create shareable link'));
      await tester.pumpAndSettle();

      expect(mockRclone.lastRemote, 'my_onedrive');
      expect(mockRclone.lastFilePath, 'notes.txt');
      expect(find.byType(ShareLinkDialog), findsOneWidget);
      expect(
        find.text('https://onedrive.live.com/redir?resid=notes-file'),
        findsOneWidget,
      );
    });
  });
}
