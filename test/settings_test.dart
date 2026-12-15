import 'dart:convert';

import 'package:flutter/services.dart';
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
import 'package:unifycloud/src/services/file_opener_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';
import 'package:unifycloud/src/ui/screens/settings/settings_section.dart';
import 'package:unifycloud/src/ui/screens/settings/settings_sub_screen.dart';
import 'package:unifycloud/src/ui/screens/settings_screen.dart';
import 'package:unifycloud/src/ui/widgets/donate_dialog.dart';
import 'package:unifycloud/src/ui/widgets/feedback_dialog.dart';
import 'package:unifycloud/src/utils/app_build_info.dart';
import 'package:unifycloud/src/utils/url_utils.dart';

class _InMemorySecureStorage extends FlutterSecureStorage {
  _InMemorySecureStorage([Map<String, String>? initial]) {
    if (initial != null) {
      data.addAll(initial);
    }
  }

  final Map<String, String> data = {};
  bool throwOnRead = false;
  bool throwOnWrite = false;
  int writeCount = 0;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (throwOnRead) throw Exception('storage read failed');
    return data[key];
  }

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
    writeCount++;
    if (throwOnWrite) throw Exception('storage write failed');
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

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.clear();
  }
}

class _FakeDesktopAutostartService extends DesktopAutostartService {
  _FakeDesktopAutostartService({
    this.supported = true,
    this.enabled = false,
    this.throwOnCheck = false,
  });

  final bool supported;
  bool enabled;
  final bool throwOnCheck;
  bool allowSet = true;
  final List<bool> setCalls = [];

  @override
  bool get isSupported => supported;

  @override
  bool get canVerifyAutostartStatus => supported;

  @override
  Future<bool> isAutostartEnabled() async {
    if (throwOnCheck) throw Exception('autostart check failed');
    return enabled;
  }

  @override
  Future<bool> setAutostartEnabled(bool enabled) async {
    setCalls.add(enabled);
    if (!allowSet) return false;
    this.enabled = enabled;
    return true;
  }
}

class _FakeRcloneService extends Fake implements RcloneService {
  int listRemotesCalls = 0;
  final List<String> loadedConfigs = [];

  @override
  Future<List<CloudRemote>> listRemotes() async {
    listRemotesCalls++;
    return const [CloudRemote(name: 'gdrive', type: 'drive')];
  }

  @override
  Future<List<String>> loadConfigInMemory(String iniContent) async {
    loadedConfigs.add(iniContent);
    return const ['gdrive'];
  }
}

class _FakeSecureConfigService extends Fake implements SecureConfigService {
  int clearConfigCalls = 0;

  @override
  Future<void> clearConfig() async {
    clearConfigCalls++;
  }
}

class _FakeFileOpenerService extends Fake implements FileOpenerService {
  int clearRegularPreviewsCalls = 0;
  int clearAllPreviewsCalls = 0;
  int enforcePolicyCalls = 0;

  @override
  Future<void> clearRegularPreviews() async {
    clearRegularPreviewsCalls++;
  }

  @override
  Future<void> clearAllPreviews() async {
    clearAllPreviewsCalls++;
  }

  @override
  Future<void> clearVaultPreviews() async {}

  @override
  Future<void> enforcePreviewCachePolicy({
    PreviewCacheEvictionMode? mode,
    int? maxAgeHours,
    int? maxSizeMb,
    int? maxBytesOverride,
  }) async {
    enforcePolicyCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppSettings Model Tests', () {
    test('Default values match documented defaults', () {
      const settings = AppSettings();
      expect(settings.themeMode, ThemeMode.system);
      expect(settings.themePreset, AppThemePreset.logo);
      expect(settings.showHiddenFiles, isFalse);
      expect(settings.confirmDelete, isTrue);
      expect(settings.customDownloadPath, isNull);
      expect(settings.maxConcurrentTransfers, 4);
      expect(settings.dualPaneMode, DualPaneMode.landscapeOnly);
      expect(settings.dualPaneEnabled, isTrue);
      expect(settings.sidebarShortcuts, AppSettings.defaultSidebarShortcuts);
      expect(settings.appLockEnabled, isFalse);
      expect(settings.useBiometrics, isTrue);
      expect(settings.autoLockTimeoutMinutes, 0);
      expect(settings.autostartOnBoot, isFalse);
      expect(settings.minimizeToTray, isTrue);
      expect(settings.transferNotificationsEnabled, isTrue);
      expect(settings.errorNotificationsEnabled, isTrue);
      expect(settings.language, 'en');
      expect(settings.longPressAction, LongPressAction.select);
      expect(settings.navigationPrefetchMode, NavigationPrefetchMode.balanced);
    });

    test('toJson and fromJson preserve every field across modes and enum values', () {
      for (final mode in ThemeMode.values) {
        for (final preset in AppThemePreset.values) {
          for (final action in LongPressAction.values) {
            final original = AppSettings(
              themeMode: mode,
              themePreset: preset,
              showHiddenFiles: true,
              confirmDelete: false,
              customDownloadPath: '/downloads/unify',
              maxConcurrentTransfers: 7,
              dualPaneEnabled: false,
              sidebarShortcuts: const {
                SidebarShortcut.globalSearch,
                SidebarShortcut.settings,
              },
              appLockEnabled: true,
              useBiometrics: false,
              autoLockTimeoutMinutes: 15,
              autostartOnBoot: true,
              minimizeToTray: false,
              transferNotificationsEnabled: false,
              errorNotificationsEnabled: false,
              language: 'fr',
              longPressAction: action,
            );

            final json = original.toJson();
            expect(json['theme_mode'], mode.name);
            expect(json['theme_style'], preset.name);
            expect(json['long_press_action'], action.name);
            expect(json['max_concurrent_transfers'], 7);
            expect(json['dual_pane_enabled'], isFalse);
            expect(json['minimize_to_tray'], isFalse);
            expect(json['transfer_notifications_enabled'], isFalse);
            expect(json['error_notifications_enabled'], isFalse);

            final restored = AppSettings.fromJson(json);
            expect(restored, original);
            expect(restored.hashCode, original.hashCode);
          }
        }
      }
    });

    test('fromJson falls back safely on unknown enum strings and missing keys', () {
      final restored = AppSettings.fromJson({
        'theme_mode': 'sepia',
        'theme_style': 'neon_90s',
        'long_press_action': 'explode',
      });
      expect(restored.themeMode, ThemeMode.system);
      expect(restored.themePreset, AppThemePreset.logo);
      expect(restored.longPressAction, LongPressAction.select);
      expect(restored.navigationPrefetchMode, NavigationPrefetchMode.balanced);
      expect(restored.confirmDelete, isTrue);
      expect(restored.maxConcurrentTransfers, 4);
    });

    test('copyWith allows clearing customDownloadPath to null', () {
      const initial = AppSettings(
        customDownloadPath: '/tmp/custom',
        themeMode: ThemeMode.dark,
      );
      final cleared = initial.copyWith(customDownloadPath: () => null);
      expect(cleared.customDownloadPath, isNull);
      expect(cleared.themeMode, ThemeMode.dark);
    });

    test('equality and hashCode reflect single-field mutations', () {
      const a = AppSettings();
      final b = a.copyWith(maxConcurrentTransfers: 8);
      final c = a.copyWith(dualPaneEnabled: false);
      final d = a.copyWith(longPressAction: LongPressAction.cut);
      final e = a.copyWith(
        navigationPrefetchMode: NavigationPrefetchMode.aggressive,
      );

      expect(a, isNot(equals(b)));
      expect(a, isNot(equals(c)));
      expect(a, isNot(equals(d)));
      expect(a, isNot(equals(e)));
      expect(
        AppSettings.fromJson(e.toJson()).navigationPrefetchMode,
        NavigationPrefetchMode.aggressive,
      );
      expect(
        AppSettings.fromJson(const {'navigation_prefetch_mode': 'invalid'})
            .navigationPrefetchMode,
        NavigationPrefetchMode.balanced,
      );
      expect(a, equals(a.copyWith()));
      expect(a.hashCode, equals(a.copyWith().hashCode));
    });

    test('locale resolves system, simple, underscore and hyphen tags', () {
      expect(const AppSettings(language: 'system').locale, isNull);
      expect(const AppSettings(language: '   ').locale, isNull);
      expect(const AppSettings(language: 'it').locale, const Locale('it'));
      expect(
        const AppSettings(language: 'zh_CN').locale,
        const Locale('zh', 'CN'),
      );
      expect(
        const AppSettings(language: 'es-MX').locale,
        const Locale('es', 'MX'),
      );
    });
  });

  group('SettingsNotifier Persistence & Loading Tests', () {
    test('loadPersistedSettings decodes storage, sanitizes language, and syncs autostart',
        () async {
      final storage = _InMemorySecureStorage({
        SettingsNotifier.settingsStorageKey: jsonEncode({
          'theme_mode': 'dark',
          'show_hidden_files': true,
          'confirm_delete': false,
          'custom_download_path': '/data/dl',
          'max_concurrent_transfers': 6,
          'dual_pane_enabled': false,
          'app_lock_enabled': true,
          'use_biometrics': false,
          'auto_lock_timeout_minutes': 5,
          'autostart_on_boot': false,
          'minimize_to_tray': false,
          'language': 'unsupported_xx',
          'long_press_action': 'move',
        }),
      });
      final autostart = _FakeDesktopAutostartService(
        enabled: true,
      );

      final loaded = await SettingsNotifier.loadPersistedSettings(
        storage,
        autostartService: autostart,
      );

      expect(loaded.themeMode, ThemeMode.dark);
      expect(loaded.showHiddenFiles, isTrue);
      expect(loaded.confirmDelete, isFalse);
      expect(loaded.customDownloadPath, '/data/dl');
      expect(loaded.maxConcurrentTransfers, 6);
      expect(loaded.dualPaneEnabled, isFalse);
      expect(loaded.appLockEnabled, isTrue);
      expect(loaded.useBiometrics, isFalse);
      expect(loaded.autoLockTimeoutMinutes, 5);
      expect(loaded.autostartOnBoot, isTrue); // Synced from OS autostart
      expect(loaded.minimizeToTray, isFalse);
      expect(loaded.language, 'system'); // Unsupported coerced to system
      expect(loaded.longPressAction, LongPressAction.move);
    });

    test('loadPersistedSettings recovers cleanly from corrupt JSON and throwing autostart',
        () async {
      final storage = _InMemorySecureStorage({
        SettingsNotifier.settingsStorageKey: '{not valid json',
      });
      final autostart = _FakeDesktopAutostartService(
        throwOnCheck: true,
      );

      final loaded = await SettingsNotifier.loadPersistedSettings(
        storage,
        autostartService: autostart,
      );

      expect(loaded, const AppSettings());
    });

    test('All mutators update state and persist JSON to settingsStorageProvider',
        () async {
      final storage = _InMemorySecureStorage();
      final autostart = _FakeDesktopAutostartService();
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(autostart),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(settingsProvider.notifier);

      await notifier.setThemeMode(ThemeMode.dark);
      await notifier.setShowHiddenFiles(true);
      await notifier.setConfirmDelete(false);
      await notifier.setCustomDownloadPath('  /custom/path  ');
      await notifier.setMaxConcurrentTransfers(9);
      await notifier.setDualPaneEnabled(false);
      await notifier.setAppLockEnabled(true);
      await notifier.setUseBiometrics(false);
      await notifier.setAutoLockTimeoutMinutes(30);
      await notifier.setAutostartOnBoot(true);
      await notifier.setMinimizeToTray(false);
      await notifier.setLanguage('es');
      await notifier.setLongPressAction(LongPressAction.cut);

      final state = container.read(settingsProvider);
      expect(state.themeMode, ThemeMode.dark);
      expect(state.showHiddenFiles, isTrue);
      expect(state.confirmDelete, isFalse);
      expect(state.customDownloadPath, '/custom/path');
      expect(state.maxConcurrentTransfers, 9);
      expect(state.dualPaneEnabled, isFalse);
      expect(state.appLockEnabled, isTrue);
      expect(state.useBiometrics, isFalse);
      expect(state.autoLockTimeoutMinutes, 30);
      expect(state.autostartOnBoot, isTrue);
      expect(state.minimizeToTray, isFalse);
      expect(state.language, 'es');
      expect(state.longPressAction, LongPressAction.cut);
      expect(autostart.setCalls, [true]);
      expect(autostart.enabled, isTrue);

      final stored = AppSettings.fromJson(
        jsonDecode(storage.data[SettingsNotifier.settingsStorageKey]!)
            as Map<String, dynamic>,
      );
      expect(stored, state);

      // Whitespace-only customDownloadPath clears back to null
      await notifier.setCustomDownloadPath('   ');
      expect(container.read(settingsProvider).customDownloadPath, isNull);

      // resetToDefaults restores everything and persists
      await notifier.resetToDefaults();
      expect(container.read(settingsProvider), const AppSettings());
      final storedAfterReset = AppSettings.fromJson(
        jsonDecode(storage.data[SettingsNotifier.settingsStorageKey]!)
            as Map<String, dynamic>,
      );
      expect(storedAfterReset, const AppSettings());
    });

    test('Pending storage load does not clobber local updates made before microtask runs',
        () async {
      final storage = _InMemorySecureStorage({
        SettingsNotifier.settingsStorageKey: jsonEncode({
          'language': 'it',
          'show_hidden_files': false,
        }),
      });
      final autostart = _FakeDesktopAutostartService(supported: false);
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(autostart),
        ],
      );
      addTearDown(container.dispose);

      // Read provider and immediately mutate before microtask completes
      final notifier = container.read(settingsProvider.notifier);
      await notifier.setLanguage('fr');
      await Future<void>.delayed(Duration.zero);

      expect(container.read(settingsProvider).language, 'fr');
    });
  });

  group('UrlUtils & Localization Strict Tests', () {
    test('isValidWebUrl accepts only http/https with non-empty host', () {
      expect(UrlUtils.isValidWebUrl(Uri.parse('https://gitlab.com/a/b')), isTrue);
      expect(UrlUtils.isValidWebUrl(Uri.parse('http://localhost:8080')), isTrue);
      expect(UrlUtils.isValidWebUrl(Uri.parse('ftp://example.com')), isFalse);
      expect(UrlUtils.isValidWebUrl(Uri.parse('javascript:alert(1)')), isFalse);
      expect(UrlUtils.isValidWebUrl(Uri.parse('file:///etc/passwd')), isFalse);
      expect(UrlUtils.isValidWebUrl(Uri.parse('https://')), isFalse);
    });

    test('openWebUrl immediately rejects disallowed URL schemes with false',
        () async {
      expect(
        await UrlUtils.openWebUrl(Uri.parse('ftp://example.com/file')),
        isFalse,
      );
      expect(
        await UrlUtils.openWebUrl(Uri.parse('javascript:void(0)')),
        isFalse,
      );
    });

    test('buildMailtoUri and isValidMailtoUri follow RFC 6068 and reject unsafe URIs',
        () async {
      final uri = UrlUtils.buildMailtoUri(
        to: SettingsScreen.supportEmail,
        subject: '[Feature] Custom WebDAV port\r\nBcc: evil@example.com',
        body: 'Hello world\nLine two',
      );
      expect(UrlUtils.isValidMailtoUri(uri), isTrue);
      expect(
        uri.toString(),
        startsWith('mailto:${SettingsScreen.supportEmail}?'),
      );
      // Spaces must use %20 (never +) so desktop/mobile clients render cleanly
      expect(uri.query, contains('%20'));
      expect(uri.query, isNot(contains('+')));
      expect(uri.query, contains('%0A'));
      // Control chars stripped from subject
      expect(
        Uri.decodeComponent(uri.query.split('&').first),
        'subject=[Feature] Custom WebDAV port Bcc: evil@example.com',
      );

      expect(
        UrlUtils.isValidMailtoUri(Uri.parse('https://gitlab.com/a/b')),
        isFalse,
      );
      expect(
        UrlUtils.isValidMailtoUri(Uri.parse('mailto://evil@example.com')),
        isFalse,
      );
      expect(
        UrlUtils.isValidMailtoUri(Uri.parse('mailto:not-an-email')),
        isFalse,
      );
      expect(
        UrlUtils.isValidMailtoUri(Uri.parse('mailto:a@localhost')),
        isFalse,
      );
      expect(
        UrlUtils.isValidMailtoUri(
          Uri.parse('mailto:test@example.com?subject=Hi%0ABcc:bad@example.com'),
        ),
        isFalse,
      );
      expect(
        await UrlUtils.openMailtoUri(Uri.parse('javascript:alert(1)')),
        isFalse,
      );
      expect(
        await UrlUtils.openMailtoUri(Uri.parse('mailto:bad-address')),
        isFalse,
      );
    });

    test('FeedbackDialog.buildFeedbackMailtoUri includes or omits device info cleanly',
        () {
      final withInfo = FeedbackDialog.buildFeedbackMailtoUri(
        topic: FeedbackTopic.help,
        topicLabel: 'Request Help',
        bodyPrompt: 'Write your message here:',
        customSubject: 'Sync question',
        buildMethodOverride: 'flatpak',
        platformOverride: 'linux',
        localeTag: 'it',
      );
      expect(UrlUtils.isValidMailtoUri(withInfo), isTrue);
      expect(withInfo.path, SettingsScreen.supportEmail);
      final decodedWithInfo = Uri.decodeComponent(withInfo.query);
      expect(decodedWithInfo, contains('subject=[Help] Sync question'));
      expect(decodedWithInfo, contains('UnifyCloud '));
      expect(decodedWithInfo, contains('(flatpak)'));
      expect(decodedWithInfo, contains('Platform: linux'));
      expect(decodedWithInfo, contains('Locale: it'));

      final withoutInfo = FeedbackDialog.buildFeedbackMailtoUri(
        topic: FeedbackTopic.feature,
        topicLabel: 'Feature Idea',
        bodyPrompt: 'Write your message here:',
        includeDeviceInfo: false,
      );
      final decodedWithoutInfo = Uri.decodeComponent(withoutInfo.query);
      expect(decodedWithoutInfo, contains('subject=[Feature] Feature Idea'));
      expect(decodedWithoutInfo, isNot(contains('Platform:')));
    });

    test('getLanguageDisplayName returns localized names and uppercase fallback',
        () async {
      final en = await AppLocalizations.delegate.load(const Locale('en'));
      expect(SettingsScreen.getLanguageDisplayName('en', en), en.langEnglish);
      expect(SettingsScreen.getLanguageDisplayName('it', en), en.langItalian);
      expect(SettingsScreen.getLanguageDisplayName('fr', en), en.langFrench);
      expect(SettingsScreen.getLanguageDisplayName('pl', en), en.langPolish);
      expect(SettingsScreen.getLanguageDisplayName('es', en), en.langSpanish);
      expect(SettingsScreen.getLanguageDisplayName('ar', en), en.langArabic);
      expect(SettingsScreen.getLanguageDisplayName('system', en), en.langSystem);
      expect(SettingsScreen.getLanguageDisplayName('de', en), 'DE');
    });

    test('Parameterized localization strings embed their arguments across locales',
        () async {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = await AppLocalizations.delegate.load(locale);
        expect(l10n.itemsSelectedCount(3), contains('3'));
        expect(l10n.connectedAccountsCount(4), contains('4'));
        expect(l10n.activeRulesCount(2, 5), allOf(contains('2'), contains('5')));
        expect(
          l10n.errorOpenBrowser('https://example.org'),
          contains('https://example.org'),
        );
      }
    });
  });

  group('SettingsScreen Widget Tests', () {
    Widget createSettingsApp({
      AppSettings initialSettings = const AppSettings(),
      _InMemorySecureStorage? storage,
      _FakeDesktopAutostartService? autostart,
      _FakeRcloneService? rclone,
      _FakeSecureConfigService? secureConfig,
      _FakeFileOpenerService? fileOpener,
      ProviderContainer? externalContainer,
    }) {
      final usedStorage = storage ?? _InMemorySecureStorage();
      final usedAutostart = autostart ?? _FakeDesktopAutostartService();
      final usedRclone = rclone ?? _FakeRcloneService();
      final usedConfig = secureConfig ?? _FakeSecureConfigService();
      final usedFileOpener = fileOpener ?? _FakeFileOpenerService();

      if (externalContainer != null) {
        return UncontrolledProviderScope(
          container: externalContainer,
          child: Consumer(
            builder: (context, ref, _) {
              final settings = ref.watch(settingsProvider);
              return MaterialApp(
                locale: settings.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: appLocalizationsDelegates,
                themeMode: settings.themeMode,
                home: const SettingsScreen(),
              );
            },
          ),
        );
      }

      return ProviderScope(
        key: UniqueKey(),
        overrides: [
          settingsStorageProvider.overrideWithValue(usedStorage),
          desktopAutostartServiceProvider.overrideWithValue(usedAutostart),
          rcloneServiceProvider.overrideWithValue(usedRclone),
          secureConfigServiceProvider.overrideWithValue(usedConfig),
          fileOpenerServiceProvider.overrideWithValue(usedFileOpener),
          settingsProvider.overrideWith(() => SettingsNotifier(initialSettings)),
          appLockServiceProvider.overrideWithValue(
            AppLockService(storage: usedStorage),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final settings = ref.watch(settingsProvider);
            return MaterialApp(
              locale: settings.locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              themeMode: settings.themeMode,
              home: const SettingsScreen(),
            );
          },
        ),
      );
    }

    testWidgets('Theme SegmentedButton switches to Dark Mode and preset grid switches themes',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider
              .overrideWithValue(_FakeDesktopAutostartService()),
          rcloneServiceProvider.overrideWithValue(_FakeRcloneService()),
          secureConfigServiceProvider
              .overrideWithValue(_FakeSecureConfigService()),
          appLockServiceProvider.overrideWithValue(
            AppLockService(storage: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(createSettingsApp(externalContainer: container));
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider).themePreset, AppThemePreset.logo);
      expect(find.text('UnifyCloud'), findsOneWidget);
      expect(find.text('Cosmic'), findsOneWidget);
      expect(find.text('Follow Device'), findsOneWidget);
      expect(find.text('Classic Blue'), findsOneWidget);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      final segmented = tester.widget<SegmentedButton<ThemeMode>>(
        find.byType(SegmentedButton<ThemeMode>),
      );
      expect(segmented.selected, {ThemeMode.dark});

      await tester.tap(find.byKey(const ValueKey('theme_preset_cosmic')));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).themePreset, AppThemePreset.cosmic);

      await tester.tap(find.byKey(const ValueKey('theme_preset_dynamic')));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).themePreset, AppThemePreset.dynamic);

      await tester.tap(find.byKey(const ValueKey('theme_preset_classic')));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).themePreset, AppThemePreset.classic);
    });

    testWidgets('Language selector switches UI between English, Italian and French',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(createSettingsApp());
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Appearance & Theme'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings_language_dropdown')));
      await tester.pumpAndSettle();
      final l10nEn = AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;
      await tester.tap(find.text(l10nEn.langItalian).last);
      await tester.pumpAndSettle();

      expect(find.text('Impostazioni'), findsOneWidget);
      expect(find.text('Aspetto & Tema'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings_language_dropdown')));
      await tester.pumpAndSettle();
      final l10nIt = AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;
      await tester.tap(find.text(l10nIt.langFrench).last);
      await tester.pumpAndSettle();

      expect(find.text('Paramètres'), findsOneWidget);
    });

    testWidgets('Files, Storage, and Notifications sub-screens update settingsProvider',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1080, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider
              .overrideWithValue(_FakeDesktopAutostartService()),
          rcloneServiceProvider.overrideWithValue(_FakeRcloneService()),
          secureConfigServiceProvider
              .overrideWithValue(_FakeSecureConfigService()),
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          appLockServiceProvider.overrideWithValue(
            AppLockService(storage: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(createSettingsApp(externalContainer: container));
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;

      // Switch to Files & Exploration section
      await tester.tap(find.byKey(const ValueKey('settings_category_files')));
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.showHiddenFiles));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).showHiddenFiles, isTrue);

      await tester.tap(find.byKey(const ValueKey('settings_show_all_mounts_switch')));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).showAllDeviceMounts, isTrue);

      await tester.tap(find.text(l10n.confirmBeforeDelete));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).confirmDelete, isFalse);

      final dualPaneDropdown =
          find.byKey(const ValueKey('settings_dual_pane_mode_dropdown'));
      await tester.ensureVisible(dualPaneDropdown);
      await tester.pumpAndSettle();
      await tester.tap(dualPaneDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.dualPaneModeOff).last);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).dualPaneMode, DualPaneMode.off);
      expect(container.read(settingsProvider).dualPaneEnabled, isFalse);

      await tester.tap(dualPaneDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.dualPaneModeAlways).last);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).dualPaneMode, DualPaneMode.always);
      expect(container.read(settingsProvider).dualPaneEnabled, isTrue);

      final sidebarShortcutsTile =
          find.byKey(const ValueKey('settings_sidebar_shortcuts_tile'));
      await tester.ensureVisible(sidebarShortcutsTile);
      await tester.pumpAndSettle();
      await tester.tap(sidebarShortcutsTile);
      await tester.pumpAndSettle();
      expect(find.text(l10n.sidebarShortcutsDialogDescription), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('sidebar_shortcut_checkbox_addCloud')),
      );
      await tester.tap(
        find.byKey(const ValueKey('sidebar_shortcut_checkbox_dualPaneMode')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.save));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).sidebarShortcuts,
        equals({
          SidebarShortcut.globalSearch,
          SidebarShortcut.settings,
        }),
      );

      // Verify long-press dropdown label right-aligns cleanly on wide rows
      final longPressDropdown =
          find.byKey(const ValueKey('settings_long_press_dropdown'));
      await tester.ensureVisible(longPressDropdown);
      await tester.pumpAndSettle();
      final longPressLabelRight = tester
          .getTopRight(
            find.descendant(
              of: longPressDropdown,
              matching: find.text(l10n.longPressActionSelect),
            ),
          )
          .dx;
      final longPressDropdownRight = tester.getTopRight(longPressDropdown).dx;
      expect(longPressDropdownRight - longPressLabelRight, lessThan(36.0));

      await tester.tap(longPressDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.longPressActionCut).last);
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).longPressAction,
        LongPressAction.cut,
      );

      // Switch to Notifications section
      await tester.tap(
        find.byKey(const ValueKey('settings_category_notifications')),
      );
      await tester.pumpAndSettle();

      final transferNotifFinder =
          find.byKey(const ValueKey('settings_transfer_notifications_switch'));
      await tester.tap(transferNotifFinder);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).transferNotificationsEnabled, isFalse);

      final syncNotifFinder =
          find.byKey(const ValueKey('settings_sync_notifications_switch'));
      await tester.tap(syncNotifFinder);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).syncNotificationsEnabled, isFalse);

      final errorNotifFinder =
          find.byKey(const ValueKey('settings_error_notifications_switch'));
      await tester.tap(errorNotifFinder);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).errorNotificationsEnabled, isFalse);
    });

    testWidgets('Desktop switches update autostart service and minimizeToTray',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySecureStorage();
      final autostart = _FakeDesktopAutostartService();
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider.overrideWithValue(autostart),
          rcloneServiceProvider.overrideWithValue(_FakeRcloneService()),
          secureConfigServiceProvider
              .overrideWithValue(_FakeSecureConfigService()),
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          appLockServiceProvider.overrideWithValue(
            AppLockService(storage: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(createSettingsApp(externalContainer: container));
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;

      await tester.tap(find.byKey(const ValueKey('settings_category_desktop')));
      await tester.pumpAndSettle();

      final autostartFinder = find.text(l10n.autostartOnBoot);
      await tester.tap(autostartFinder);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).autostartOnBoot, isTrue);
      expect(autostart.setCalls, [true]);

      final trayFinder = find.text(l10n.minimizeToTray);
      await tester.tap(trayFinder);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).minimizeToTray, isFalse);

      // When OS/portal rejects autostart change, toggle stays at previous value & shows SnackBar
      autostart.allowSet = false;
      await tester.tap(autostartFinder);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).autostartOnBoot, isTrue);
      expect(find.text(l10n.autostartUpdateFailed), findsOneWidget);
    });

    testWidgets('Custom download path dialog saves trimmed value and restores default',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider
              .overrideWithValue(_FakeDesktopAutostartService()),
          rcloneServiceProvider.overrideWithValue(_FakeRcloneService()),
          secureConfigServiceProvider
              .overrideWithValue(_FakeSecureConfigService()),
          settingsProvider.overrideWith(() => SettingsNotifier(const AppSettings())),
          appLockServiceProvider.overrideWithValue(
            AppLockService(storage: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(createSettingsApp(externalContainer: container));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('settings_category_storage')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '  /home/user/Dl  ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).customDownloadPath,
        '/home/user/Dl',
      );

      // Open again and click Restore default
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore default'));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).customDownloadPath, isNull);
    });

    testWidgets('Reset defaults dialog resets customized settings on confirm only',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySecureStorage();
      final container = ProviderContainer(
        overrides: [
          settingsStorageProvider.overrideWithValue(storage),
          desktopAutostartServiceProvider
              .overrideWithValue(_FakeDesktopAutostartService()),
          rcloneServiceProvider.overrideWithValue(_FakeRcloneService()),
          secureConfigServiceProvider
              .overrideWithValue(_FakeSecureConfigService()),
          settingsProvider.overrideWith(
            () => SettingsNotifier(
              const AppSettings(
                themeMode: ThemeMode.dark,
                themePreset: AppThemePreset.cosmic,
                showHiddenFiles: true,
                language: 'it',
              ),
            ),
          ),
          appLockServiceProvider.overrideWithValue(
            AppLockService(storage: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(createSettingsApp(externalContainer: container));
      await tester.pumpAndSettle();

      // Cancel keeps settings unchanged
      await tester.tap(find.byIcon(Icons.restore_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Ripristina Impostazioni'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).themeMode, ThemeMode.dark);
      expect(container.read(settingsProvider).showHiddenFiles, isTrue);

      // Confirm resets all settings back to defaults
      await tester.tap(find.byIcon(Icons.restore_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ripristina'));
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider), const AppSettings());
      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets(
        'About sub-screen shows version with build method, links, and animated Donate popup (Ko-fi & Liberapay)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(createSettingsApp());
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;
      await tester.tap(find.byKey(const ValueKey('settings_category_about')));
      await tester.pumpAndSettle();

      expect(
        find.text(AppBuildInfo.formatVersionWithBuildMethod(l10n.appVersion)),
        findsOneWidget,
      );
      expect(find.text(l10n.websiteLink), findsOneWidget);
      expect(find.text(l10n.wikiLink), findsOneWidget);
      expect(find.text(l10n.viewSourceOnGitLab), findsOneWidget);
      expect(find.byKey(const ValueKey('about_feedback_button')), findsOneWidget);
      expect(find.text(l10n.feedbackButton), findsOneWidget);
      expect(find.byKey(const ValueKey('about_donate_button')), findsOneWidget);
      expect(find.text(l10n.donateButton), findsOneWidget);

      // Tap Feedback & Help -> opens FeedbackDialog showing support email
      await tester.tap(find.byKey(const ValueKey('about_feedback_button')));
      await tester.pumpAndSettle();
      expect(find.byType(FeedbackDialog), findsOneWidget);
      expect(find.text(SettingsScreen.supportEmail), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('feedback_dialog_close_button')));
      await tester.pumpAndSettle();
      expect(find.byType(FeedbackDialog), findsNothing);

      // Tap Donate -> opens animated DonateDialog with Ko-fi & Liberapay details
      await tester.tap(find.byKey(const ValueKey('about_donate_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300)); // mid-animation
      await tester.pumpAndSettle();

      expect(find.byType(DonateDialog), findsOneWidget);
      expect(find.text(l10n.donateDialogThanksTitle), findsOneWidget);
      expect(find.byKey(const ValueKey('donate_kofi_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('donate_liberapay_card')), findsOneWidget);
      expect(find.text(l10n.donateKofiBadge), findsOneWidget);
      expect(find.text(l10n.donateLiberapayBadge), findsOneWidget);
      expect(find.textContaining(l10n.donateKofiPayments), findsOneWidget);
      expect(find.textContaining(l10n.donateLiberapayPayments), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('donate_dialog_close_button')));
      await tester.pumpAndSettle();
      expect(find.byType(DonateDialog), findsNothing);
    });

    testWidgets(
        'FeedbackDialog builds mailto URI, handles launch failure fallback, and copies support email',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final launchedUris = <Uri>[];
      var shouldSucceed = false;

      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => FeedbackDialog.show(
                  context,
                  onLaunchMailto: (uri) async {
                    launchedUris.add(uri);
                    return shouldSucceed;
                  },
                ),
                child: const Text('Open Feedback'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Feedback'));
      await tester.pumpAndSettle();

      final l10n =
          AppLocalizations.of(tester.element(find.byType(FeedbackDialog)))!;

      // Switch topic to Request Help and enter custom subject
      await tester.tap(find.byKey(const ValueKey('feedback_topic_help')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('feedback_subject_field')),
        'Need help with WebDAV',
      );
      await tester.pumpAndSettle();

      // Copy address -> copies exact GitLab Service Desk email & shows snackbar
      await tester.tap(find.byKey(const ValueKey('feedback_copy_email_button')));
      await tester.pumpAndSettle();
      expect(copiedText, SettingsScreen.supportEmail);
      expect(find.text(l10n.feedbackEmailCopied), findsOneWidget);

      // Launch failure keeps dialog open and reveals inline fallback banner
      await tester.tap(find.byKey(const ValueKey('feedback_open_email_button')));
      await tester.pumpAndSettle();
      expect(launchedUris.length, 1);
      expect(launchedUris.first.path, SettingsScreen.supportEmail);
      final firstDecoded = Uri.decodeComponent(launchedUris.first.query);
      expect(firstDecoded, contains('subject=[Help] Need help with WebDAV'));
      expect(firstDecoded, contains('Platform: '));
      expect(find.byType(FeedbackDialog), findsOneWidget);
      expect(
        find.byKey(const ValueKey('feedback_launch_failed_banner')),
        findsOneWidget,
      );

      // Toggle device info OFF and retry with launch success -> closes dialog
      shouldSucceed = true;
      await tester.tap(
        find.byKey(const ValueKey('feedback_include_env_switch')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('feedback_open_email_button')));
      await tester.pumpAndSettle();

      expect(launchedUris.length, 2);
      final secondDecoded = Uri.decodeComponent(launchedUris.last.query);
      expect(secondDecoded, isNot(contains('Platform: ')));
      expect(find.byType(FeedbackDialog), findsNothing);
    });

    testWidgets('Sync Cloud Accounts and Clear All Credentials execute backend & config actions',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySecureStorage();
      final rclone = _FakeRcloneService();
      final secureConfig = _FakeSecureConfigService();
      final fileOpener = _FakeFileOpenerService();

      await tester.pumpWidget(
        createSettingsApp(
          storage: storage,
          rclone: rclone,
          secureConfig: secureConfig,
          fileOpener: fileOpener,
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;
      await tester.tap(find.byKey(const ValueKey('settings_category_security')));
      await tester.pumpAndSettle();

      final syncTile = find.text(l10n.syncCloudAccounts);
      await tester.tap(syncTile);
      await tester.pumpAndSettle();
      // First tap initializes cloudAccountsProvider (microtask loadRemotes) + manual loadRemotes
      final callsAfterFirstSync = rclone.listRemotesCalls;
      expect(callsAfterFirstSync, greaterThanOrEqualTo(1));
      expect(find.text(l10n.syncCloudAccountsSuccess), findsOneWidget);

      // Second tap triggers strictly +1 loadRemotes call
      await tester.tap(syncTile);
      await tester.pumpAndSettle();
      expect(rclone.listRemotesCalls, callsAfterFirstSync + 1);

      final clearTile = find.text(l10n.clearAllCredentials);
      await tester.tap(clearTile);
      await tester.pumpAndSettle();
      expect(find.text(l10n.clearCredentialsDialogTitle), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, l10n.delete));
      await tester.pumpAndSettle();
      expect(secureConfig.clearConfigCalls, 1);
      expect(fileOpener.clearAllPreviewsCalls, 1);
      expect(rclone.loadedConfigs, ['']);
      expect(rclone.listRemotesCalls, callsAfterFirstSync + 2);
    });

    testWidgets(
        'Narrow viewport opens pushed sub-screens and stacks controls cleanly below text',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        createSettingsApp(
          initialSettings: const AppSettings(
            language: 'es',
            customDownloadPath: '/storage/emulated/0/Download/Unifycloud_Download',
            appLockEnabled: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;

      // Hub shows categories (not inline settings controls)
      expect(find.byKey(const ValueKey('settings_category_files')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings_long_press_dropdown')), findsNothing);

      // Open Files sub-screen -> stacked long-press dropdown
      await tester.tap(find.byKey(const ValueKey('settings_category_files')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSubScreen), findsOneWidget);

      final longPressTitle = find.text(l10n.longPressActionTitle);
      final longPressDropdown =
          find.byKey(const ValueKey('settings_long_press_dropdown'));
      await tester.ensureVisible(longPressDropdown);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(longPressDropdown).dy,
        greaterThan(tester.getBottomLeft(longPressTitle).dy),
      );

      // Back to Settings hub
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSubScreen), findsNothing);

      // Open Storage sub-screen -> stacked download button and prefetch dropdown
      await tester.tap(find.byKey(const ValueKey('settings_category_storage')));
      await tester.pumpAndSettle();

      final downloadTitle = find.text(l10n.defaultDownloadFolder);
      final downloadPath = find.text('/storage/emulated/0/Download/Unifycloud_Download');
      final changeBtn = find.text(l10n.change);
      expect(downloadTitle, findsOneWidget);
      expect(downloadPath, findsOneWidget);
      expect(
        tester.getTopLeft(changeBtn).dy,
        greaterThan(tester.getBottomLeft(downloadPath).dy),
      );

      final prefetchDropdown =
          find.byKey(const ValueKey('settings_navigation_prefetch_dropdown'));
      await tester.ensureVisible(prefetchDropdown);
      await tester.pumpAndSettle();
      final prefetchTitle = find.text(l10n.navigationPrefetchTitle);
      expect(
        tester.getTopLeft(prefetchDropdown).dy,
        greaterThan(tester.getBottomLeft(prefetchTitle).dy),
      );

      // Back to hub -> open Security sub-screen -> stacked auto-lock dropdown
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      final securityCat = find.byKey(const ValueKey('settings_category_security'));
      await tester.ensureVisible(securityCat);
      await tester.pumpAndSettle();
      await tester.tap(securityCat);
      await tester.pumpAndSettle();

      final autoLockDropdown = find.text(l10n.lockImmediately);
      await tester.ensureVisible(autoLockDropdown);
      await tester.pumpAndSettle();
      final autoLockTitle = find.text(l10n.autoLock);
      expect(
        tester.getTopLeft(autoLockDropdown).dy,
        greaterThan(tester.getBottomLeft(autoLockTitle).dy),
      );
    });

    testWidgets(
        'Preload subfolders dropdown persists Off / Balanced / Aggressive mode',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySecureStorage();
      await tester.pumpWidget(
        createSettingsApp(storage: storage),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      final l10n =
          AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;

      expect(
        container.read(settingsProvider).navigationPrefetchMode,
        NavigationPrefetchMode.balanced,
      );

      await tester.tap(find.byKey(const ValueKey('settings_category_storage')));
      await tester.pumpAndSettle();

      final dropdown =
          find.byKey(const ValueKey('settings_navigation_prefetch_dropdown'));
      await tester.tap(dropdown);
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.prefetchModeAggressive).last);
      await tester.pumpAndSettle();

      expect(
        container.read(settingsProvider).navigationPrefetchMode,
        NavigationPrefetchMode.aggressive,
      );
      expect(
        jsonDecode(storage.data[SettingsNotifier.settingsStorageKey]!)['navigation_prefetch_mode'],
        'aggressive',
      );
    });

    test('AppSettings preview cache policy serializes and clamps bounds cleanly', () {
      const defaults = AppSettings();
      expect(defaults.previewCacheEvictionMode, PreviewCacheEvictionMode.size);
      expect(defaults.previewCacheMaxAgeHours, 24);
      expect(defaults.previewCacheMaxSizeMb, 250);

      final custom = const AppSettings().copyWith(
        previewCacheEvictionMode: PreviewCacheEvictionMode.time,
        previewCacheMaxAgeHours: 48,
        previewCacheMaxSizeMb: 512,
      );
      final restored = AppSettings.fromJson(custom.toJson());
      expect(restored, equals(custom));

      // Out-of-bounds values in JSON are safely clamped
      final clamped = AppSettings.fromJson({
        'preview_cache_eviction_mode': 'time',
        'preview_cache_max_age_hours': 99999,
        'preview_cache_max_size_mb': 1,
      });
      expect(clamped.previewCacheMaxAgeHours, AppSettings.maxPreviewCacheAgeHours);
      expect(clamped.previewCacheMaxSizeMb, AppSettings.minPreviewCacheSizeMb);
    });

    testWidgets(
        'Preview Cache Policy lets user toggle Time vs Size trigger, set custom quantity, and clear cache',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySecureStorage();
      final fileOpener = _FakeFileOpenerService();
      await tester.pumpWidget(
        createSettingsApp(storage: storage, fileOpener: fileOpener),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      final l10n =
          AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;

      await tester.tap(find.byKey(const ValueKey('settings_category_storage')));
      await tester.pumpAndSettle();

      final modeSegmented =
          find.byKey(const ValueKey('settings_preview_cache_mode_segmented'));

      // Default mode is Size (250 MB)
      expect(
        container.read(settingsProvider).previewCacheEvictionMode,
        PreviewCacheEvictionMode.size,
      );
      expect(
        find.byKey(const ValueKey('settings_preview_cache_size_dropdown')),
        findsOneWidget,
      );

      // Select Custom... size -> invalid value shows error, valid value persists
      final sizeDropdown =
          find.byKey(const ValueKey('settings_preview_cache_size_dropdown'));
      await tester.tap(sizeDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.previewCacheCustomOption).last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('settings_preview_cache_custom_input')),
        '5',
      );
      await tester.tap(
        find.byKey(const ValueKey('settings_preview_cache_custom_save')),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.previewCacheCustomSizeError), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('settings_preview_cache_custom_input')),
        '750',
      );
      await tester.tap(
        find.byKey(const ValueKey('settings_preview_cache_custom_save')),
      );
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).previewCacheMaxSizeMb, 750);

      // Switch to Time period mode and pick 72h (3 days) preset
      await tester.ensureVisible(modeSegmented);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.previewCacheTriggerTime));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).previewCacheEvictionMode,
        PreviewCacheEvictionMode.time,
      );
      final ageDropdown =
          find.byKey(const ValueKey('settings_preview_cache_age_dropdown'));
      await tester.tap(ageDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.previewCacheDaysValue(3)).last);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).previewCacheMaxAgeHours, 72);

      // Tap Clear cache button -> shows confirmation SnackBar
      final clearBtn =
          find.byKey(const ValueKey('settings_clear_preview_cache_button'));
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      expect(fileOpener.clearRegularPreviewsCalls, 1);
      expect(find.text(l10n.previewCacheClearedFeedback), findsOneWidget);
    });

    test('filterSettingsSearchEntries matches multi-token queries across locales and respects platform', () {
      final en = resolveAppLocalizations(const Locale('en'));
      final it = resolveAppLocalizations(const Locale('it'));

      final desktopEntries = buildSettingsSearchEntries(en, isDesktopOverride: true);
      final mobileEntries = buildSettingsSearchEntries(en, isDesktopOverride: false);

      expect(desktopEntries.any((e) => e.section == SettingsSection.desktop), isTrue);
      expect(mobileEntries.any((e) => e.section == SettingsSection.desktop), isFalse);

      final liberapayMatches = filterSettingsSearchEntries(desktopEntries, 'liberapay');
      expect(liberapayMatches.map((e) => e.section), contains(SettingsSection.about));

      final emailMatches = filterSettingsSearchEntries(desktopEntries, 'email');
      expect(emailMatches.map((e) => e.id), contains('feedback'));
      expect(emailMatches.map((e) => e.section), contains(SettingsSection.about));

      final featureMatches = filterSettingsSearchEntries(desktopEntries, 'feature');
      expect(featureMatches.map((e) => e.id), contains('feedback'));

      final cacheMatches = filterSettingsSearchEntries(desktopEntries, 'preview cache');
      expect(cacheMatches.map((e) => e.section), contains(SettingsSection.storage));

      final italianEntries = buildSettingsSearchEntries(it, isDesktopOverride: true);
      final pinMatches = filterSettingsSearchEntries(italianEntries, 'biometria');
      expect(pinMatches.map((e) => e.section), contains(SettingsSection.security));

      expect(filterSettingsSearchEntries(desktopEntries, '   '), isEmpty);
      expect(filterSettingsSearchEntries(desktopEntries, 'zzzz_no_match'), isEmpty);
    });

    testWidgets(
        'Settings live search filters results and jumps to matching sub-screen on both narrow and wide viewports',
        (tester) async {
      // Narrow viewport: search jumps into pushed SettingsSubScreen
      await tester.binding.setSurfaceSize(const Size(420, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(createSettingsApp());
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(tester.element(find.byType(SettingsScreen)))!;
      final searchField = find.byKey(const ValueKey('settings_search_field'));

      await tester.enterText(searchField, 'zzznomatch');
      await tester.pumpAndSettle();
      expect(find.text(l10n.settingsSearchEmpty), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings_search_clear_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings_category_appearance')), findsOneWidget);

      await tester.enterText(searchField, 'liberapay');
      await tester.pumpAndSettle();
      final aboutResult = find.byKey(const ValueKey('settings_search_result_about'));
      expect(aboutResult, findsOneWidget);

      await tester.tap(aboutResult);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSubScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('about_donate_button')), findsOneWidget);

      // Wide viewport: search jumps directly in the right detail pane
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.binding.setSurfaceSize(const Size(1080, 820));
      await tester.pumpAndSettle();

      await tester.enterText(searchField, 'preview cache');
      await tester.pumpAndSettle();
      final cacheResult =
          find.byKey(const ValueKey('settings_search_result_preview_cache'));
      expect(cacheResult, findsOneWidget);

      await tester.tap(cacheResult);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSubScreen), findsNothing);
      expect(
        find.byKey(const ValueKey('settings_clear_preview_cache_button')),
        findsOneWidget,
      );
    });
  });
}
