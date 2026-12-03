import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/sync_provider.dart';
import 'package:unifycloud/src/router/app_router.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';
import 'package:unifycloud/src/ui/screens/add_cloud_screen.dart';
import 'package:unifycloud/src/ui/screens/file_explorer_screen.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/screens/settings_screen.dart';
import 'package:unifycloud/src/ui/screens/sync_rules_screen.dart';
import 'package:unifycloud/src/ui/widgets/transfer_panel.dart';

class _FakeRcloneService extends Fake implements RcloneService {
  @override
  Future<String> exportConfigInMemory() async => '';

  @override
  Future<List<String>> loadConfigInMemory(String configContent) async => const [];

  @override
  Future<List<CloudRemote>> listRemotes() async => const [
        CloudRemote(name: 'MyDrive', type: 'drive'),
      ];

  @override
  Future<StorageQuota?> getRemoteAbout(String remote) async => null;

  @override
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) async =>
      const [];

  @override
  Future<List<TransferJob>> getAllTransfers() async => const [
        TransferJob(
          id: 't1',
          srcRemote: 'MyDrive',
          srcPath: 'a.bin',
          dstRemote: '',
          dstPath: '/tmp/a.bin',
          status: TransferStatus.running,
          percentage: 50,
          speed: 1024,
        ),
      ];
}

class _FakeSecureConfigService extends Fake implements SecureConfigService {
  @override
  Future<String?> loadEncryptedConfig() async => null;

  @override
  Future<void> saveEncryptedConfig(String configContent) async {}
}

class _FakeSettingsStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _data = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _data[key];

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
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _data.remove(key);
  }
}

void main() {
  Widget buildRouterTestApp() {
    final fakeRclone = _FakeRcloneService();
    return ProviderScope(
      overrides: [
        rcloneServiceProvider.overrideWithValue(fakeRclone),
        secureConfigServiceProvider.overrideWithValue(_FakeSecureConfigService()),
        settingsStorageProvider.overrideWithValue(_FakeSettingsStorage()),
        settingsProvider.overrideWith(
          () => SettingsNotifier(const AppSettings()),
        ),
        syncProvider.overrideWith(SyncNotifier.new),
      ],
      child: MaterialApp.router(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        routerConfig: appRouter,
      ),
    );
  }

  group('AppRouter & MainScaffold Responsive Navigation Tests', () {
    testWidgets('navigates across Home, Explorer, Sync, and Settings on mobile NavigationBar (<= 768px)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      appRouter.go('/');
      await tester.pumpWidget(buildRouterTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Starts at HomeScreen with bottom NavigationBar and TransferFloatingBar
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(TransferFloatingBar), findsOneWidget);

      // Navigate to Explorer via NavigationBar
      await tester.tap(find.text('Explorer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(FileExplorerScreen), findsOneWidget);

      // Navigate to Sync via NavigationBar
      await tester.tap(find.text('Sync'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SyncRulesScreen), findsOneWidget);

      // Return to Home
      await tester.tap(find.text('Home'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(HomeScreen), findsOneWidget);

      // Push top-level /settings route above shell
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(NavigationBar).hitTestable(), findsNothing);

      // Pop back to Home
      appRouter.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);

      // Connect New Cloud opens AddCloudScreen full-screen above NavigationBar
      await tester.tap(find.text('Connect New Cloud'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AddCloudScreen), findsOneWidget);
      expect(find.byType(NavigationBar).hitTestable(), findsNothing);

      // X button closes AddCloudScreen back to HomeScreen
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);

      // Dispose active explorer / transfer timers cleanly
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('uses NavigationRail (compact and extended) on tablet/desktop (> 768px and > 1000px)',
        (tester) async {
      // 900px: NavigationRail non-extended
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      appRouter.go('/');
      await tester.pumpWidget(buildRouterTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).extended, isFalse);
      expect(find.byType(TransferFloatingBar), findsOneWidget);

      // 1100px: NavigationRail extended
      await tester.binding.setSurfaceSize(const Size(1100, 700));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final railFinder = find.byType(NavigationRail);
      expect(tester.widget<NavigationRail>(railFinder).extended, isTrue);

      final searchIconInRail = find.descendant(
        of: railFinder,
        matching: find.byIcon(Icons.search_rounded),
      );
      final expandedIconX = tester.getCenter(searchIconInRail).dx;

      // Collapse button compresses sidebar smoothly to icons-only with icons pinned
      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100)); // mid-animation
      await tester.pump(const Duration(milliseconds: 250)); // settled
      expect(tester.widget<NavigationRail>(railFinder).extended, isFalse);
      expect(searchIconInRail, findsOneWidget);
      expect(
        tester.getCenter(searchIconInRail).dx,
        moreOrLessEquals(expandedIconX, epsilon: 0.5),
      );
      expect(
        find.descendant(of: railFinder, matching: find.text('Global search')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: railFinder,
          matching: find.byIcon(Icons.add_circle_outline_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: railFinder, matching: find.byIcon(Icons.settings_outlined)),
        findsOneWidget,
      );

      // Expand button restores extended sidebar with shortcut labels and bottom collapse hint
      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100)); // mid-animation
      await tester.pump(const Duration(milliseconds: 250)); // settled
      expect(tester.widget<NavigationRail>(railFinder).extended, isTrue);
      expect(
        tester.getCenter(searchIconInRail).dx,
        moreOrLessEquals(expandedIconX, epsilon: 0.5),
      );
      expect(find.text('Global search'), findsOneWidget);
      expect(find.text('Add Cloud'), findsOneWidget);
      expect(find.text('Dual-Pane Commander Mode'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Collapse sidebar'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.text('Collapse sidebar')).dy,
        greaterThan(600),
      );

      // Commander Mode toggle switches dual-pane state on/off
      expect(find.byIcon(Icons.splitscreen), findsOneWidget);
      await tester.tap(find.text('Dual-Pane Commander Mode'));
      await tester.pump();
      expect(find.byIcon(Icons.view_sidebar_outlined), findsOneWidget);
      await tester.tap(find.text('Dual-Pane Commander Mode'));
      await tester.pump();
      expect(find.byIcon(Icons.splitscreen), findsOneWidget);

      // Disabling sidebar shortcuts in settings hides them while keeping collapse button
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationRail)),
      );
      await container
          .read(settingsProvider.notifier)
          .setShowSidebarShortcuts(false);
      await tester.pump();
      expect(
        find.descendant(of: railFinder, matching: find.text('Global search')),
        findsNothing,
      );
      expect(
        find.descendant(of: railFinder, matching: find.text('Add Cloud')),
        findsNothing,
      );
      expect(find.text('Collapse sidebar'), findsOneWidget);
      await container
          .read(settingsProvider.notifier)
          .setShowSidebarShortcuts(true);
      await tester.pump();

      // Switch tab via NavigationRail
      await tester.tap(find.byIcon(Icons.sync_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SyncRulesScreen), findsOneWidget);
      expect(
        tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
        equals(2),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
