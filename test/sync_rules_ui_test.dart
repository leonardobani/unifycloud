import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/models/sync_rule_model.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/providers/settings_provider.dart';
import 'package:unifycloud/src/providers/sync_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/ui/screens/sync_rules_screen.dart';
import 'package:unifycloud/src/ui/widgets/sync_rule_dialog.dart';

class _InMemorySyncStorage extends FlutterSecureStorage {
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

class _FakeSyncRcloneService extends Fake implements RcloneService {
  bool keepRunningUntilCancelled = false;
  final List<String> cancelledJobIds = [];
  final List<({String srcPath, String dstPath, String mode})> syncCalls = [];

  @override
  Future<TransferJob> startSync({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    String mode = 'copy',
  }) async {
    syncCalls.add((srcPath: srcPath, dstPath: dstPath, mode: mode));
    return TransferJob(
      id: 'sync_job_${syncCalls.length}',
      srcRemote: srcRemote,
      srcPath: srcPath,
      dstRemote: dstRemote,
      dstPath: dstPath,
      status: keepRunningUntilCancelled
          ? TransferStatus.running
          : TransferStatus.completed,
    );
  }

  @override
  Future<bool> cancelTransfer(String transferId) async {
    cancelledJobIds.add(transferId);
    return true;
  }

  @override
  Future<TransferJob?> getTransferProgress(String transferId) async {
    final isCancelled = cancelledJobIds.contains(transferId);
    final status = isCancelled
        ? TransferStatus.cancelled
        : (keepRunningUntilCancelled
            ? TransferStatus.running
            : TransferStatus.completed);
    return TransferJob(
      id: transferId,
      srcRemote: '',
      srcPath: '',
      dstRemote: 'gdrive',
      dstPath: '',
      status: status,
    );
  }
}

class _FakeCloudAccountsNotifier extends CloudAccountsNotifier {
  _FakeCloudAccountsNotifier(this._remotes);
  final List<CloudRemote> _remotes;

  @override
  CloudAccountsState build() => CloudAccountsState(remotes: _remotes);
}

void main() {
  Widget createTestApp({
    List<SyncRule> initialRules = const [],
    List<CloudRemote> initialRemotes = const [],
    _FakeSyncRcloneService? rclone,
    _InMemorySyncStorage? storage,
  }) {
    final usedStorage = storage ?? _InMemorySyncStorage();
    final usedRclone = rclone ?? _FakeSyncRcloneService();
    return ProviderScope(
      key: UniqueKey(),
      overrides: [
        settingsStorageProvider.overrideWithValue(usedStorage),
        rcloneServiceProvider.overrideWithValue(usedRclone),
        syncProvider.overrideWith(() => SyncNotifier(initialRules)),
        cloudAccountsProvider.overrideWith(
          () => _FakeCloudAccountsNotifier(initialRemotes),
        ),
      ],
      child: const MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: SyncRulesScreen(),
      ),
    );
  }

  group('SyncRulesScreen & SyncRuleDialog Widget Tests', () {
    testWidgets('Renders empty state and configured rule cards accurately',
        (tester) async {
      await tester.pumpWidget(createTestApp());
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Sync & Backup'), findsOneWidget);
      expect(find.text('No rules configured'), findsOneWidget);
      expect(find.text('Create New Rule'), findsOneWidget);
      expect(find.text('New Rule'), findsOneWidget);

      const rule = SyncRule(
        id: 'rule_1',
        name: 'Backup Foto DCIM',
        localPath: '/storage/emulated/0/DCIM',
        remote: 'gdrive',
        remotePath: 'Backup/Foto',
        lastStatus: SyncStatus.completed,
      );
      await tester.pumpWidget(createTestApp(initialRules: const [rule]));
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Backup Foto DCIM'), findsOneWidget);
      expect(find.text('/storage/emulated/0/DCIM'), findsOneWidget);
      expect(find.text('gdrive:Backup/Foto'), findsOneWidget);
      expect(find.text('Every hour'), findsOneWidget);
      expect(find.text('Incremental Backup'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Sync now'), findsOneWidget);
      expect(find.text('Sync All'), findsOneWidget);
    });

    testWidgets(
        'Creating, editing, toggling, and deleting a sync rule via SyncRuleDialog & menus',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _InMemorySyncStorage();
      await tester.pumpWidget(
        createTestApp(
          initialRemotes: const [
            CloudRemote(name: 'gdrive', type: 'drive'),
            CloudRemote(name: 'onedrive', type: 'onedrive'),
          ],
          storage: storage,
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      final l10n = AppLocalizations.of(
        tester.element(find.byType(SyncRulesScreen)),
      )!;

      // 1. Open dialog -> submitting without local folder triggers validator
      await tester.tap(find.text(l10n.newRule));
      await tester.pumpAndSettle();
      expect(find.byType(SyncRuleDialog), findsOneWidget);

      await tester.tap(find.text(l10n.saveRule));
      await tester.pumpAndSettle();
      expect(find.text(l10n.selectLocalFolderError), findsOneWidget);

      // 2. Fill rule fields and save -> rule card appears
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.ruleNameOptional),
        'Work Docs Backup',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.sourceLocalFolder),
        '/home/user/WorkDocs',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.remoteDestinationPath),
        '/Backups/Work/',
      );

      final saveBtn = find.widgetWithText(FilledButton, l10n.saveRule);
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.byType(SyncRuleDialog), findsNothing);
      expect(find.text('Work Docs Backup'), findsOneWidget);
      expect(find.text('gdrive:/Backups/Work/'), findsOneWidget);

      // 3. Edit existing rule via 3-dots popup menu -> updates name
      await tester.tap(find.byTooltip(l10n.ruleOptionsTooltip));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.edit));
      await tester.pumpAndSettle();
      expect(find.text(l10n.editRuleTitle), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, l10n.ruleNameOptional),
        'Work Docs Renamed',
      );
      await tester.ensureVisible(find.widgetWithText(FilledButton, l10n.updateRule));
      await tester.tap(find.widgetWithText(FilledButton, l10n.updateRule));
      await tester.pumpAndSettle();
      expect(find.text('Work Docs Renamed'), findsOneWidget);

      // 4. Toggle switch disables and re-enables rule
      final switchFinder = find.byType(Switch);
      expect(tester.widget<Switch>(switchFinder).value, isTrue);
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(switchFinder).value, isFalse);

      // 5. Delete rule via popup -> Cancel keeps card, Delete removes it
      await tester.tap(find.byTooltip(l10n.ruleOptionsTooltip));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.delete));
      await tester.pumpAndSettle();
      expect(find.text(l10n.deleteRuleTitle), findsOneWidget);
      await tester.tap(find.text(l10n.cancel));
      await tester.pumpAndSettle();
      expect(find.text('Work Docs Renamed'), findsOneWidget);

      await tester.tap(find.byTooltip(l10n.ruleOptionsTooltip));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.delete));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, l10n.delete));
      await tester.pumpAndSettle();
      expect(find.text('Work Docs Renamed'), findsNothing);
      expect(find.text(l10n.noRulesConfigured), findsOneWidget);
    });

    testWidgets(
        'Sync Now, Cancel, and Sync All dispatch backend sync and respect enabled state',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tempDir = Directory.systemTemp.createTempSync('sync_ui_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final syncDir1 = Directory(p.join(tempDir.path, 'docs'))..createSync();
      final syncDir2 = Directory(p.join(tempDir.path, 'disabled'))..createSync();

      final rclone = _FakeSyncRcloneService();
      final rules = [
        SyncRule(
          id: 'r_enabled',
          name: 'Docs Sync',
          localPath: syncDir1.path,
          remote: 'gdrive',
          remotePath: 'SyncDocs',
        ),
        SyncRule(
          id: 'r_disabled',
          name: 'Disabled Sync',
          localPath: syncDir2.path,
          remote: 'gdrive',
          remotePath: 'DisabledDocs',
          isEnabled: false,
        ),
      ];

      await tester.pumpWidget(
        createTestApp(
          initialRules: rules,
          initialRemotes: const [CloudRemote(name: 'gdrive', type: 'drive')],
          rclone: rclone,
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(SyncRulesScreen)),
      )!;

      // Tapping Sync All runs only enabled rules (1 call, skips disabled)
      await tester.tap(find.text(l10n.syncAll));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(rclone.syncCalls, hasLength(1));
      expect(rclone.syncCalls.first.dstPath, 'SyncDocs');

      // Keep job running until cancelled so Cancel button appears cleanly
      rclone.keepRunningUntilCancelled = true;

      await tester.tap(find.text(l10n.syncNow).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(l10n.cancel), findsOneWidget);

      await tester.tap(find.text(l10n.cancel));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(rclone.cancelledJobIds, ['sync_job_2']);
      expect(find.text(l10n.syncNow), findsNWidgets(2));
    });
  });
}
