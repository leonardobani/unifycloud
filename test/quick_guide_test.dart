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
import 'package:unifycloud/src/services/notification_service.dart';
import 'package:unifycloud/src/services/quick_guide_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';
import 'package:unifycloud/src/ui/screens/settings_screen.dart';
import 'package:unifycloud/src/ui/widgets/donate_dialog.dart';
import 'package:unifycloud/src/ui/widgets/feedback_dialog.dart';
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
  bool enabled = false;

  @override
  bool get isSupported => true;

  @override
  bool get canVerifyAutostartStatus => true;

  @override
  Future<bool> isAutostartEnabled() async => enabled;

  @override
  Future<bool> setAutostartEnabled(bool value) async {
    enabled = value;
    return true;
  }
}

class _FakeNotificationBackend implements NotificationBackend {
  _FakeNotificationBackend({this.grantQueue = const [true]});

  final List<bool> grantQueue;
  int permissionRequests = 0;

  @override
  Future<bool> initialize({NotificationTapCallback? onNotificationTap}) async =>
      true;

  @override
  Future<bool> requestPermissions() async {
    final idx = permissionRequests;
    permissionRequests++;
    if (grantQueue.isEmpty) return true;
    return idx < grantQueue.length ? grantQueue[idx] : grantQueue.last;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelName,
    required String channelDescription,
    bool ongoing = false,
    bool autoCancel = true,
    bool silent = false,
    bool highPriority = false,
    int? progress,
    int maxProgress = 100,
    bool indeterminate = false,
    String? payload,
  }) async {}

  @override
  Future<void> cancel(int id) async {}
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
    test('returns true on brand-new install and false after markSeen',
        () async {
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

    test(
        'returns false and marks seen for upgrading users with existing settings or cloud config',
        () async {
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

  group('QuickGuideDialog 7-page interactive setup & Settings replay', () {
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

    ProviderContainer createContainer(
      _InMemoryStorage storage, {
      _FakeAutostartService? autostartService,
      _FakeNotificationBackend? notificationBackend,
    }) {
      final notifBackend = notificationBackend ?? _FakeNotificationBackend();
      return ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(
            autostartService ?? _FakeAutostartService(),
          ),
          appNotificationServiceProvider.overrideWithValue(
            AppNotificationService(
              backend: notifBackend,
              isSupportedOverride: true,
            ),
          ),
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
      'walks through all 7 desktop pages, requests notification permission, updates settings live, opens Feedback & Donate, and returns connectCloud',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = _InMemoryStorage();
        final notifBackend = _FakeNotificationBackend(
          grantQueue: const [false, true],
        );
        final container = createContainer(
          storage,
          notificationBackend: notifBackend,
        );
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
                        isDesktopOverride: true,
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

        // Page 1 / 7: Welcome, plain-language intro & live language switch (no theme picker)
        expect(find.text('1 / 7 • Welcome'), findsOneWidget);
        expect(find.text('Welcome to UnifyCloud'), findsOneWidget);
        expect(find.text('All your files in one place'), findsOneWidget);
        expect(find.text('Automatic backup & sync'), findsOneWidget);
        expect(find.text('Built-in previews & privacy'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('quick_guide_theme_preset_cosmic')),
          findsNothing,
        );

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

        // Page 2 / 7: Files & Exploration (Dual-Pane, QuickPeek, Native Web Apps, Long-Press; no Hidden Files / Confirm Delete)
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('2 / 7 • Files & Exploration'), findsOneWidget);
        expect(find.text('Show hidden files'), findsNothing);
        expect(find.text('Confirm before deleting'), findsNothing);

        final dualPaneDropdown =
            find.byKey(const ValueKey('quick_guide_dual_pane_dropdown'));
        await tester.ensureVisible(dualPaneDropdown);
        await tester.pumpAndSettle();
        await tester.tap(dualPaneDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Off').last);
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).dualPaneMode, DualPaneMode.off);
        expect(container.read(settingsProvider).dualPaneEnabled, isFalse);

        await tester.ensureVisible(dualPaneDropdown);
        await tester.pumpAndSettle();
        await tester.tap(dualPaneDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Always').last);
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).dualPaneMode, DualPaneMode.always);

        await tester.tap(
          find.byKey(const ValueKey('quick_guide_quick_peek_videos')),
        );
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).videoQuickPeekEnabled, isFalse);

        final webAppDropdown =
            find.byKey(const ValueKey('quick_guide_native_web_app_dropdown'));
        await tester.ensureVisible(webAppDropdown);
        await tester.tap(webAppDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Only cloud').last);
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).nativeWebAppMode,
          NativeWebAppMode.cloudOnly,
        );

        // Page 3 / 7: Storage, Downloads & Cache
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('3 / 7 • Storage, Downloads & Cache'),
          findsOneWidget,
        );

        final thumbsDropdown =
            find.byKey(const ValueKey('quick_guide_thumbnails_dropdown'));
        await tester.ensureVisible(thumbsDropdown);
        await tester.tap(thumbsDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Always').last);
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).thumbnailMode,
          ThumbnailMode.always,
        );

        final prefetchDropdown =
            find.byKey(const ValueKey('quick_guide_prefetch_dropdown'));
        await tester.ensureVisible(prefetchDropdown);
        await tester.tap(prefetchDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Aggressive').last);
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).navigationPrefetchMode,
          NavigationPrefetchMode.aggressive,
        );

        final cacheModeControl = find.byKey(
          const ValueKey('quick_guide_preview_cache_mode_segmented'),
        );
        await tester.ensureVisible(cacheModeControl);
        await tester.tap(find.text('Time period'));
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).previewCacheEvictionMode,
          PreviewCacheEvictionMode.time,
        );

        // Page 4 / 7: Notifications (proactively requests OS permission!)
        expect(notifBackend.permissionRequests, 0);
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('4 / 7 • Notifications'), findsOneWidget);
        expect(notifBackend.permissionRequests, 1);

        // First prompt returned false -> Allow Notifications button is displayed; tapping retries with force: true
        final allowNotifBtn = find.byKey(
          const ValueKey('quick_guide_request_notifications_permission_button'),
        );
        expect(allowNotifBtn, findsOneWidget);
        await tester.tap(allowNotifBtn);
        await tester.pumpAndSettle();
        expect(notifBackend.permissionRequests, 2);
        expect(
          find.byKey(
            const ValueKey('quick_guide_notifications_permission_granted'),
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('quick_guide_transfer_notifications_switch')),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).transferNotificationsEnabled,
          isFalse,
        );

        await tester.tap(
          find.byKey(const ValueKey('quick_guide_error_notifications_switch')),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).errorNotificationsEnabled,
          isFalse,
        );

        // Page 5 / 7: Desktop & System
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('5 / 7 • Desktop & System'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('quick_guide_autostart_switch')),
        );
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).autostartOnBoot, isTrue);

        await tester.tap(
          find.byKey(const ValueKey('quick_guide_minimize_to_tray_switch')),
        );
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).minimizeToTray, isFalse);

        // Page 6 / 7: Security & Encryption
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('6 / 7 • Security & Encryption'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('quick_guide_app_lock_switch')),
          findsOneWidget,
        );

        // Page 7 / 7: Active Development & Support (Feedback + Donate + Wiki + Connect a Cloud)
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('7 / 7 • Active Development & Support'),
          findsOneWidget,
        );
        expect(find.text('Need help or have an idea?'), findsOneWidget);
        expect(
          find.text('Free & open-source — support development'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('quick_guide_wiki_button')),
          findsOneWidget,
        );

        // Open FeedbackDialog from the final tab
        await tester.tap(
          find.byKey(const ValueKey('quick_guide_feedback_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FeedbackDialog), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('feedback_dialog_close_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FeedbackDialog), findsNothing);

        // Open DonateDialog from the final tab
        final donateBtn =
            find.byKey(const ValueKey('quick_guide_donate_button'));
        await tester.ensureVisible(donateBtn);
        await tester.tap(donateBtn);
        await tester.pumpAndSettle();
        expect(find.byType(DonateDialog), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('donate_dialog_close_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DonateDialog), findsNothing);

        // Finish via Connect a Cloud CTA
        await tester.tap(
          find.byKey(const ValueKey('quick_guide_connect_cloud_button')),
        );
        await tester.pumpAndSettle();
        expect(result, QuickGuideAction.connectCloud);
      },
    );

    testWidgets(
      'mobile wizard skips Desktop & System (6 pages) and supports dot navigation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = _InMemoryStorage();
        final notifBackend = _FakeNotificationBackend();
        final container = createContainer(
          storage,
          notificationBackend: notifBackend,
        );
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
                        isDesktopOverride: false,
                      );
                    },
                    child: const Text('Open Mobile'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Mobile'));
        await tester.pumpAndSettle();

        expect(find.text('1 / 6 • Welcome'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('quick_guide_dot_desktop')),
          findsNothing,
        );

        // Jump straight to Notifications dot -> requests permission
        await tester.tap(
          find.byKey(const ValueKey('quick_guide_dot_notifications')),
        );
        await tester.pumpAndSettle();
        expect(find.text('4 / 6 • Notifications'), findsOneWidget);
        expect(notifBackend.permissionRequests, 1);

        // Next page on mobile is Security (5 / 6), not Desktop
        await tester.tap(find.byKey(const ValueKey('quick_guide_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('5 / 6 • Security & Encryption'), findsOneWidget);

        // Jump to final tab (6 / 6) and finish with Done
        await tester.tap(find.byKey(const ValueKey('quick_guide_dot_about')));
        await tester.pumpAndSettle();
        expect(
          find.text('6 / 6 • Active Development & Support'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('quick_guide_done_button')));
        await tester.pumpAndSettle();
        expect(result, QuickGuideAction.completed);
      },
    );

    testWidgets(
      'Skip closes cleanly and every page renders without overflow on portrait and landscape mobile',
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
                        result = await QuickGuideDialog.show(
                          context,
                          isDesktopOverride: true,
                        );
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

          // Step through all 7 pages to verify zero layout overflow on small viewports
          for (var i = 0; i < 6; i++) {
            await tester.tap(
              find.byKey(const ValueKey('quick_guide_next_button')),
            );
            await tester.pumpAndSettle();
          }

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
