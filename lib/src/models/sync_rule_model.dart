import 'package:flutter/foundation.dart';

import '../../l10n/app_localizations.dart';

/// Direction of synchronization between the local folder and remote/external storage.
enum SyncDirection {
  /// Local folder -> Remote / External Disk.
  localToRemote,

  /// Remote / External Disk -> Local folder (reverse).
  remoteToLocal,

  /// Two-way bidirectional mirror between Local folder and Remote / External Disk.
  bidirectional;

  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case SyncDirection.localToRemote:
        return l10n.syncDirLocalToRemote;
      case SyncDirection.remoteToLocal:
        return l10n.syncDirRemoteToLocal;
      case SyncDirection.bidirectional:
        return l10n.syncDirBidirectional;
    }
  }

  String localizedDescription(AppLocalizations l10n) {
    switch (this) {
      case SyncDirection.localToRemote:
        return l10n.syncDirLocalToRemoteDesc;
      case SyncDirection.remoteToLocal:
        return l10n.syncDirRemoteToLocalDesc;
      case SyncDirection.bidirectional:
        return l10n.syncDirBidirectionalDesc;
    }
  }

  String get label {
    switch (this) {
      case SyncDirection.localToRemote:
        return 'Local → Remote';
      case SyncDirection.remoteToLocal:
        return 'Remote → Local';
      case SyncDirection.bidirectional:
        return 'Two-Way Mirror';
    }
  }
}

/// Supported synchronization operating modes.
enum SyncMode {
  /// Incremental backup: copies new/modified files without deleting anything on destination.
  copy,

  /// Mirror synchronization: makes destination identical to source, removing deleted files.
  sync,

  /// Bidirectional mirror (rclone bisync): mirrors edits and deletions in both directions.
  bisync;

  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case SyncMode.copy:
        return l10n.syncModeCopy;
      case SyncMode.sync:
        return l10n.syncModeSync;
      case SyncMode.bisync:
        return l10n.syncModeBisync;
    }
  }

  String localizedDescription(
    AppLocalizations l10n, {
    SyncDirection direction = SyncDirection.localToRemote,
  }) {
    if (this == SyncMode.bisync || direction == SyncDirection.bidirectional) {
      return l10n.syncModeBisyncDesc;
    }
    if (direction == SyncDirection.remoteToLocal) {
      return this == SyncMode.copy
          ? l10n.syncModeCopyReverseDesc
          : l10n.syncModeSyncReverseDesc;
    }
    switch (this) {
      case SyncMode.copy:
        return l10n.syncModeCopyDesc;
      case SyncMode.sync:
        return l10n.syncModeSyncDesc;
      case SyncMode.bisync:
        return l10n.syncModeBisyncDesc;
    }
  }

  String get label {
    switch (this) {
      case SyncMode.copy:
        return 'Incremental Backup';
      case SyncMode.sync:
        return 'Mirror Synchronization';
      case SyncMode.bisync:
        return 'Two-Way Mirror';
    }
  }

  String get description {
    switch (this) {
      case SyncMode.copy:
        return 'Uploads new and modified files, preserving existing cloud files.';
      case SyncMode.sync:
        return 'Makes the remote destination identical to the local folder (deletions locally are deleted on cloud).';
      case SyncMode.bisync:
        return 'Mirrors edits and deletions in both directions between local and remote folders.';
    }
  }
}

/// Interval frequencies for scheduled sync executions.
enum SyncFrequency {
  manual,
  minutes15,
  minutes30,
  hourly,
  hours6,
  hours12,
  daily,
  dailyAt;

  Duration? get duration {
    switch (this) {
      case SyncFrequency.manual:
      case SyncFrequency.dailyAt:
        return null;
      case SyncFrequency.minutes15:
        return const Duration(minutes: 15);
      case SyncFrequency.minutes30:
        return const Duration(minutes: 30);
      case SyncFrequency.hourly:
        return const Duration(hours: 1);
      case SyncFrequency.hours6:
        return const Duration(hours: 6);
      case SyncFrequency.hours12:
        return const Duration(hours: 12);
      case SyncFrequency.daily:
        return const Duration(hours: 24);
    }
  }

  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case SyncFrequency.manual:
        return l10n.freqManual;
      case SyncFrequency.minutes15:
        return l10n.freq15Min;
      case SyncFrequency.minutes30:
        return l10n.freq30Min;
      case SyncFrequency.hourly:
        return l10n.freqHourly;
      case SyncFrequency.hours6:
        return l10n.freq6Hours;
      case SyncFrequency.hours12:
        return l10n.freq12Hours;
      case SyncFrequency.daily:
        return l10n.freqDaily;
      case SyncFrequency.dailyAt:
        return l10n.freqDailyAt;
    }
  }

  String get label {
    switch (this) {
      case SyncFrequency.manual:
        return 'Manual (on demand only)';
      case SyncFrequency.minutes15:
        return 'Every 15 minutes';
      case SyncFrequency.minutes30:
        return 'Every 30 minutes';
      case SyncFrequency.hourly:
        return 'Every hour';
      case SyncFrequency.hours6:
        return 'Every 6 hours';
      case SyncFrequency.hours12:
        return 'Every 12 hours';
      case SyncFrequency.daily:
        return 'Every day (24 hours)';
      case SyncFrequency.dailyAt:
        return 'Daily at a set time';
    }
  }
}

/// Execution status of a sync rule.
enum SyncStatus {
  idle,
  inProgress,
  completed,
  failed;

  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case SyncStatus.idle:
        return l10n.statusWaiting;
      case SyncStatus.inProgress:
        return l10n.statusInProgress;
      case SyncStatus.completed:
        return l10n.statusCompleted;
      case SyncStatus.failed:
        return l10n.statusFailed;
    }
  }

  String get label {
    switch (this) {
      case SyncStatus.idle:
        return 'Pending';
      case SyncStatus.inProgress:
        return 'In progress...';
      case SyncStatus.completed:
        return 'Completed';
      case SyncStatus.failed:
        return 'Failed';
    }
  }
}

/// Model describing an automated or on-demand folder sync rule.
@immutable
class SyncRule {

  const SyncRule({
    required this.id,
    required this.name,
    required this.localPath,
    required this.remote,
    required this.remotePath,
    this.mode = SyncMode.copy,
    this.direction = SyncDirection.localToRemote,
    this.frequency = SyncFrequency.hourly,
    this.scheduledHour,
    this.scheduledMinute,
    this.isEnabled = true,
    this.lastSyncTime,
    this.lastStatus = SyncStatus.idle,
    this.lastError,
    this.activeJobId,
  });

  factory SyncRule.fromJson(Map<String, dynamic> json) {
    SyncMode syncMode = SyncMode.copy;
    final modeStr = json['mode'] as String?;
    for (final m in SyncMode.values) {
      if (m.name == modeStr) {
        syncMode = m;
        break;
      }
    }

    SyncDirection dir = syncMode == SyncMode.bisync
        ? SyncDirection.bidirectional
        : SyncDirection.localToRemote;
    final dirStr = json['direction'] as String?;
    for (final d in SyncDirection.values) {
      if (d.name == dirStr) {
        dir = d;
        break;
      }
    }
    if (dir == SyncDirection.bidirectional) {
      syncMode = SyncMode.bisync;
    }

    SyncFrequency freq = SyncFrequency.hourly;
    final freqStr = json['frequency'] as String?;
    for (final f in SyncFrequency.values) {
      if (f.name == freqStr) {
        freq = f;
        break;
      }
    }

    int? parsedHour;
    final rawHour = json['scheduled_hour'];
    if (rawHour is num) {
      parsedHour = rawHour.toInt().clamp(0, 23);
    }
    int? parsedMinute;
    final rawMinute = json['scheduled_minute'];
    if (rawMinute is num) {
      parsedMinute = rawMinute.toInt().clamp(0, 59);
    }

    SyncStatus status = SyncStatus.idle;
    final statusStr = json['last_status'] as String?;
    for (final s in SyncStatus.values) {
      if (s.name == statusStr) {
        status = s;
        break;
      }
    }

    DateTime? lastTime;
    final timeStr = json['last_sync_time'] as String?;
    if (timeStr != null && timeStr.isNotEmpty) {
      lastTime = DateTime.tryParse(timeStr);
    }

    return SyncRule(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      localPath: json['local_path'] as String? ?? '',
      remote: json['remote'] as String? ?? '',
      remotePath: json['remote_path'] as String? ?? '',
      mode: syncMode,
      direction: dir,
      frequency: freq,
      scheduledHour: parsedHour,
      scheduledMinute: parsedMinute,
      isEnabled: json['is_enabled'] as bool? ?? true,
      lastSyncTime: lastTime,
      lastStatus: status,
      lastError: json['last_error'] as String?,
      activeJobId: json['active_job_id'] as String?,
    );
  }
  final String id;
  final String name;
  final String localPath;
  final String remote;
  final String remotePath;
  final SyncMode mode;
  final SyncDirection direction;
  final SyncFrequency frequency;
  final int? scheduledHour;
  final int? scheduledMinute;
  final bool isEnabled;
  final DateTime? lastSyncTime;
  final SyncStatus lastStatus;
  final String? lastError;
  final String? activeJobId;

  /// Effective sync direction (treats `SyncMode.bisync` as bidirectional).
  SyncDirection get effectiveDirection =>
      mode == SyncMode.bisync ? SyncDirection.bidirectional : direction;

  /// Formatted 24-hour clock string (`HH:mm`) for [SyncFrequency.dailyAt] rules.
  String get formattedScheduledTime {
    final h = (scheduledHour ?? 22).clamp(0, 23).toString().padLeft(2, '0');
    final m = (scheduledMinute ?? 0).clamp(0, 59).toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Localized frequency badge label, including the clock time for [SyncFrequency.dailyAt].
  String localizedFrequencyLabel(AppLocalizations l10n) {
    if (frequency == SyncFrequency.dailyAt) {
      return l10n.freqDailyAtTime(formattedScheduledTime);
    }
    return frequency.localizedLabel(l10n);
  }

  /// Whether this rule is currently due for automated periodic execution.
  bool isDue([DateTime? nowTime]) {
    if (!isEnabled || frequency == SyncFrequency.manual || lastStatus == SyncStatus.inProgress) {
      return false;
    }
    final now = nowTime ?? DateTime.now();
    if (frequency == SyncFrequency.dailyAt) {
      final h = (scheduledHour ?? 22).clamp(0, 23);
      final m = (scheduledMinute ?? 0).clamp(0, 59);
      final scheduledToday = DateTime(now.year, now.month, now.day, h, m);
      if (now.isBefore(scheduledToday)) {
        return false;
      }
      if (lastSyncTime == null) {
        return true;
      }
      return lastSyncTime!.isBefore(scheduledToday);
    }
    if (lastSyncTime == null) {
      return true;
    }
    final interval = frequency.duration;
    if (interval == null) return false;
    return now.difference(lastSyncTime!) >= interval;
  }

  /// Next wall-clock timestamp when this rule becomes due, or `null` if disabled/manual.
  DateTime? nextDueAt([DateTime? nowTime]) {
    if (!isEnabled || frequency == SyncFrequency.manual) {
      return null;
    }
    final now = nowTime ?? DateTime.now();
    if (frequency == SyncFrequency.dailyAt) {
      final h = (scheduledHour ?? 22).clamp(0, 23);
      final m = (scheduledMinute ?? 0).clamp(0, 59);
      final scheduledToday = DateTime(now.year, now.month, now.day, h, m);
      if (now.isBefore(scheduledToday)) {
        return scheduledToday;
      }
      if (lastSyncTime == null || lastSyncTime!.isBefore(scheduledToday)) {
        return scheduledToday;
      }
      return DateTime(now.year, now.month, now.day + 1, h, m);
    }
    final interval = frequency.duration;
    if (interval == null) return null;
    if (lastSyncTime == null) {
      return now;
    }
    return lastSyncTime!.add(interval);
  }

  SyncRule copyWith({
    String? id,
    String? name,
    String? localPath,
    String? remote,
    String? remotePath,
    SyncMode? mode,
    SyncDirection? direction,
    SyncFrequency? frequency,
    int? Function()? scheduledHour,
    int? Function()? scheduledMinute,
    bool? isEnabled,
    DateTime? Function()? lastSyncTime,
    SyncStatus? lastStatus,
    String? Function()? lastError,
    String? Function()? activeJobId,
  }) {
    return SyncRule(
      id: id ?? this.id,
      name: name ?? this.name,
      localPath: localPath ?? this.localPath,
      remote: remote ?? this.remote,
      remotePath: remotePath ?? this.remotePath,
      mode: mode ?? this.mode,
      direction: direction ?? this.direction,
      frequency: frequency ?? this.frequency,
      scheduledHour:
          scheduledHour != null ? scheduledHour() : this.scheduledHour,
      scheduledMinute:
          scheduledMinute != null ? scheduledMinute() : this.scheduledMinute,
      isEnabled: isEnabled ?? this.isEnabled,
      lastSyncTime: lastSyncTime != null ? lastSyncTime() : this.lastSyncTime,
      lastStatus: lastStatus ?? this.lastStatus,
      lastError: lastError != null ? lastError() : this.lastError,
      activeJobId: activeJobId != null ? activeJobId() : this.activeJobId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'local_path': localPath,
      'remote': remote,
      'remote_path': remotePath,
      'mode': mode.name,
      'direction': direction.name,
      'frequency': frequency.name,
      if (scheduledHour != null) 'scheduled_hour': scheduledHour,
      if (scheduledMinute != null) 'scheduled_minute': scheduledMinute,
      'is_enabled': isEnabled,
      'last_sync_time': lastSyncTime?.toIso8601String(),
      'last_status': lastStatus.name,
      'last_error': lastError,
      'active_job_id': activeJobId,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SyncRule &&
        other.id == id &&
        other.name == name &&
        other.localPath == localPath &&
        other.remote == remote &&
        other.remotePath == remotePath &&
        other.mode == mode &&
        other.direction == direction &&
        other.frequency == frequency &&
        other.scheduledHour == scheduledHour &&
        other.scheduledMinute == scheduledMinute &&
        other.isEnabled == isEnabled &&
        other.lastSyncTime == lastSyncTime &&
        other.lastStatus == lastStatus &&
        other.lastError == lastError &&
        other.activeJobId == activeJobId;
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        localPath,
        remote,
        remotePath,
        mode,
        direction,
        frequency,
        scheduledHour,
        scheduledMinute,
        isEnabled,
        lastSyncTime,
        lastStatus,
        lastError,
        activeJobId,
      );
}
