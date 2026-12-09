import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/settings_models.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/services/app_lock_service.dart';
import 'package:unifycloud/src/services/desktop_autostart_service.dart';
import 'package:unifycloud/src/services/quick_guide_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';
import 'package:unifycloud/src/ui/screens/settings_screen.dart';
import 'package:unifycloud/src/ui/widgets/quick_guide_dialog.dart';

class _InMemoryStorage extends FlutterSecureStorage {
  _InMemoryStorage([Map<String, String>? initial]) {
    if (initial != null) {
      data.addAll(initial);
    }
  }

  final Map<String, String> data = {};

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
      data[key];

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
      data.remove(key);
    } else {
      data[key] = value;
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
    data.remove(key);
  }
}

class _FakeAutostartService extends DesktopAutostartService {
  @override
  bool get isSupported => false;
}

class _FakeRcloneService extends RcloneService {
  @override
  Future<List<CloudRemote>> listRemotes() async => const [];

  @override
  Future<StorageQuota?> getRemoteAbout(String remote) async => null;
}

class _FakeSecureConfigService extends SecureConfigService {
  _FakeSecureConfigService() : super(_InMemoryStorage());

  @override
  Future<String?> loadEncryptedConfig() async => null;
}

void main() {
  group('QuickGuideService persistence & upgrade detection', () {
    test('returns true on brand-new install and false after markSeen', () async {
      final storage = _InMemoryStorage();
      expect(
        await QuickGuideService.shouldShowOnStartup(
          storage,
          hasSavedConfig: false,
        ),
        isTrue,
      );

      await QuickGuideService.markSeen(storage);
      expect(
        storage.data[QuickGuideService.quickGuideSeenStorageKey],
        'true',
      );
      expect(
        await QuickGuideService.shouldShowOnStartup(
          storage,
          hasSavedConfig: false,
        ),
        isFalse,
      );
    });

    test('returns false and marks seen for upgrading users with existing settings or cloud config', () async {
      final storageWithSettings = _InMemoryStorage({
        SettingsNotifier.settingsStorageKey: '{"theme_mode":"dark"}',
      });
      expect(
        await QuickGuideService.shouldShowOnStartup(
          storageWithSettings,
          hasSavedConfig: false,
        ),
        isFalse,
      );
      expect(
        storageWithSettings.data[QuickGuideService.quickGuideSeenStorageKey],
        'true',
      );

      final storageWithClouds = _InMemoryStorage();
      expect(
        await QuickGuideService.shouldShowOnStartup(
          storageWithClouds,
          hasSavedConfig: true,
        ),
        isFalse,
      );
      expect(
        storageWithClouds.data[QuickGuideService.quickGuideSeenStorageKey],
        'true',
      );
    });
  });

  group('QuickGuideDialog interactive setup & Settings replay', () {
    Widget buildTestHost({
      required ProviderContainer container,
      required Widget child,
    }) {
      return UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            final settings = ref.watch(settingsProvider);
            return MaterialApp(
              locale: settings.locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              themeMode: settings.themeMode,
              home: child,
            );
          },
        ),
      );
    }

    ProviderContainer createContainer(_InMemoryStorage storage) {
      return ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider
              .overrideWithValue(_FakeAutostartService()),
          rcloneServiceProvider.overrideWithValue(_FakeRcloneService()),
          secureConfigServiceProvider
              .overrideWithValue(_FakeSecureConfigService()),
          settingsProvider.overrideWith(
            () => SettingsNotifier(const AppSettings()),
          ),
          appLockServiceProvider.overrideWithValue(
            AppLockService(storage: storage),
          ),
        ],
      );
    }

    testWidgets(
      'walks through all 4 interactive pages, updates settings live, and returns connectCloud',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = _InMemoryStorage();
        final container = createContainer(storage);
        addTearDown(container.dispose);

        QuickGuideAction? result;
        await tester.pumpWidget(
          buildTestHost(
            container: container,
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      result = await QuickGuideDialog.show(
                        context,
                        showConnectCloudAction: true,
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // Page 1: Welcome & live language switch
        expect(find.text('Welcome to UnifyCloud'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('quick_guide_language_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Italiano').last);
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).language, 'it');
        expect(find.text('Benvenuto in UnifyCloud'), findsOneWidget);

        // Switch back to English for remaining assertions
        await tester.tap(
          find.byKey(const ValueKey('quick_guide_language_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('English').last);
        await tester.pumpAndSettle();

        // Page 2: Appearance (ThemeMode + renamed presets)
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Choose Your Look'), findsOneWidget);
        expect(find.text('UnifyCloud'), findsOneWidget);
        expect(find.text('Cosmic'), findsOneWidget);
        expect(find.text('Follow Device'), findsOneWidget);
        expect(find.text('Classic Blue'), findsOneWidget);

        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).themeMode, ThemeMode.dark);

        await tester.tap(
          find.byKey(const ValueKey('quick_guide_theme_preset_cosmic')),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).themePreset,
          AppThemePreset.cosmic,
        );

        // Page 3: Workspace (Dual-Pane, Hidden Files, Long-Press Action)
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Tailor Your Workspace'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('quick_guide_dual_pane_switch')),
        );
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).dualPaneEnabled, isFalse);

        await tester.tap(
          find.byKey(const ValueKey('quick_guide_hidden_files_switch')),
        );
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).showHiddenFiles, isTrue);

        // Page 4: Vaults, Sync & Privacy -> Connect a Cloud CTA
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Vaults, Sync & Privacy'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('quick_guide_connect_cloud_button')),
        );
        await tester.pumpAndSettle();
        expect(result, QuickGuideAction.connectCloud);
      },
    );

    testWidgets(
      'Skip closes cleanly and renders without overflow on portrait and landscape mobile',
      (tester) async {
        final storage = _InMemoryStorage();
        final container = createContainer(storage);
        addTearDown(container.dispose);

        for (final size in const [Size(360, 640), Size(640, 360)]) {
          await tester.binding.setSurfaceSize(size);
          QuickGuideAction? result;

          await tester.pumpWidget(
            buildTestHost(
              container: container,
              child: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () async {
                        result = await QuickGuideDialog.show(context);
                      },
                      child: const Text('Launch'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Launch'));
          await tester.pumpAndSettle();
          expect(find.byType(QuickGuideDialog), findsOneWidget);

          await tester.tap(
            find.byKey(const ValueKey('quick_guide_skip_button')),
          );
          await tester.pumpAndSettle();
          expect(result, QuickGuideAction.skipped);
        }
        addTearDown(() => tester.binding.setSurfaceSize(null));
      },
    );

    testWidgets(
      'Settings -> About replay tile and Settings search open QuickGuideDialog',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = _InMemoryStorage();
        final container = createContainer(storage);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          buildTestHost(
            container: container,
            child: const SettingsScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Search "tutorial" in Settings search bar
        await tester.enterText(
          find.byKey(const ValueKey('settings_search_field')),
          'tutorial',
        );
        await tester.pumpAndSettle();
        final searchResult =
            find.byKey(const ValueKey('settings_search_result_quick_guide'));
        expect(searchResult, findsOneWidget);

        await tester.tap(searchResult);
        await tester.pumpAndSettle();

        // Tap Quick Guide tile inside About section
        final replayTile =
            find.byKey(const ValueKey('settings_open_quick_guide_tile'));
        expect(replayTile, findsOneWidget);
        await tester.tap(replayTile);
        await tester.pumpAndSettle();

        expect(find.byType(QuickGuideDialog), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('quick_guide_skip_button')));
        await tester.pumpAndSettle();
        expect(find.byType(QuickGuideDialog), findsNothing);
      },
    );
  });
}
