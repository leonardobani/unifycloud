import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/sync_rule_model.dart';

void main() {
  group('SyncRule Model Tests', () {
    test('default values are correct', () {
      const rule = SyncRule(
        id: 'rule_1',
        name: 'Backup Foto',
        localPath: '/home/user/Pictures',
        remote: 'gdrive',
        remotePath: 'Backup/Foto',
      );

      expect(rule.id, equals('rule_1'));
      expect(rule.name, equals('Backup Foto'));
      expect(rule.localPath, equals('/home/user/Pictures'));
      expect(rule.remote, equals('gdrive'));
      expect(rule.remotePath, equals('Backup/Foto'));
      expect(rule.mode, equals(SyncMode.copy));
      expect(rule.frequency, equals(SyncFrequency.hourly));
      expect(rule.isEnabled, isTrue);
      expect(rule.lastSyncTime, isNull);
      expect(rule.lastStatus, equals(SyncStatus.idle));
      expect(rule.lastError, isNull);
      expect(rule.activeJobId, isNull);
    });

    test('copyWith updates and clears nullable fields properly', () {
      const rule = SyncRule(
        id: 'rule_1',
        name: 'Backup Foto',
        localPath: '/home/user/Pictures',
        remote: 'gdrive',
        remotePath: 'Backup/Foto',
      );

      final now = DateTime(2026, 9, 19, 12);
      final updated = rule.copyWith(
        name: 'Backup Immagini Aggiornato',
        mode: SyncMode.sync,
        frequency: SyncFrequency.daily,
        isEnabled: false,
        lastSyncTime: () => now,
        lastStatus: SyncStatus.completed,
        lastError: () => 'Nessun errore',
        activeJobId: () => 'job_123',
      );

      expect(updated.name, equals('Backup Immagini Aggiornato'));
      expect(updated.mode, equals(SyncMode.sync));
      expect(updated.frequency, equals(SyncFrequency.daily));
      expect(updated.isEnabled, isFalse);
      expect(updated.lastSyncTime, equals(now));
      expect(updated.lastStatus, equals(SyncStatus.completed));
      expect(updated.lastError, equals('Nessun errore'));
      expect(updated.activeJobId, equals('job_123'));

      final cleared = updated.copyWith(
        lastSyncTime: () => null,
        lastError: () => null,
        activeJobId: () => null,
      );
      expect(cleared.lastSyncTime, isNull);
      expect(cleared.lastError, isNull);
      expect(cleared.activeJobId, isNull);
    });

    test('toJson, fromJson, equality, and hashCode handle full, fallback, and malformed payloads', () {
      final now = DateTime.utc(2026, 9, 19, 10, 30);
      final rule = SyncRule(
        id: 'rule_100',
        name: 'Backup Documenti',
        localPath: '/home/user/Documents',
        remote: 'onedrive',
        remotePath: 'Lavoro/Doc',
        mode: SyncMode.sync,
        frequency: SyncFrequency.hours6,
        lastSyncTime: now,
        lastStatus: SyncStatus.failed,
        lastError: 'timeout',
        activeJobId: 'job_99',
      );

      final json = rule.toJson();
      expect(json['id'], equals('rule_100'));
      expect(json['name'], equals('Backup Documenti'));
      expect(json['local_path'], equals('/home/user/Documents'));
      expect(json['remote'], equals('onedrive'));
      expect(json['remote_path'], equals('Lavoro/Doc'));
      expect(json['mode'], equals('sync'));
      expect(json['frequency'], equals('hours6'));
      expect(json['is_enabled'], isTrue);
      expect(json['last_sync_time'], equals(now.toIso8601String()));
      expect(json['last_status'], equals('failed'));
      expect(json['last_error'], equals('timeout'));
      expect(json['active_job_id'], equals('job_99'));

      final restored = SyncRule.fromJson(json);
      expect(restored, equals(rule));
      expect(restored.hashCode, equals(rule.hashCode));
      expect(restored, isNot(equals(rule.copyWith(name: 'Different'))));

      // Defensive fallbacks for empty/unknown JSON
      final fallback = SyncRule.fromJson(const {
        'mode': 'unknown_mode',
        'frequency': 'every_millennium',
        'last_status': 'weird_status',
        'last_sync_time': 'not-a-date',
      });
      expect(fallback.id, equals(''));
      expect(fallback.mode, equals(SyncMode.copy));
      expect(fallback.direction, equals(SyncDirection.localToRemote));
      expect(fallback.frequency, equals(SyncFrequency.hourly));
      expect(fallback.lastStatus, equals(SyncStatus.idle));
      expect(fallback.lastSyncTime, isNull);

      // Reverse and bidirectional round-trips
      final reverseRule = SyncRule.fromJson(const {
        'id': 'rev_1',
        'name': 'Reverse Mirror',
        'local_path': '/tmp/local',
        'remote': 'gdrive',
        'remote_path': 'Notes',
        'mode': 'sync',
        'direction': 'remoteToLocal',
      });
      expect(reverseRule.direction, equals(SyncDirection.remoteToLocal));
      expect(reverseRule.effectiveDirection, equals(SyncDirection.remoteToLocal));
      expect(reverseRule.toJson()['direction'], equals('remoteToLocal'));

      final biRule = SyncRule.fromJson(const {
        'id': 'bi_1',
        'name': 'Two-Way',
        'local_path': '/tmp/local',
        'remote': 'gdrive',
        'remote_path': 'Shared',
        'mode': 'bisync',
      });
      expect(biRule.mode, equals(SyncMode.bisync));
      expect(biRule.direction, equals(SyncDirection.bidirectional));
      expect(biRule.effectiveDirection, equals(SyncDirection.bidirectional));
      expect(biRule.toJson()['mode'], equals('bisync'));
      expect(biRule.toJson()['direction'], equals('bidirectional'));

      final en = resolveAppLocalizations(const Locale('en'));
      for (final d in SyncDirection.values) {
        expect(d.localizedLabel(en), isNotEmpty);
        expect(d.localizedDescription(en), isNotEmpty);
        expect(d.label, isNotEmpty);
      }
      expect(
        SyncMode.sync.localizedDescription(en, direction: SyncDirection.remoteToLocal),
        contains('local folder identical'),
      );
      expect(SyncMode.bisync.localizedLabel(en), equals('Two-Way Mirror'));

      // Daily at set time round-trip & scheduling boundaries
      final dailyAtRule = SyncRule.fromJson(const {
        'id': 'daily_at_1',
        'name': 'Nightly Backup',
        'local_path': '/tmp/local',
        'remote': 'gdrive',
        'remote_path': 'Nightly',
        'frequency': 'dailyAt',
        'scheduled_hour': 21,
        'scheduled_minute': 30,
      });
      expect(dailyAtRule.frequency, equals(SyncFrequency.dailyAt));
      expect(dailyAtRule.scheduledHour, equals(21));
      expect(dailyAtRule.scheduledMinute, equals(30));
      expect(dailyAtRule.formattedScheduledTime, equals('21:30'));
      expect(dailyAtRule.localizedFrequencyLabel(en), equals('Daily at 21:30'));
      expect(dailyAtRule.toJson()['scheduled_hour'], equals(21));
      expect(dailyAtRule.toJson()['scheduled_minute'], equals(30));

      // Before 21:30 -> not due
      expect(dailyAtRule.isDue(DateTime(2026, 12, 3, 21, 29)), isFalse);
      // At 21:30 with no previous sync -> due
      expect(dailyAtRule.isDue(DateTime(2026, 12, 3, 21, 30)), isTrue);
      // Already synced earlier today at 10:00 -> due at 21:35
      expect(
        dailyAtRule
            .copyWith(lastSyncTime: () => DateTime(2026, 12, 3, 10))
            .isDue(DateTime(2026, 12, 3, 21, 35)),
        isTrue,
      );
      // Already synced today at 21:31 -> NOT due again at 23:00
      expect(
        dailyAtRule
            .copyWith(lastSyncTime: () => DateTime(2026, 12, 3, 21, 31))
            .isDue(DateTime(2026, 12, 3, 23)),
        isFalse,
      );
      // Next day at 21:30 -> due again
      expect(
        dailyAtRule
            .copyWith(lastSyncTime: () => DateTime(2026, 12, 3, 21, 31))
            .isDue(DateTime(2026, 12, 4, 21, 30)),
        isTrue,
      );
    });

    test('isDue enforces exact interval boundaries across frequencies and statuses', () {
      final baseTime = DateTime(2026, 9, 19, 12);

      const newRule = SyncRule(
        id: 'rule_new',
        name: 'New',
        localPath: '/path',
        remote: 'remote',
        remotePath: 'path',
      );
      expect(newRule.isDue(baseTime), isTrue);
      expect(newRule.copyWith(isEnabled: false).isDue(baseTime), isFalse);
      expect(newRule.copyWith(frequency: SyncFrequency.manual).isDue(baseTime), isFalse);
      expect(newRule.copyWith(lastStatus: SyncStatus.inProgress).isDue(baseTime), isFalse);

      // Exact boundary: 60 minutes for hourly => due; 59m59s => not due
      expect(
        newRule.copyWith(lastSyncTime: () => baseTime.subtract(const Duration(hours: 1))).isDue(baseTime),
        isTrue,
      );
      expect(
        newRule.copyWith(
          lastSyncTime: () => baseTime.subtract(const Duration(minutes: 59, seconds: 59)),
        ).isDue(baseTime),
        isFalse,
      );

      // Check all interval frequencies
      final expectedDurations = {
        SyncFrequency.minutes15: const Duration(minutes: 15),
        SyncFrequency.minutes30: const Duration(minutes: 30),
        SyncFrequency.hourly: const Duration(hours: 1),
        SyncFrequency.hours6: const Duration(hours: 6),
        SyncFrequency.hours12: const Duration(hours: 12),
        SyncFrequency.daily: const Duration(hours: 24),
      };
      for (final entry in expectedDurations.entries) {
        final r = newRule.copyWith(frequency: entry.key);
        expect(
          r.copyWith(lastSyncTime: () => baseTime.subtract(entry.value)).isDue(baseTime),
          isTrue,
        );
        expect(
          r.copyWith(
            lastSyncTime: () => baseTime.subtract(entry.value - const Duration(seconds: 1)),
          ).isDue(baseTime),
          isFalse,
        );
      }
    });

    test('Enum labels, descriptions, durations, and localizations are complete and distinct', () {
      final en = resolveAppLocalizations(const Locale('en'));

      expect(SyncMode.copy.label, equals('Incremental Backup'));
      expect(SyncMode.sync.label, equals('Mirror Synchronization'));
      for (final mode in SyncMode.values) {
        expect(mode.description, isNotEmpty);
        expect(mode.localizedLabel(en), isNotEmpty);
        expect(mode.localizedDescription(en), isNotEmpty);
      }

      expect(SyncFrequency.manual.duration, isNull);
      expect(SyncFrequency.minutes30.duration, equals(const Duration(minutes: 30)));
      expect(SyncFrequency.hours6.duration, equals(const Duration(hours: 6)));
      expect(SyncFrequency.hours12.duration, equals(const Duration(hours: 12)));
      for (final freq in SyncFrequency.values) {
        expect(freq.label, isNotEmpty);
        expect(freq.localizedLabel(en), isNotEmpty);
      }

      expect(SyncStatus.idle.label, equals('Pending'));
      expect(SyncStatus.inProgress.label, equals('In progress...'));
      expect(SyncStatus.completed.label, equals('Completed'));
      expect(SyncStatus.failed.label, equals('Failed'));
      for (final status in SyncStatus.values) {
        expect(status.localizedLabel(en), isNotEmpty);
      }
    });

    test('nextDueAt computes accurate wall-clock schedules for all frequencies', () {
      final now = DateTime(2026, 12, 28, 10);

      const base = SyncRule(
        id: 'r1',
        name: 'Rule',
        localPath: '/tmp',
        remote: 'gdrive',
        remotePath: 'backup',
      );

      // Disabled or manual -> null
      expect(base.copyWith(isEnabled: false).nextDueAt(now), isNull);
      expect(base.copyWith(frequency: SyncFrequency.manual).nextDueAt(now), isNull);

      // Never synced interval rule -> due now
      expect(base.nextDueAt(now), equals(now));

      // Interval rules add duration to lastSyncTime
      final last = DateTime(2026, 12, 28, 9, 45);
      expect(
        base
            .copyWith(
              frequency: SyncFrequency.minutes15,
              lastSyncTime: () => last,
            )
            .nextDueAt(now),
        equals(DateTime(2026, 12, 28, 10)),
      );
      expect(
        base
            .copyWith(
              frequency: SyncFrequency.hourly,
              lastSyncTime: () => last,
            )
            .nextDueAt(now),
        equals(DateTime(2026, 12, 28, 10, 45)),
      );
      expect(
        base
            .copyWith(
              frequency: SyncFrequency.daily,
              lastSyncTime: () => last,
            )
            .nextDueAt(now),
        equals(DateTime(2026, 12, 29, 9, 45)),
      );

      // dailyAt before scheduled time -> today
      final dailyAt = base.copyWith(
        frequency: SyncFrequency.dailyAt,
        scheduledHour: () => 22,
        scheduledMinute: () => 30,
      );
      expect(
        dailyAt.nextDueAt(DateTime(2026, 12, 28, 10)),
        equals(DateTime(2026, 12, 28, 22, 30)),
      );
      // dailyAt after scheduled time, never synced -> today (due now)
      expect(
        dailyAt.nextDueAt(DateTime(2026, 12, 28, 23)),
        equals(DateTime(2026, 12, 28, 22, 30)),
      );
      // dailyAt after scheduled time, synced earlier today before slot -> today (due now)
      expect(
        dailyAt
            .copyWith(lastSyncTime: () => DateTime(2026, 12, 28, 8))
            .nextDueAt(DateTime(2026, 12, 28, 23)),
        equals(DateTime(2026, 12, 28, 22, 30)),
      );
      // dailyAt after scheduled time, already synced today at/after slot -> tomorrow
      expect(
        dailyAt
            .copyWith(lastSyncTime: () => DateTime(2026, 12, 28, 22, 31))
            .nextDueAt(DateTime(2026, 12, 28, 23)),
        equals(DateTime(2026, 12, 29, 22, 30)),
      );
    });
  });
}
