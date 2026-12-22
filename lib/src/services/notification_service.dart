import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../l10n/l10n_extension.dart';
import '../models/transfer_models.dart';
import 'bug_report_service.dart';

/// Callback signature invoked when a user taps on a local notification.
typedef NotificationTapCallback = void Function(String? payload);

/// Abstraction over platform local notifications so logic can be unit tested.
abstract class NotificationBackend {
  Future<bool> initialize({NotificationTapCallback? onNotificationTap});
  Future<bool> requestPermissions();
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
  });
  Future<void> cancel(int id);
}

class _FlutterLocalNotificationBackend implements NotificationBackend {
  static const String androidSmallIcon = '@drawable/ic_stat_unifycloud';
  static const String androidLargeIcon = '@drawable/ic_notif_unifycloud_large';
  static const Color androidAccentColor = Color(0xFF00A8C6);

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  @override
  Future<bool> initialize({NotificationTapCallback? onNotificationTap}) async {
    if (_initialized) return true;
    const androidInit = AndroidInitializationSettings(androidSmallIcon);
    const darwinInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const linuxInit = LinuxInitializationSettings(
      defaultActionName: 'Open UnifyCloud',
    );
    const windowsInit = WindowsInitializationSettings(
      appName: 'UnifyCloud',
      appUserModelId: 'dev.leonardobani.unifycloud',
      guid: '8f1b8a5a-0d22-4c88-8b2d-61b2f3a8e101',
    );
    const settings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
      macOS: darwinInit,
      linux: linuxInit,
      windows: windowsInit,
    );

    final ok = await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (details) {
        onNotificationTap?.call(details.payload);
      },
    );
    _initialized = ok ?? true;
    return _initialized;
  }

  @override
  Future<bool> requestPermissions() async {
    if (kIsWeb) return false;
    if (Platform.isAndroid) {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await androidImpl?.requestNotificationsPermission();
      return granted ?? false;
    }
    if (Platform.isIOS) {
      final iosImpl = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      final granted = await iosImpl?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }
    if (Platform.isMacOS) {
      final macImpl = _plugin.resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin>();
      final granted = await macImpl?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }
    return true;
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
  }) async {
    final importance = highPriority
        ? Importance.high
        : (silent ? Importance.low : Importance.defaultImportance);
    final priority = highPriority
        ? Priority.high
        : (silent ? Priority.low : Priority.defaultPriority);

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      icon: androidSmallIcon,
      largeIcon: const DrawableResourceAndroidBitmap(androidLargeIcon),
      color: androidAccentColor,
      importance: importance,
      priority: priority,
      ongoing: ongoing,
      autoCancel: autoCancel,
      onlyAlertOnce: ongoing || silent,
      silent: silent,
      showProgress: progress != null || indeterminate,
      maxProgress: maxProgress,
      progress: progress ?? 0,
      indeterminate: indeterminate,
    );
    final darwinDetails = DarwinNotificationDetails(
      presentAlert: !silent,
      presentSound: !silent,
    );
    final linuxDetails = LinuxNotificationDetails(
      urgency: highPriority
          ? LinuxNotificationUrgency.critical
          : (silent
              ? LinuxNotificationUrgency.low
              : LinuxNotificationUrgency.normal),
    );
    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
      linux: linuxDetails,
    );

    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
      payload: payload,
    );
  }

  @override
  Future<void> cancel(int id) async {
    await _plugin.cancel(id: id);
  }
}

class _NoopNotificationBackend implements NotificationBackend {
  const _NoopNotificationBackend();

  @override
  Future<bool> initialize({NotificationTapCallback? onNotificationTap}) async =>
      true;

  @override
  Future<bool> requestPermissions() async => false;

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

/// Riverpod provider exposing [AppNotificationService].
final appNotificationServiceProvider = Provider<AppNotificationService>((ref) {
  return AppNotificationService(
    bugReports: ref.read(bugReportServiceProvider),
  );
});

/// Coordinates upload/download progress, completion, and critical error notifications
/// across Android, iOS, and desktop platforms.
class AppNotificationService {
  AppNotificationService({
    NotificationBackend? backend,
    BugReportService? bugReports,
    DateTime Function()? clock,
    @visibleForTesting this.isSupportedOverride,
  })  : _hasCustomBackend = backend != null,
        _backend = backend ??
            ((!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST'))
                ? const _NoopNotificationBackend()
                : _FlutterLocalNotificationBackend()),
        _bugReports = bugReports ?? BugReportService(),
        _clock = clock ?? DateTime.now;

  /// Matches Android foreground service notification ID so Android merges updates cleanly.
  static const int transferProgressNotificationId = 9876;
  static const int transferCompletedNotificationId = 9877;
  static const int syncProgressNotificationId = 9878;
  static const int syncCompletedNotificationId = 9879;
  static const String transferProgressChannelId = 'unifycloud_transfers';
  static const String transferResultsChannelId = 'unifycloud_transfer_results';
  static const String syncChannelId = 'unifycloud_sync';
  static const String criticalErrorChannelId = 'unifycloud_errors';

  static const String transferPayload = 'open_transfers';
  static const String syncPayload = 'open_sync';
  static const String homePayload = 'open_home';
  static const String gitlabPayloadPrefix = 'gitlab_issue:';

  final bool _hasCustomBackend;
  final NotificationBackend _backend;
  final BugReportService _bugReports;
  final DateTime Function() _clock;
  @visibleForTesting
  final bool? isSupportedOverride;

  bool _isInitialized = false;
  bool _permissionRequested = false;
  bool _permissionGranted = false;
  DateTime? _lastProgressAt;
  String? _lastProgressSignature;
  DateTime? _lastSyncProgressAt;
  String? _lastSyncSignature;
  final Map<String, DateTime> _recentErrorTimes = {};
  int _nextErrorNotificationId = 9900;

  bool get isInitialized => _isInitialized;

  bool get isSupported {
    if (isSupportedOverride != null) return isSupportedOverride!;
    if (kIsWeb) return false;
    if (!_hasCustomBackend &&
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return false;
    }
    return Platform.isAndroid ||
        Platform.isIOS ||
        Platform.isLinux ||
        Platform.isMacOS ||
        Platform.isWindows;
  }

  /// Initializes notification channels and registers tap-response handler.
  Future<bool> initialize({NotificationTapCallback? onNotificationTap}) async {
    if (!isSupported) {
      _isInitialized = true;
      return true;
    }
    try {
      _isInitialized = await _backend.initialize(
        onNotificationTap: onNotificationTap,
      );
      return _isInitialized;
    } catch (e) {
      debugPrint('[AppNotificationService] Initialization failed: $e');
      return false;
    }
  }

  /// Requests runtime OS notification permission (notably Android 13+) once per
  /// session unless [force] is `true` (e.g. when explicitly requested from an
  /// interactive button).
  Future<bool> requestPermissionsIfNeeded({bool force = false}) async {
    if (!isSupported) return false;
    if (_permissionRequested && !force) return _permissionGranted;
    _permissionRequested = true;
    try {
      _permissionGranted = await _backend.requestPermissions();
      return _permissionGranted;
    } catch (e) {
      debugPrint('[AppNotificationService] Permission request failed: $e');
      return false;
    }
  }

  /// Shows or updates a persistent, silent progress notification for active transfers.
  Future<void> showTransferProgress({
    required List<TransferJob> activeJobs,
    required String formattedSpeed,
    required int averagePercentage,
    Locale? locale,
  }) async {
    if (!isSupported || activeJobs.isEmpty) return;
    if (!_isInitialized) {
      await initialize();
    }

    final signature = '${activeJobs.length}';
    final now = _clock();
    final elapsed = _lastProgressAt == null
        ? const Duration(seconds: 10)
        : now.difference(_lastProgressAt!);
    if (_lastProgressSignature == signature &&
        elapsed < const Duration(milliseconds: 900)) {
      return;
    }
    _lastProgressAt = now;
    _lastProgressSignature = signature;

    final l10n = resolveAppLocalizations(locale);
    final title = buildTransferProgressTitle(activeJobs.length, l10n);
    final pct = averagePercentage.clamp(0, 100);
    final body = l10n.bgNotificationProgressContent(formattedSpeed, pct);

    try {
      await _backend.show(
        id: transferProgressNotificationId,
        title: title,
        body: body,
        channelId: transferProgressChannelId,
        channelName: l10n.notifChannelTransfersName,
        channelDescription: l10n.notifChannelTransfersDesc,
        ongoing: true,
        autoCancel: false,
        silent: true,
        progress: pct > 0 ? pct : null,
        indeterminate: pct <= 0,
        payload: transferPayload,
      );
    } catch (e) {
      debugPrint('[AppNotificationService] Failed to post transfer progress: $e');
    }
  }

  /// Clears any persistent active-transfer notification.
  Future<void> cancelTransferProgress() async {
    _lastProgressAt = null;
    _lastProgressSignature = null;
    if (!isSupported) return;
    try {
      await _backend.cancel(transferProgressNotificationId);
    } catch (e) {
      debugPrint('[AppNotificationService] Failed to cancel progress: $e');
    }
  }

  /// Shows a completion notification when uploaded/downloaded jobs finish cleanly.
  Future<void> showTransferCompleted({
    required List<TransferJob> completedJobs,
    Locale? locale,
  }) async {
    if (!isSupported || completedJobs.isEmpty) return;
    if (!_isInitialized) {
      await initialize();
    }

    final l10n = resolveAppLocalizations(locale);
    final uploads = completedJobs.where((j) => j.isUpload).toList();
    final downloads = completedJobs.where((j) => j.isDownload).toList();

    final String title;
    if (uploads.isNotEmpty && downloads.isEmpty) {
      title = uploads.length == 1
          ? l10n.notifUploadCompletedSingle(_displayFileName(uploads.first))
          : l10n.notifUploadCompletedMultiple(uploads.length);
    } else if (downloads.isNotEmpty && uploads.isEmpty) {
      title = downloads.length == 1
          ? l10n.notifDownloadCompletedSingle(_displayFileName(downloads.first))
          : l10n.notifDownloadCompletedMultiple(downloads.length);
    } else {
      title = l10n.notifTransfersCompletedSummary(completedJobs.length);
    }

    try {
      await _backend.show(
        id: transferCompletedNotificationId,
        title: title,
        body: l10n.bgNotificationIdleContent,
        channelId: transferResultsChannelId,
        channelName: l10n.notifChannelResultsName,
        channelDescription: l10n.notifChannelResultsDesc,
        payload: transferPayload,
      );
    } catch (e) {
      debugPrint('[AppNotificationService] Failed to post completion: $e');
    }
  }

  /// Shows or updates a persistent, silent progress notification for an active sync rule.
  Future<void> showSyncProgress({
    required String ruleName,
    required int percentage,
    required String formattedSpeed,
    Locale? locale,
  }) async {
    if (!isSupported) return;
    if (!_isInitialized) {
      await initialize();
    }

    final now = _clock();
    final elapsed = _lastSyncProgressAt == null
        ? const Duration(seconds: 10)
        : now.difference(_lastSyncProgressAt!);
    if (_lastSyncSignature == ruleName &&
        elapsed < const Duration(milliseconds: 900)) {
      return;
    }
    _lastSyncProgressAt = now;
    _lastSyncSignature = ruleName;

    final l10n = resolveAppLocalizations(locale);
    final pct = percentage.clamp(0, 100);
    final title = l10n.notifSyncInProgressTitle(ruleName);
    final body = l10n.bgNotificationProgressContent(formattedSpeed, pct);

    try {
      await _backend.show(
        id: syncProgressNotificationId,
        title: title,
        body: body,
        channelId: syncChannelId,
        channelName: l10n.notifChannelSyncName,
        channelDescription: l10n.notifChannelSyncDesc,
        ongoing: true,
        autoCancel: false,
        silent: true,
        progress: pct > 0 ? pct : null,
        indeterminate: pct <= 0,
        payload: syncPayload,
      );
    } catch (e) {
      debugPrint('[AppNotificationService] Failed to post sync progress: $e');
    }
  }

  /// Clears any persistent active-sync notification.
  Future<void> cancelSyncProgress() async {
    _lastSyncProgressAt = null;
    _lastSyncSignature = null;
    if (!isSupported) return;
    try {
      await _backend.cancel(syncProgressNotificationId);
    } catch (e) {
      debugPrint('[AppNotificationService] Failed to cancel sync progress: $e');
    }
  }

  /// Shows a completion notification when a manual or scheduled sync finishes cleanly.
  Future<void> showSyncCompleted({
    required String ruleName,
    Locale? locale,
  }) async {
    if (!isSupported) return;
    if (!_isInitialized) {
      await initialize();
    }

    final l10n = resolveAppLocalizations(locale);
    try {
      await _backend.show(
        id: syncCompletedNotificationId,
        title: l10n.notifSyncCompletedTitle(ruleName),
        body: l10n.bgNotificationIdleContent,
        channelId: syncChannelId,
        channelName: l10n.notifChannelSyncName,
        channelDescription: l10n.notifChannelSyncDesc,
        payload: syncPayload,
      );
    } catch (e) {
      debugPrint('[AppNotificationService] Failed to post sync completion: $e');
    }
  }

  /// Notifies the user when a cloud remote's OAuth session expires or requires sign-in.
  Future<void> notifyAuthExpired({
    required String remoteName,
    Locale? locale,
  }) async {
    if (!isSupported) return;
    if (!_isInitialized) {
      await initialize();
    }

    final dedupKey = 'AuthExpired:$remoteName';
    final now = _clock();
    final prev = _recentErrorTimes[dedupKey];
    if (prev != null && now.difference(prev) < const Duration(seconds: 60)) {
      return;
    }
    _recentErrorTimes[dedupKey] = now;
    if (_recentErrorTimes.length > 30) {
      _recentErrorTimes.remove(_recentErrorTimes.keys.first);
    }

    final l10n = resolveAppLocalizations(locale);
    final notifId = _nextErrorNotificationId++;
    if (_nextErrorNotificationId > 9949) {
      _nextErrorNotificationId = 9900;
    }

    try {
      await _backend.show(
        id: notifId,
        title: l10n.notifAuthExpiredTitle(remoteName),
        body: l10n.notifAuthExpiredBody,
        channelId: criticalErrorChannelId,
        channelName: l10n.notifChannelErrorsName,
        channelDescription: l10n.notifChannelErrorsDesc,
        highPriority: true,
        payload: homePayload,
      );
    } catch (e) {
      debugPrint('[AppNotificationService] Failed to post auth expired alert: $e');
    }
  }

  /// Shows an error notification; for big/unexpected errors registers a GitLab report payload.
  Future<void> notifyError({
    required String title,
    required Object error,
    String source = 'UnifyCloud',
    StackTrace? stackTrace,
    bool forceGitLabReport = false,
    String? fallbackPayload,
    Locale? locale,
  }) async {
    if (!isSupported) return;
    if (!_isInitialized) {
      await initialize();
    }

    final sanitized = BugReportService.sanitizeDiagnostics(error.toString());
    final dedupKey = '$source:$sanitized';
    final now = _clock();
    final prev = _recentErrorTimes[dedupKey];
    if (prev != null && now.difference(prev) < const Duration(seconds: 60)) {
      return;
    }
    _recentErrorTimes[dedupKey] = now;
    if (_recentErrorTimes.length > 30) {
      _recentErrorTimes.remove(_recentErrorTimes.keys.first);
    }

    final l10n = resolveAppLocalizations(locale);
    final isReportable = forceGitLabReport || BugReportService.isBigError(error);
    String? payload;
    var body = sanitized.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (body.length > 140) {
      body = '${body.substring(0, 140)}...';
    }

    if (isReportable) {
      final report = _bugReports.registerReport(
        title: title,
        error: error,
        source: source,
        stackTrace: stackTrace,
      );
      payload = '$gitlabPayloadPrefix${report.id}';
      body = '${l10n.notifTapToReportIssue} • $body';
    } else {
      payload = fallbackPayload ?? transferPayload;
    }

    final notifId = _nextErrorNotificationId++;
    if (_nextErrorNotificationId > 9949) {
      _nextErrorNotificationId = 9900;
    }

    try {
      await _backend.show(
        id: notifId,
        title: title,
        body: body,
        channelId: criticalErrorChannelId,
        channelName: l10n.notifChannelErrorsName,
        channelDescription: l10n.notifChannelErrorsDesc,
        highPriority: true,
        payload: payload,
      );
    } catch (e) {
      debugPrint('[AppNotificationService] Failed to post error notification: $e');
    }
  }

  /// Stable count-based progress title so updates never flicker between filenames.
  static String buildTransferProgressTitle(
    int activeCount,
    AppLocalizations l10n,
  ) {
    return '${l10n.appTitle}: ${l10n.activeTransfersCount(activeCount)}';
  }

  String _displayFileName(TransferJob job) {
    final name = job.fileName;
    if (name.isNotEmpty) return name;
    return p.posix.basename(job.srcPath.isNotEmpty ? job.srcPath : job.dstPath);
  }
}
