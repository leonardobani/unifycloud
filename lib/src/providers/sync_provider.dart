import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../l10n/l10n_extension.dart';
import '../models/cloud_error.dart';
import '../models/sync_rule_model.dart';
import '../models/transfer_models.dart';
import '../services/notification_service.dart';
import '../services/rclone_service.dart';
import 'settings_provider.dart';

/// Provider exposing the list of configured [SyncRule]s and sync operations.
final syncProvider =
    NotifierProvider<SyncNotifier, List<SyncRule>>(SyncNotifier.new);

/// Riverpod Notifier managing sync rules persistence, scheduling and execution.
class SyncNotifier extends Notifier<List<SyncRule>> {

  SyncNotifier([this._initialRules]);
  static const String syncRulesStorageKey = 'unifycloud_sync_rules_v1';
  final List<SyncRule>? _initialRules;
  Timer? _scheduleTimer;

  FlutterSecureStorage get _storage => ref.read(settingsStorageProvider);
  RcloneService get _rclone => ref.read(rcloneServiceProvider);

  @override
  List<SyncRule> build() {
    ref.onDispose(() {
      _scheduleTimer?.cancel();
    });

    final initial = _initialRules ?? const [];
    scheduleMicrotask(() async {
      await _loadFromStorage();
      _startScheduler();
    });
    return initial;
  }

  void _startScheduler() {
    _scheduleTimer?.cancel();
    // Checks every 30 seconds for scheduled rules that are due
    _scheduleTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _checkScheduledRules();
    });
  }

  Future<void> _checkScheduledRules() async {
    final now = DateTime.now();
    for (final rule in state) {
      if (rule.isDue(now)) {
        // Fire and forget so multiple independent rules can execute or queue
        unawaited(executeSync(rule.id));
      }
    }
  }

  Future<void> _loadFromStorage() async {
    try {
      final rawJson = await _storage.read(key: syncRulesStorageKey);
      if (rawJson != null && rawJson.trim().isNotEmpty) {
        final decoded = jsonDecode(rawJson) as List<dynamic>;
        state = decoded
            .map((item) => SyncRule.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    } catch (_) {
      // Keep initial or empty state on error
    }
  }

  Future<void> _persist(List<SyncRule> newRules) async {
    state = newRules;
    try {
      final jsonString =
          jsonEncode(newRules.map((rule) => rule.toJson()).toList());
      await _storage.write(key: syncRulesStorageKey, value: jsonString);
    } catch (_) {}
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
      await _rclone.cancelTransfer(rule!.activeJobId!);
      unawaited(ref.read(appNotificationServiceProvider).cancelSyncProgress());
    }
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

    // 1. Validate local directory
    final localDir = Directory(rule.localPath);
    if (!localDir.existsSync()) {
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
    }

    // 2. Start sync job in native engine
    try {
      _updateRuleInState(
        ruleId,
        (r) => r.copyWith(
          lastStatus: SyncStatus.inProgress,
          lastError: () => null,
        ),
      );

      final job = await _rclone.startSync(
        srcRemote: '',
        srcPath: rule.localPath,
        dstRemote: rule.remote,
        dstPath: rule.remotePath,
        mode: rule.mode.name,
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
            percentage: job.percentage.round(),
            formattedSpeed: job.formattedSpeed,
            locale: settings.locale,
          ),
        );
      }

      // 3. Monitor sync job progress until finish
      final completed = await _monitorJob(rule, job.id);
      return completed;
    } catch (e, stack) {
      await notifService.cancelSyncProgress();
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

    if (CloudErrorType.fromError(error) == CloudErrorType.authExpired) {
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

    while (true) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      try {
        final job = await _rclone.getTransferProgress(jobId);
        if (job == null) {
          await notifService.cancelSyncProgress();
          break;
        }

        final settings = ref.read(settingsProvider);
        final l10n = resolveAppLocalizations(settings.locale);

        if (job.status == TransferStatus.completed) {
          await notifService.cancelSyncProgress();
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
          return true;
        } else if (job.status == TransferStatus.failed) {
          await notifService.cancelSyncProgress();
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
          await notifService.cancelSyncProgress();
          _updateRuleInState(
            ruleId,
            (r) => r.copyWith(
              lastStatus: SyncStatus.idle,
              activeJobId: () => null,
            ),
          );
          return false;
        } else if (settings.syncNotificationsEnabled) {
          unawaited(
            notifService.showSyncProgress(
              ruleName: rule.name,
              percentage: job.percentage.round(),
              formattedSpeed: job.formattedSpeed,
              locale: settings.locale,
            ),
          );
        }
      } catch (e, stack) {
        await notifService.cancelSyncProgress();
        _notifySyncFailure(rule, e, stackTrace: stack);
        break;
      }
    }
    return false;
  }

  /// Cancels an in-progress sync for [ruleId].
  Future<void> cancelSync(String ruleId) async {
    final rule = state.where((r) => r.id == ruleId).firstOrNull;
    if (rule?.activeJobId != null) {
      await _rclone.cancelTransfer(rule!.activeJobId!);
      await ref.read(appNotificationServiceProvider).cancelSyncProgress();
      _updateRuleInState(
        ruleId,
        (r) => r.copyWith(
          lastStatus: SyncStatus.idle,
          activeJobId: () => null,
        ),
      );
    }
  }

  /// Triggers synchronization for all enabled rules.
  Future<void> syncAllRules() async {
    final enabledRules = state.where((r) => r.isEnabled).toList();
    for (final rule in enabledRules) {
      unawaited(executeSync(rule.id));
    }
  }

  void _updateRuleInState(String ruleId, SyncRule Function(SyncRule) transform) {
    final updated = state.map((r) {
      if (r.id == ruleId) {
        return transform(r);
      }
      return r;
    }).toList();
    _persist(updated);
  }
}
