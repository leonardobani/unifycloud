import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/src/providers/file_explorer_provider.dart';
import 'package:unifycloud/src/ui/widgets/breadcrumbs_bar.dart';

class _SpyFileExplorerNotifier extends Notifier<FileExplorerState>
    implements FileExplorerNotifier {
  _SpyFileExplorerNotifier(this._initial);
  final FileExplorerState _initial;
  final List<String> navigateToCalls = [];

  @override
  FileExplorerState build() => _initial;

  @override
  Future<void> navigateTo(String path) async {
    navigateToCalls.add(path);
    state = state.copyWith(currentPath: path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('BreadcrumbsBar Widget Tests', () {
    testWidgets('Renders only Home root chip when no remote is open',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fileExplorerProvider.overrideWith(
              () => _SpyFileExplorerNotifier(const FileExplorerState()),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: BreadcrumbsBar()),
          ),
        ),
      );

      expect(find.byType(ListView), findsOneWidget);
      expect(find.byIcon(Icons.home_outlined), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
    });

    testWidgets(
        'Tapping Home navigates to root route, tapping parent calls navigateTo, tapping current tail is a no-op',
        (tester) async {
      final spy = _SpyFileExplorerNotifier(
        const FileExplorerState(
          currentRemote: 'GoogleDrive',
          currentPath: 'Projects/2026/Design',
        ),
      );

      final router = GoRouter(
        initialLocation: '/explorer',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('HomeDestination')),
          ),
          GoRoute(
            path: '/explorer',
            builder: (_, _) => const Scaffold(body: BreadcrumbsBar()),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fileExplorerProvider.overrideWith(() => spy),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.chevron_right), findsNWidgets(4));

      // Tapping tail segment ('Design', isLast == true) must be a no-op
      await tester.tap(find.text('Design'));
      await tester.pumpAndSettle();
      expect(spy.navigateToCalls, isEmpty);

      // Tapping ancestor segment ('Projects') calls navigateTo('Projects')
      await tester.tap(find.text('Projects'));
      await tester.pumpAndSettle();
      expect(spy.navigateToCalls, ['Projects']);

      // Tapping Home navigates via GoRouter to '/'
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(find.text('HomeDestination'), findsOneWidget);
    });

    testWidgets('Supports custom secondary provider without touching primary pane',
        (tester) async {
      final primarySpy = _SpyFileExplorerNotifier(
        const FileExplorerState(
          currentRemote: 'PrimaryDrive',
          currentPath: 'LeftA/LeftB',
        ),
      );
      final secondarySpy = _SpyFileExplorerNotifier(
        const FileExplorerState(
          currentRemote: 'SecondaryBox',
          currentPath: 'RightA/RightB',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fileExplorerProvider.overrideWith(() => primarySpy),
            secondaryFileExplorerProvider.overrideWith(() => secondarySpy),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: BreadcrumbsBar(provider: secondaryFileExplorerProvider),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SecondaryBox'), findsOneWidget);
      expect(find.text('RightA'), findsOneWidget);
      expect(find.text('PrimaryDrive'), findsNothing);

      await tester.tap(find.text('RightA'));
      await tester.pumpAndSettle();
      expect(secondarySpy.navigateToCalls, ['RightA']);
      expect(primarySpy.navigateToCalls, isEmpty);
    });
  });
}
