import 'dart:async';
import 'dart:ui';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/l10n_extension.dart';
import 'src/providers/app_lock_provider.dart';
import 'src/providers/settings_provider.dart';
import 'src/providers/sync_provider.dart';
import 'src/router/app_router.dart';
import 'src/services/background_service.dart';
import 'src/services/bug_report_service.dart';
import 'src/services/cloud_link_service.dart';
import 'src/services/desktop_autostart_service.dart';
import 'src/services/file_opener_service.dart';
import 'src/services/linux_tray_ipc_client.dart';
import 'src/services/memory_pressure_service.dart';
import 'src/services/notification_service.dart';
import 'src/services/quick_guide_service.dart';
import 'src/services/rclone_service.dart';
import 'src/services/secure_config_service.dart';
import 'src/services/tray_service.dart';
import 'src/ui/theme/app_theme.dart';
import 'src/ui/widgets/app_lock_gate.dart';
import 'src/ui/widgets/desktop_window_shell.dart';
import 'src/ui/widgets/transfer_panel.dart';
import 'src/utils/token_utils.dart';

void main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();

  final syncOnce = args.contains('--sync-once');
  final startHidden =
      syncOnce || args.contains('--background') || args.contains('--minimized');
  final supervisorClient = createTraySupervisorClient(args: args);

  // Load persisted settings synchronously before building UI so App Lock engages immediately
  final storage = SecureConfigService.defaultStorage;
  final autostartService = DesktopAutostartService();
  final initialSettings = await SettingsNotifier.loadPersistedSettings(
    storage,
    autostartService: autostartService,
  );

  // Initialize background services (Android foreground & iOS background tasks)
  final backgroundService = AppBackgroundService();
  await backgroundService.initialize(locale: initialSettings.locale);

  // Initialize native Rclone engine and secure configuration bootstrapping
  final rclone = RcloneService();
  final secureConfig = SecureConfigService(storage);

  // Always initialize native Rclone engine first (enables copy_links and memory mode)
  (Object error, StackTrace stack)? startupError;
  try {
    await rclone.init();
  } catch (e, stack) {
    debugPrint('[Main] Rclone initialization failed: $e');
    startupError = (e, stack);
  }

  var hasSavedConfig = false;
  try {
    final savedConfig = await secureConfig.loadEncryptedConfig();
    if (savedConfig != null && savedConfig.trim().isNotEmpty) {
      hasSavedConfig = true;
      // Auto-heal any malformed token lines from previous versions
      final sanitized = TokenUtils.sanitizeIniConfig(savedConfig);
      if (sanitized != savedConfig) {
        await secureConfig.saveEncryptedConfig(sanitized);
      }
      // Decrypted configuration injected exclusively into RAM memory
      await rclone.loadConfigInMemory(sanitized);
    }
  } catch (e, stack) {
    debugPrint('[Main] Failed to load secure config: $e');
    startupError ??= (e, stack);
  }

  try {
    await rclone.setManagedTrashEnabled(initialSettings.managedTrashEnabled);
  } catch (e) {
    debugPrint('[Main] Failed to sync managed trash setting: $e');
  }

  final shouldShowQuickGuide = !startHidden &&
      await QuickGuideService.shouldShowOnStartup(
        storage,
        hasSavedConfig: hasSavedConfig,
      );

  final container = ProviderContainer(
    overrides: [
      settingsStorageProvider.overrideWithValue(storage),
      settingsProvider.overrideWith(() => SettingsNotifier(initialSettings)),
      quickGuidePendingProvider.overrideWith(
        () => QuickGuidePendingNotifier(shouldShowQuickGuide),
      ),
      desktopAutostartServiceProvider.overrideWithValue(autostartService),
      rcloneServiceProvider.overrideWith((ref) {
        ref.onDispose(rclone.dispose);
        return rclone;
      }),
      secureConfigServiceProvider.overrideWithValue(secureConfig),
      appBackgroundServiceProvider.overrideWithValue(backgroundService),
      if (supervisorClient != null)
        trayServiceProvider.overrideWith((ref) {
          final service = TrayService(ref, supervisorClient: supervisorClient);
          ref.listen<String>(
            settingsProvider.select((s) => s.language),
            (previous, next) => service.refreshStatus(),
          );
          ref.listen<bool>(
            settingsProvider.select((s) => s.useCustomTitleBar),
            (previous, next) {
              if (previous != next && service.isInitialized) {
                unawaited(service.applyTitleBarStyle(useCustomTitleBar: next));
              }
            },
          );
          ref.listen<bool>(
            settingsProvider.select((s) => s.minimizeToTray),
            (previous, next) {
              if (previous != next && service.isInitialized) {
                unawaited(service.refreshStatus(forcePush: true));
              }
            },
          );
          ref.onDispose(service.dispose);
          return service;
        }),
    ],
  );

  // Enforce tighter mobile image cache limits and trim caches on background/memory pressure.
  container.read(memoryPressureServiceProvider).initialize();

  // Wipe any leftover decrypted Crypt vault previews from a prior crash and
  // enforce the user's configured regular preview cache eviction policy.
  final fileOpener = container.read(fileOpenerServiceProvider);
  unawaited(fileOpener.clearVaultPreviews());
  unawaited(fileOpener.enforcePreviewCachePolicy());

  // Initialize local notifications & wire tap-response routing
  final notificationService = container.read(appNotificationServiceProvider);
  await notificationService.initialize(
    onNotificationTap: (payload) {
      // Never navigate or present dialogs while App Lock is engaged.
      if (container.read(appLockProvider).isLocked) return;
      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null || payload == null) return;
      if (payload.startsWith(AppNotificationService.gitlabPayloadPrefix)) {
        final reportId =
            payload.substring(AppNotificationService.gitlabPayloadPrefix.length);
        final report = container.read(bugReportServiceProvider).getReport(reportId);
        if (report != null) {
          unawaited(BugReportService.showGitLabIssueDialog(ctx, report));
        }
      } else if (payload == AppNotificationService.transferPayload) {
        unawaited(
          showModalBottomSheet<void>(
            context: ctx,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => const TransferSheet(),
          ),
        );
      } else if (payload == AppNotificationService.syncPayload) {
        appRouter.go('/sync');
      } else if (payload == AppNotificationService.homePayload) {
        appRouter.go('/');
      }
    },
  );

  // Eagerly start SyncNotifier so crashed/interrupted rules self-heal at launch
  // and scheduled sync rules run even before opening the Sync tab.
  container.read(syncProvider);

  if (startupError != null && initialSettings.errorNotificationsEnabled) {
    final l10n = resolveAppLocalizations(initialSettings.locale);
    unawaited(
      notificationService.notifyError(
        title: l10n.startupErrorNotificationTitle,
        error: startupError.$1,
        source: 'Startup',
        stackTrace: startupError.$2,
        forceGitLabReport: true,
        locale: initialSettings.locale,
      ),
    );
  }

  // Hook uncaught Flutter & platform exceptions to post critical error alerts
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    previousOnError?.call(details);
    final currentSettings = container.read(settingsProvider);
    if (currentSettings.errorNotificationsEnabled &&
        BugReportService.isBigError(details.exception)) {
      final l10n = resolveAppLocalizations(currentSettings.locale);
      unawaited(
        notificationService.notifyError(
          title: l10n.criticalErrorNotificationTitle,
          error: details.exception,
          source: 'FlutterRuntime',
          stackTrace: details.stack,
          locale: currentSettings.locale,
        ),
      );
    }
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[Main] Uncaught platform error: $error');
    final currentSettings = container.read(settingsProvider);
    if (currentSettings.errorNotificationsEnabled &&
        BugReportService.isBigError(error)) {
      final l10n = resolveAppLocalizations(currentSettings.locale);
      unawaited(
        notificationService.notifyError(
          title: l10n.criticalErrorNotificationTitle,
          error: error,
          source: 'PlatformRuntime',
          stackTrace: stack,
          locale: currentSettings.locale,
        ),
      );
    }
    return true;
  };

  // Initialize desktop system tray and window lifecycle
  final trayService = container.read(trayServiceProvider);
  final uiActive = ValueNotifier<bool>(!syncOnce);
  Future<void> cleanupBeforeExit() async {
    try {
      await container.read(syncProvider.notifier).flushPendingPersistence();
    } catch (_) {}
    await fileOpener.clearVaultPreviews();
    container.dispose();
  }

  trayService.onBeforeQuit = cleanupBeforeExit;
  trayService.onBeforeHibernate = cleanupBeforeExit;
  trayService.onShowWindowRequested = () {
    uiActive.value = true;
  };
  trayService.onOpenUrlRequested = (url) {
    uiActive.value = true;
    container.read(pendingCloudLinkProvider.notifier).enqueue(url);
  };
  if (trayService.isSupported) {
    await trayService.initialize(startHidden: startHidden);
  }

  // Listen for incoming cloud deep links (Android ACTION_VIEW/ACTION_SEND,
  // Linux GApplication::open, and desktop CLI URL args).
  final cloudLinkService = container.read(cloudLinkServiceProvider);
  await cloudLinkService.initialize(
    startupArgs: args,
    onLinkReceived: (url) {
      container.read(pendingCloudLinkProvider.notifier).enqueue(url);
    },
  );

  if (syncOnce && trayService.isSupervised) {
    unawaited(() async {
      try {
        await container.read(syncProvider.notifier).runDueRulesOnce();
      } catch (e) {
        debugPrint('[Main] sync-once execution failed: $e');
      }
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!uiActive.value &&
          trayService.activeTransfers == 0 &&
          trayService.activeSyncs == 0) {
        await trayService.hibernateToTray();
      }
    }());
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: ValueListenableBuilder<bool>(
        valueListenable: uiActive,
        builder: (context, active, _) =>
            active ? const UnifyCloudApp() : const SizedBox.shrink(),
      ),
    ),
  );
}

/// Root widget for the UnifyCloud application.
class UnifyCloudApp extends ConsumerWidget {
  const UnifyCloudApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (themePreset, themeMode, locale) = ref.watch(
      settingsProvider.select((s) => (s.themePreset, s.themeMode, s.locale)),
    );

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        return MaterialApp.router(
          title: 'UnifyCloud',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.buildTheme(
            preset: themePreset,
            brightness: Brightness.light,
            dynamicColorScheme: lightDynamic,
          ),
          darkTheme: AppTheme.buildTheme(
            preset: themePreset,
            brightness: Brightness.dark,
            dynamicColorScheme: darkDynamic,
          ),
          themeMode: themeMode,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          localeResolutionCallback: (locale, supportedLocales) {
            if (locale != null) {
              for (final supported in supportedLocales) {
                if (supported.languageCode == locale.languageCode) {
                  return supported;
                }
              }
            }
            return const Locale('en');
          },
          routerConfig: appRouter,
          builder: (context, child) => DesktopWindowShell(
            child: AppLockGate(child: child ?? const SizedBox.shrink()),
          ),
        );
      },
    );
  }
}
