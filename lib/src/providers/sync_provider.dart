import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../l10n/l10n_extension.dart';
import '../models/cloud_error.dart';
import '../models/device_mount.dart';
import '../models/sync_rule_model.dart';
import '../models/transfer_models.dart';
import '../services/background_service.dart';
import '../services/directory_cache_service.dart';
import '../services/notification_service.dart';
import '../services/rclone_service.dart';
import '../services/secure_config_service.dart';
import '../services/tray_service.dart';
import '../utils/token_utils.dart';
import 'cloud_accounts_provider.dart';
import 'device_mounts_provider.dart';
import 'file_explorer_provider.dart';
import 'settings_provider.dart';

/// Live in-memory transfer progress for actively running sync rules (keyed by rule ID).
final syncProgressProvider =
    NotifierProvider<SyncProgressNotifier, Map<String, TransferJob>>(
  SyncProgressNotifier.new,
);

/// Holds live progress metrics for active sync jobs without thrashing secure storage.
class SyncProgressNotifier extends Notifier<Map<String, TransferJob>> {
  @override
  Map<String, TransferJob> build() => const {};

  void setProgress(String ruleId, TransferJob job) {
    state = {...state, ruleId: job};
  }

  void clearProgress(String ruleId) {
    if (!state.containsKey(ruleId)) return;
    final next = Map<String, TransferJob>.from(state);
    next.remove(ruleId);
    state = next;
  }
}

/// Provider exposing the list of configured [SyncRule]s and sync operations.
final syncProvider =
    NotifierProvider<SyncNotifier, List<SyncRule>>(SyncNotifier.new);

/// Riverpod Notifier managing sync rules persistence, scheduling and execution.
class SyncNotifier extends Notifier<List<SyncRule>> {

  SyncNotifier([this._initialRules, this._bisyncWorkdirOverride]);
  static const String syncRulesStorageKey = 'unifycloud_sync_rules_v1';
  static const int _maxConsecutivePollFailures = 3;
  final List<SyncRule>? _initialRules;
  final String? _bisyncWorkdirOverride;
  Timer? _scheduleTimer;
  Future<void> _persistQueue = Future<void>.value();
  final Set<String> _activeSyncRuleIds = {};
  bool _isSyncingAll = false;
  bool _isCheckingSchedule = false;
  bool _hasLocalChanges = false;
  String? _lastSavedConfigHash;

  FlutterSecureStorage get _storage => ref.read(settingsStorageProvider);
  RcloneService get _rclone => ref.read(rcloneServiceProvider);

  @override
  List<SyncRule> build() {
    _activeSyncRuleIds.clear();
    _isSyncingAll = false;
    _isCheckingSchedule = false;
    _hasLocalChanges = false;
    ref.onDispose(() {
      _scheduleTimer?.cancel();
      _scheduleTimer = null;
    });

    final initial = _initialRules ?? const [];
    _persistQueue = _loadFromStorage().whenComplete(() {
      if (ref.mounted) {
        _syncSchedulerTimer();
      }
    });
    return initial;
  }

  bool get _hasScheduledEnabledRules => state.any(
        (r) => r.isEnabled && r.frequency != SyncFrequency.manual,
      );

  /// Earliest wall-clock timestamp when any enabled scheduled rule becomes due.
  DateTime? computeNextDueAt([DateTime? now]) {
    DateTime? earliest;
    for (final rule in state) {
      final due = rule.nextDueAt(now);
      if (due == null) continue;
      if (earliest == null || due.isBefore(earliest)) {
        earliest = due;
      }
    }
    return earliest;
  }

  /// Awaits completion of any queued sync-rule persistence writes.
  Future<void> flushPendingPersistence() => _persistQueue;

  /// Loads persisted rules, runs every currently due rule sequentially, flushes
  /// updated timestamps, and notifies the Linux tray supervisor of the next due time.
  Future<void> runDueRulesOnce() async {
    await _persistQueue;
    if (!ref.mounted) return;
    await _checkScheduledRules();
    if (!ref.mounted) return;
    await _persistQueue;
    _notifySupervisorNextSyncDue();
  }

  void _notifySupervisorNextSyncDue() {
    if (!ref.mounted) return;
    try {
      unawaited(
        ref.read(trayServiceProvider).updateNextSyncDue(computeNextDueAt()),
      );
    } catch (_) {}
  }

  void _syncSchedulerTimer() {
    if (!ref.mounted) return;
    _notifySupervisorNextSyncDue();
    if (_hasScheduledEnabledRules) {
      if (_scheduleTimer == null || !_scheduleTimer!.isActive) {
        // Checks every 30 seconds for scheduled rules that are due
        _scheduleTimer = Timer.periodic(const Duration(seconds: 30), (_) {
          _checkScheduledRules();
        });
      }
    } else {
      _scheduleTimer?.cancel();
      _scheduleTimer = null;
    }
  }

  Future<void> _checkScheduledRules() async {
    if (_isCheckingSchedule || _isSyncingAll) return;
    _isCheckingSchedule = true;
    try {
      final now = DateTime.now();
      final dueRuleIds = state
          .where((rule) => rule.isDue(now))
          .map((rule) => rule.id)
          .toList();
      for (final ruleId in dueRuleIds) {
        if (!ref.mounted) break;
        final current = state.where((r) => r.id == ruleId).firstOrNull;
        if (current != null && current.isDue(DateTime.now())) {
          await executeSync(ruleId);
        }
      }
    } finally {
      _isCheckingSchedule = false;
    }
  }

  Future<void> _loadFromStorage() async {
    try {
      final rawJson = await _storage.read(key: syncRulesStorageKey);
      if (!ref.mounted) return;
      if (rawJson == null || rawJson.trim().isEmpty) {
        return;
      }

      final decoded = jsonDecode(rawJson) as List<dynamic>;
      final loaded = decoded
          .map((item) => SyncRule.fromJson(item as Map<String, dynamic>))
          .toList();

      final settings = ref.read(settingsProvider);
      final l10n = resolveAppLocalizations(settings.locale);
      final healed = <SyncRule>[];
      final jobsToResume = <(SyncRule, String)>[];
      var didHeal = false;

      for (final rule in loaded) {
        if (_activeSyncRuleIds.contains(rule.id)) {
          final liveRule = state.where((r) => r.id == rule.id).firstOrNull;
          healed.add(liveRule ?? rule);
          continue;
        }
        if (rule.lastStatus == SyncStatus.inProgress) {
          TransferJob? liveJob;
          if (rule.activeJobId != null && rule.activeJobId!.isNotEmpty) {
            try {
              liveJob = await _rclone.getTransferProgress(rule.activeJobId!);
            } catch (_) {
              liveJob = null;
            }
          }

          if (liveJob != null && liveJob.isActive) {
            healed.add(rule);
            jobsToResume.add((rule, liveJob.id));
          } else {
            didHeal = true;
            healed.add(
              rule.copyWith(
                lastStatus: SyncStatus.failed,
                lastError: () => l10n.syncInterruptedByRestart,
                activeJobId: () => null,
              ),
            );
          }
        } else {
          healed.add(rule);
        }
      }

      if (!ref.mounted) return;
      if (_hasLocalChanges && state.isNotEmpty) {
        // Merge any concurrently added in-memory rules so startup load cannot clobber them.
        final loadedIds = healed.map((r) => r.id).toSet();
        for (final localRule in state) {
          if (!loadedIds.contains(localRule.id)) {
            healed.add(localRule);
          }
        }
      }
      state = healed;
      _syncSchedulerTimer();
      if (didHeal) {
        try {
          final jsonString =
              jsonEncode(healed.map((rule) => rule.toJson()).toList());
          await _storage.write(key: syncRulesStorageKey, value: jsonString);
        } catch (_) {}
      }

      for (final (rule, jobId) in jobsToResume) {
        if (!ref.mounted) break;
        _activeSyncRuleIds.add(rule.id);
        _updateSyncBackgroundService(ruleName: rule.name, locale: settings.locale);
        unawaited(_monitorJob(rule, jobId));
      }
    } catch (_) {
      // Keep initial or empty state on error
    }
  }

  Future<void> _persist(List<SyncRule> newRules) {
    _hasLocalChanges = true;
    state = newRules;
    _syncSchedulerTimer();
    final completer = Completer<void>();
    _persistQueue = _persistQueue.then((_) async {
      try {
        final jsonString =
            jsonEncode(newRules.map((rule) => rule.toJson()).toList());
        await _storage.write(key: syncRulesStorageKey, value: jsonString);
      } catch (_) {
        // Ignore storage write errors so UI/state never breaks
      } finally {
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });
    return completer.future;
  }

  void _setLiveProgress(String ruleId, TransferJob job) {
    if (!ref.mounted) return;
    try {
      ref.read(syncProgressProvider.notifier).setProgress(ruleId, job);
    } catch (_) {}
  }

  void _clearLiveProgress(String ruleId) {
    if (!ref.mounted) return;
    try {
      ref.read(syncProgressProvider.notifier).clearProgress(ruleId);
    } catch (_) {}
  }

  void _updateSyncBackgroundService({
    TransferJob? job,
    String? ruleName,
    Locale? locale,
  }) {
    if (!ref.mounted) return;
    try {
      final bg = ref.read(appBackgroundServiceProvider);
      if (_activeSyncRuleIds.isNotEmpty) {
        final l10n = resolveAppLocalizations(locale);
        unawaited(
          bg.notifySyncProgress(
            activeCount: _activeSyncRuleIds.length,
            totalSpeed: job?.speed ?? 0.0,
            averagePercentage: job?.percentage ?? 0,
            formattedSpeed: job?.formattedSpeed ?? '0 B/s',
            customTitle: l10n.syncAndBackup,
            locale: locale,
          ),
        );
      } else {
        unawaited(bg.notifySyncIdle(locale: locale));
      }
    } catch (_) {}

    try {
      final tray = ref.read(trayServiceProvider);
      if (_activeSyncRuleIds.isNotEmpty) {
        unawaited(
          tray.updateSyncStatus(
            activeSyncs: _activeSyncRuleIds.length,
            ruleName: ruleName,
            formattedSpeed: job?.formattedSpeed,
            percentage: job?.percentage,
          ),
        );
      } else {
        unawaited(tray.updateSyncStatus(activeSyncs: 0));
      }
    } catch (_) {}
  }

  Future<void> _finishActiveSync(
    String ruleId, {
    required Locale? locale,
  }) async {
    _activeSyncRuleIds.remove(ruleId);
    _clearLiveProgress(ruleId);
    _updateSyncBackgroundService(locale: locale);
    if (_activeSyncRuleIds.isEmpty) {
      try {
        await ref.read(appNotificationServiceProvider).cancelSyncProgress();
      } catch (_) {}
    }
  }

  Future<void> _persistRefreshedConfigIfNeeded() async {
    try {
      final exported = await _rclone.exportConfigInMemory();
      if (exported.trim().isEmpty) return;
      final stripped = CloudAccountsNotifier.stripTransientMountSections(exported);
      if (stripped.trim().isEmpty) return;
      final sanitized = TokenUtils.sanitizeIniConfig(stripped);
      if (sanitized.isEmpty) return;
      final configHash = sha256.convert(utf8.encode(sanitized)).toString();
      if (configHash == _lastSavedConfigHash) return;
      await ref.read(secureConfigServiceProvider).saveEncryptedConfig(sanitized);
      _lastSavedConfigHash = configHash;
    } catch (_) {
      // Safe no-op when unconfigured or in tests with Fake RcloneService
    }
  }

  /// Adds a new sync rule and persists it.
  Future<void> addRule(SyncRule rule) async {
    final updated = [...state, rule];
    await _persist(updated);
  }

  /// Updates an existing sync rule.
  Future<void> updateRule(SyncRule updatedRule) async {
    final updated = state.map((r) {
      return r.id == updatedRule.id ? updatedRule : r;
    }).toList();
    await _persist(updated);
  }

  /// Removes a sync rule by [id].
  Future<void> deleteRule(String id) async {
    final rule = state.where((r) => r.id == id).firstOrNull;
    if (rule?.activeJobId != null) {
      try {
        await _rclone.cancelTransfer(rule!.activeJobId!);
      } catch (_) {}
    }
    final locale = ref.mounted ? ref.read(settingsProvider).locale : null;
    await _finishActiveSync(id, locale: locale);
    final updated = state.where((r) => r.id != id).toList();
    await _persist(updated);
  }

  /// Toggles whether a rule is enabled or disabled.
  Future<void> toggleRuleEnabled(String id) async {
    final updated = state.map((r) {
      if (r.id == id) {
        return r.copyWith(isEnabled: !r.isEnabled);
      }
      return r;
    }).toList();
    await _persist(updated);
  }

  Future<String?> _resolveBisyncWorkdir() async {
    if (_bisyncWorkdirOverride != null && _bisyncWorkdirOverride.trim().isNotEmpty) {
      return _bisyncWorkdirOverride.trim();
    }
    try {
      final supportDir = await getApplicationSupportDirectory();
      final bisyncDir = Directory(p.join(supportDir.path, 'bisync'));
      if (!await bisyncDir.exists()) {
        await bisyncDir.create(recursive: true);
      }
      return bisyncDir.path;
    } catch (_) {
      return null;
    }
  }

  /// Executes synchronization for the given [ruleId].
  ///
  /// Can be triggered either manually via "Sync now" or automatically by the scheduler.
  Future<bool> executeSync(String ruleId) async {
    final ruleIndex = state.indexWhere((r) => r.id == ruleId);
    if (ruleIndex == -1) return false;

    final rule = state[ruleIndex];
    if (rule.lastStatus == SyncStatus.inProgress) {
      return false; // Already running
    }

    final settings = ref.read(settingsProvider);
    final l10n = resolveAppLocalizations(settings.locale);
    final notifService = ref.read(appNotificationServiceProvider);
    if (settings.syncNotificationsEnabled || settings.errorNotificationsEnabled) {
      unawaited(notifService.requestPermissionsIfNeeded());
    }

    final direction = rule.effectiveDirection;

    // 1. Validate or prepare local directory
    final localDir = Directory(rule.localPath);
    if (!localDir.existsSync()) {
      if (direction == SyncDirection.localToRemote) {
        final errMsg = l10n.localFolderNotFound(rule.localPath);
        _updateRuleInState(
          ruleId,
          (r) => r.copyWith(
            lastStatus: SyncStatus.failed,
            lastError: () => errMsg,
            activeJobId: () => null,
          ),
        );
        if (settings.errorNotificationsEnabled) {
          unawaited(
            notifService.notifyError(
              title: l10n.notifSyncFailedTitle(rule.name),
              error: errMsg,
              source: 'Sync',
              fallbackPayload: AppNotificationService.syncPayload,
              locale: settings.locale,
            ),
          );
        }
        return false;
      } else {
        try {
          localDir.createSync(recursive: true);
        } catch (e) {
          final errMsg = l10n.localFolderNotFound(rule.localPath);
          _updateRuleInState(
            ruleId,
            (r) => r.copyWith(
              lastStatus: SyncStatus.failed,
              lastError: () => '$errMsg ($e)',
              activeJobId: () => null,
            ),
          );
          if (settings.errorNotificationsEnabled) {
            unawaited(
              notifService.notifyError(
                title: l10n.notifSyncFailedTitle(rule.name),
                error: errMsg,
                source: 'Sync',
                fallbackPayload: AppNotificationService.syncPayload,
                locale: settings.locale,
              ),
            );
          }
          return false;
        }
      }
    }

    // 2. If targeting an ephemeral Device Disk, verify it is connected (and writable unless reverse source)
    if (DeviceMount.isDeviceMountRemoteName(rule.remote)) {
      DeviceMount? mount;
      try {
        mount = ref.read(deviceMountsProvider).findByRemoteName(rule.remote);
        if (mount == null) {
          await ref.read(deviceMountsProvider.notifier).refresh();
          if (!ref.mounted) return false;
          mount = ref.read(deviceMountsProvider).findByRemoteName(rule.remote);
        }
      } catch (_) {
        mount = null;
      }

      final requiresWrite = direction != SyncDirection.remoteToLocal;
      if (mount == null || (requiresWrite && mount.isReadOnly)) {
        final errMsg = mount == null
            ? l10n.syncDestinationDiskNotConnected
            : l10n.syncDestinationDiskReadOnly;
        _updateRuleInState(
          ruleId,
          (r) => r.copyWith(
            lastStatus: SyncStatus.failed,
            lastError: () => errMsg,
            activeJobId: () => null,
          ),
        );
        if (settings.errorNotificationsEnabled) {
          unawaited(
            notifService.notifyError(
              title: l10n.notifSyncFailedTitle(rule.name),
              error: errMsg,
              source: 'Sync',
              fallbackPayload: AppNotificationService.syncPayload,
              locale: settings.locale,
            ),
          );
        }
        return false;
      }
    }

    // 3. Start sync job in native engine
    try {
      _activeSyncRuleIds.add(ruleId);
      _updateSyncBackgroundService(ruleName: rule.name, locale: settings.locale);
      _updateRuleInState(
        ruleId,
        (r) => r.copyWith(
          lastStatus: SyncStatus.inProgress,
          lastError: () => null,
        ),
      );

      final TransferJob job;
      if (direction == SyncDirection.remoteToLocal) {
        job = await _rclone.startSync(
          srcRemote: rule.remote,
          srcPath: rule.remotePath,
          dstRemote: '',
          dstPath: rule.localPath,
          mode: rule.mode == SyncMode.copy ? 'copy' : 'sync',
        );
      } else if (direction == SyncDirection.bidirectional) {
        final workdir = await _resolveBisyncWorkdir();
        final bisyncMode =
            (workdir != null && workdir.isNotEmpty) ? 'bisync|$workdir' : 'bisync';
        job = await _rclone.startSync(
          srcRemote: '',
          srcPath: rule.localPath,
          dstRemote: rule.remote,
          dstPath: rule.remotePath,
          mode: bisyncMode,
        );
      } else {
        job = await _rclone.startSync(
          srcRemote: '',
          srcPath: rule.localPath,
          dstRemote: rule.remote,
          dstPath: rule.remotePath,
          mode: rule.mode == SyncMode.copy ? 'copy' : 'sync',
        );
      }

      _setLiveProgress(ruleId, job);
      _updateSyncBackgroundService(
        job: job,
        ruleName: rule.name,
        locale: settings.locale,
      );
      _updateRuleInState(
        ruleId,
        (r) => r.copyWith(
          activeJobId: () => job.id,
        ),
      );

      if (settings.syncNotificationsEnabled) {
        unawaited(
          notifService.showSyncProgress(
            ruleName: rule.name,
            percentage: job.percentage,
            formattedSpeed: job.formattedSpeed,
            locale: settings.locale,
          ),
        );
      }

      // 4. Monitor sync job progress until finish
      final completed = await _monitorJob(rule, job.id);
      return completed;
    } catch (e, stack) {
      await _finishActiveSync(ruleId, locale: settings.locale);
      final errText = e.toString().replaceFirst('Exception: ', '');
      _updateRuleInState(
        ruleId,
        (r) => r.copyWith(
          lastStatus: SyncStatus.failed,
          lastError: () => errText,
          activeJobId: () => null,
        ),
      );
      if (settings.errorNotificationsEnabled) {
        _notifySyncFailure(rule, e, stackTrace: stack);
      }
      return false;
    }
  }

  void _notifySyncFailure(
    SyncRule rule,
    Object error, {
    StackTrace? stackTrace,
  }) {
    final settings = ref.read(settingsProvider);
    if (!settings.errorNotificationsEnabled) return;
    final l10n = resolveAppLocalizations(settings.locale);
    final notifService = ref.read(appNotificationServiceProvider);

    if (!DeviceMount.isDeviceMountRemoteName(rule.remote) &&
        CloudErrorType.fromError(error) == CloudErrorType.authExpired) {
      unawaited(
        notifService.notifyAuthExpired(
          remoteName: rule.remote,
          locale: settings.locale,
        ),
      );
      return;
    }

    unawaited(
      notifService.notifyError(
        title: l10n.notifSyncFailedTitle(rule.name),
        error: error,
        source: 'Sync',
        stackTrace: stackTrace,
        fallbackPayload: AppNotificationService.syncPayload,
        locale: settings.locale,
      ),
    );
  }

  Future<bool> _monitorJob(SyncRule rule, String jobId) async {
    final ruleId = rule.id;
    final notifService = ref.read(appNotificationServiceProvider);
    var consecutivePollFailures = 0;

    while (ref.mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!ref.mounted) return false;

      final currentRule = state.where((r) => r.id == ruleId).firstOrNull;
      if (currentRule == null || currentRule.lastStatus != SyncStatus.inProgress) {
        await _finishActiveSync(
          ruleId,
          locale: ref.read(settingsProvider).locale,
        );
        return false;
      }

      final settings = ref.read(settingsProvider);
      final l10n = resolveAppLocalizations(settings.locale);

      try {
        final job = await _rclone.getTransferProgress(jobId);
        if (!ref.mounted) return false;

        if (job == null) {
          consecutivePollFailures++;
          if (consecutivePollFailures < _maxConsecutivePollFailures) {
            continue;
          }
          await _finishActiveSync(ruleId, locale: settings.locale);
          final errText = l10n.syncProgressLost;
          _updateRuleInState(
            ruleId,
            (r) => r.copyWith(
              lastStatus: SyncStatus.failed,
              lastError: () => errText,
              activeJobId: () => null,
            ),
          );
          _notifySyncFailure(rule, errText);
          return false;
        }

        consecutivePollFailures = 0;

        if (job.status == TransferStatus.completed) {
          await _finishActiveSync(ruleId, locale: settings.locale);
          _updateRuleInState(
            ruleId,
            (r) => r.copyWith(
              lastStatus: SyncStatus.completed,
              lastSyncTime: DateTime.now,
              activeJobId: () => null,
              lastError: () => null,
            ),
          );
          if (settings.syncNotificationsEnabled) {
            unawaited(
              notifService.showSyncCompleted(
                ruleName: rule.name,
                locale: settings.locale,
              ),
            );
          }
          _handleSyncCompleted(rule);
          if (!DeviceMount.isDeviceMountRemoteName(rule.remote) &&
              rule.remote.isNotEmpty) {
            await _persistRefreshedConfigIfNeeded();
          }
          return true;
        } else if (job.status == TransferStatus.failed) {
          await _finishActiveSync(ruleId, locale: settings.locale);
          final errText = job.error ?? l10n.syncFailed;
          _updateRuleInState(
            ruleId,
            (r) => r.copyWith(
              lastStatus: SyncStatus.failed,
              lastError: () => errText,
              activeJobId: () => null,
            ),
          );
          _notifySyncFailure(rule, errText);
          return false;
        } else if (job.status == TransferStatus.cancelled) {
          await _finishActiveSync(ruleId, locale: settings.locale);
          _updateRuleInState(
            ruleId,
            (r) => r.copyWith(
              lastStatus: SyncStatus.idle,
              activeJobId: () => null,
            ),
          );
          return false;
        } else {
          _setLiveProgress(ruleId, job);
          _updateSyncBackgroundService(
            job: job,
            ruleName: rule.name,
            locale: settings.locale,
          );
          if (settings.syncNotificationsEnabled) {
            unawaited(
              notifService.showSyncProgress(
                ruleName: rule.name,
                percentage: job.percentage,
                formattedSpeed: job.formattedSpeed,
                locale: settings.locale,
              ),
            );
          }
        }
      } catch (e, stack) {
        if (!ref.mounted) return false;
        consecutivePollFailures++;
        if (consecutivePollFailures < _maxConsecutivePollFailures) {
          continue;
        }
        await _finishActiveSync(ruleId, locale: settings.locale);
        final errText = e.toString().replaceFirst('Exception: ', '');
        _updateRuleInState(
          ruleId,
          (r) => r.copyWith(
            lastStatus: SyncStatus.failed,
            lastError: () => errText.isNotEmpty ? errText : l10n.syncProgressLost,
            activeJobId: () => null,
          ),
        );
        _notifySyncFailure(rule, e, stackTrace: stack);
        return false;
      }
    }
    return false;
  }

  /// Cancels an in-progress or stuck sync for [ruleId].
  Future<void> cancelSync(String ruleId) async {
    final rule = state.where((r) => r.id == ruleId).firstOrNull;
    if (rule == null) return;

    if (rule.activeJobId != null && rule.activeJobId!.isNotEmpty) {
      try {
        await _rclone.cancelTransfer(rule.activeJobId!);
      } catch (_) {}
    }

    final locale = ref.mounted ? ref.read(settingsProvider).locale : null;
    await _finishActiveSync(ruleId, locale: locale);
    _updateRuleInState(
      ruleId,
      (r) => r.copyWith(
        lastStatus: SyncStatus.idle,
        activeJobId: () => null,
      ),
    );
  }

  /// Triggers synchronization sequentially for all enabled rules.
  Future<void> syncAllRules() async {
    if (_isSyncingAll) return;
    _isSyncingAll = true;
    try {
      final enabledIds =
          state.where((r) => r.isEnabled).map((r) => r.id).toList();
      for (final ruleId in enabledIds) {
        if (!ref.mounted) break;
        final current = state.where((r) => r.id == ruleId).firstOrNull;
        if (current == null ||
            !current.isEnabled ||
            current.lastStatus == SyncStatus.inProgress) {
          continue;
        }
        await executeSync(ruleId);
      }
    } finally {
      _isSyncingAll = false;
    }
  }

  void _handleSyncCompleted(SyncRule rule) {
    if (!ref.mounted) return;
    final targets = <({String remote, String dirPath})>[];
    final cleanRemote = rule.remote.trim();
    final cleanRemotePath = DirectoryCacheService.normalizePath(rule.remotePath);

    if (cleanRemote.isNotEmpty) {
      targets.add((remote: cleanRemote, dirPath: cleanRemotePath));
    }

    final localPath = rule.localPath.trim();
    if (localPath.isNotEmpty) {
      final seenRemotes = <String>{};
      try {
        if (ref.read(deviceMountsProvider.exists)) {
          for (final mount in ref.read(deviceMountsProvider).mounts) {
            final rel = mount.relativePosixPath(localPath);
            if (rel != null && seenRemotes.add(mount.remoteName)) {
              targets.add((remote: mount.remoteName, dirPath: rel));
            }
          }
        }
      } catch (_) {}

      try {
        if (ref.read(cloudAccountsProvider.exists)) {
          for (final remote in ref.read(cloudAccountsProvider).remotes) {
            if (remote.type.trim().toLowerCase() != 'local') continue;
            if (seenRemotes.contains(remote.name)) continue;
            final configuredRoot = remote.remote?.trim() ?? '';
            final rootPath = configuredRoot.isNotEmpty
                ? configuredRoot
                : (Platform.isWindows ? '' : '/');
            if (rootPath.isEmpty) continue;
            final rel = DeviceMount.relativePosixPathForRoot(
              rootPath: rootPath,
              localPath: localPath,
            );
            if (rel != null && seenRemotes.add(remote.name)) {
              targets.add((remote: remote.name, dirPath: rel));
            }
          }
        }
      } catch (_) {}
    }

    try {
      final cache = ref.read(directoryCacheServiceProvider);
      for (final target in targets) {
        cache.invalidateSubtree(target.remote, target.dirPath);
        if (target.dirPath.isNotEmpty) {
          final parent = p.posix.dirname(target.dirPath);
          cache.invalidateDirectory(
            target.remote,
            (parent == '.' || parent == '/') ? '' : parent,
          );
        }
      }
    } catch (_) {}

    void refreshPaneIfAffected(
      NotifierProvider<FileExplorerNotifier, FileExplorerState> provider,
    ) {
      try {
        if (!ref.read(provider.exists)) return;
        final notifier = ref.read(provider.notifier);
        final matches = targets.any(
          (t) => notifier.isViewingAffectedTarget(
            remote: t.remote,
            dirPath: t.dirPath,
            matchDescendants: true,
          ),
        );
        if (matches) {
          unawaited(notifier.refreshInBackground());
        }
      } catch (_) {}
    }

    refreshPaneIfAffected(fileExplorerProvider);
    refreshPaneIfAffected(secondaryFileExplorerProvider);

    if (cleanRemote.isNotEmpty &&
        !DeviceMount.isDeviceMountRemoteName(cleanRemote)) {
      try {
        if (ref.read(cloudAccountsProvider.exists)) {
          unawaited(
            ref
                .read(cloudAccountsProvider.notifier)
                .refreshQuotasForRemotes({cleanRemote}),
          );
        }
      } catch (_) {}
    }

    try {
      if (ref.read(deviceMountsProvider.exists)) {
        unawaited(ref.read(deviceMountsProvider.notifier).refreshQuietly());
      }
    } catch (_) {}
  }

  void _updateRuleInState(String ruleId, SyncRule Function(SyncRule) transform) {
    final updated = state.map((r) {
      if (r.id == ruleId) {
        return transform(r);
      }
      return r;
    }).toList();
    unawaited(_persist(updated));
  }
}
