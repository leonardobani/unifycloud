import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';

class _FakeRcloneService extends Fake implements RcloneService {
  String currentIni = '';
  List<CloudRemote> remotes = [];
  final Map<String, StorageQuota?> quotas = {};
  final Set<String> aboutErrorsFor = {};
  bool throwOnListRemotes = false;
  bool throwOnSetRemote = false;
  bool throwOnDeleteRemote = false;

  int loadConfigCalls = 0;
  String? lastLoadedIni;
  String? lastSetRemoteName;
  String? lastSetRemoteType;
  Map<String, String>? lastSetOptions;
  String? lastDeletedRemote;

  @override
  Future<String> exportConfigInMemory() async => currentIni;

  @override
  Future<List<String>> loadConfigInMemory(String configContent) async {
    loadConfigCalls++;
    lastLoadedIni = configContent;
    currentIni = configContent;
    return remotes.map((r) => r.name).toList();
  }

  @override
  Future<List<CloudRemote>> listRemotes() async {
    if (throwOnListRemotes) {
      throw Exception('Rclone listRemotes failed');
    }
    return List<CloudRemote>.from(remotes);
  }

  @override
  Future<StorageQuota?> getRemoteAbout(String remote) async {
    if (aboutErrorsFor.contains(remote)) {
      throw Exception('Quota unavailable for $remote');
    }
    return quotas[remote];
  }

  @override
  Future<void> setRemoteConfig({
    required String remoteName,
    required String remoteType,
    Map<String, String> options = const {},
  }) async {
    if (throwOnSetRemote) {
      throw Exception('Failed to set remote');
    }
    lastSetRemoteName = remoteName;
    lastSetRemoteType = remoteType;
    lastSetOptions = Map<String, String>.from(options);
    remotes = [
      ...remotes.where((r) => r.name != remoteName),
      CloudRemote(name: remoteName, type: remoteType),
    ];
    currentIni = '$currentIni\n[$remoteName]\ntype = $remoteType\n';
  }

  @override
  Future<void> deleteRemote(String remoteName) async {
    if (throwOnDeleteRemote) {
      throw Exception('Failed to delete remote');
    }
    lastDeletedRemote = remoteName;
    remotes = remotes.where((r) => r.name != remoteName).toList();
    currentIni = '[remaining]\n';
  }
}

class _FakeSecureConfigService extends Fake implements SecureConfigService {
  final List<String> savedConfigs = [];

  @override
  Future<void> saveEncryptedConfig(String configContent) async {
    savedConfigs.add(configContent);
  }
}

void main() {
  group('CloudAccountsState Tests', () {
    test('handles empty remotes, missing quotas, and copyWith clearing error', () {
      const emptyState = CloudAccountsState();
      expect(emptyState.hasStorageData, isFalse);
      expect(emptyState.totalStorageBytes, equals(0));
      expect(emptyState.usedStorageBytes, equals(0));
      expect(emptyState.freeStorageBytes, equals(0));
      expect(emptyState.usedStoragePercentage, equals(0.0));

      const noQuotaState = CloudAccountsState(
        remotes: [
          CloudRemote(name: 'SFTP', type: 'sftp'),
          CloudRemote(name: 'NoData', type: 'drive', quota: StorageQuota()),
        ],
        error: 'previous error',
      );
      expect(noQuotaState.hasStorageData, isFalse);
      expect(noQuotaState.usedStoragePercentage, equals(0.0));

      final cleared = noQuotaState.copyWith(isLoading: true);
      expect(cleared.isLoading, isTrue);
      expect(cleared.error, isNull);
    });
  });

  group('CloudAccountsNotifier Tests', () {
    test('loadRemotes auto-heals malformed INI tokens, persists healed config, and tolerates per-remote quota errors', () async {
      final fakeRclone = _FakeRcloneService()
        ..currentIni = '''
[GoogleDrive]
type = drive
token = {access_token: ya29.corrupted, token_type: Bearer, expires_in: 3600}
'''
        ..remotes = const [
          CloudRemote(name: 'GoogleDrive', type: 'drive'),
          CloudRemote(name: 'BrokenQuota', type: 'onedrive'),
        ]
        ..quotas['GoogleDrive'] = const StorageQuota(total: 1000, used: 400, free: 600)
        ..aboutErrorsFor.add('BrokenQuota');
      final fakeSecure = _FakeSecureConfigService();

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          secureConfigServiceProvider.overrideWithValue(fakeSecure),
        ],
      );
      addTearDown(container.dispose);

      // Initial build schedules microtask loadRemotes
      expect(container.read(cloudAccountsProvider).isLoading, isTrue);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final state = container.read(cloudAccountsProvider);
      expect(state.isLoading, isFalse);
      expect(state.error, isNull);
      expect(state.remotes, hasLength(2));
      expect(state.remotes[0].quota?.used, equals(400));
      expect(state.remotes[1].quota, isNull);

      // Auto-heal ran loadConfigInMemory and persisted sanitized INI
      expect(fakeRclone.loadConfigCalls, equals(1));
      expect(fakeRclone.lastLoadedIni, contains('"access_token":"ya29.corrupted"'));
      expect(fakeSecure.savedConfigs, hasLength(1));
      expect(fakeSecure.savedConfigs.single, contains('"access_token":"ya29.corrupted"'));
    });

    test('loadRemotes sets error state when listRemotes fails', () async {
      final fakeRclone = _FakeRcloneService()..throwOnListRemotes = true;
      final fakeSecure = _FakeSecureConfigService();

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          secureConfigServiceProvider.overrideWithValue(fakeSecure),
        ],
      );
      addTearDown(container.dispose);

      await container.read(cloudAccountsProvider.notifier).loadRemotes();
      final state = container.read(cloudAccountsProvider);
      expect(state.isLoading, isFalse);
      expect(state.error, contains('Rclone listRemotes failed'));
    });

    test('addRemote normalizes token JSON, persists config, refreshes remotes, and rethrows errors', () async {
      final fakeRclone = _FakeRcloneService();
      final fakeSecure = _FakeSecureConfigService();

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          secureConfigServiceProvider.overrideWithValue(fakeSecure),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(cloudAccountsProvider.notifier);
      await Future<void>.delayed(Duration.zero);

      await notifier.addRemote(
        name: 'MyDrive',
        type: 'drive',
        options: {
          'token': '{access_token: ya29.raw, token_type: Bearer, expires_in: 3600}',
        },
      );

      expect(fakeRclone.lastSetRemoteName, equals('MyDrive'));
      expect(fakeRclone.lastSetRemoteType, equals('drive'));
      expect(fakeRclone.lastSetOptions!['token'], startsWith('{"'));
      expect(fakeRclone.lastSetOptions!['token'], contains('"access_token":"ya29.raw"'));
      expect(fakeSecure.savedConfigs, isNotEmpty);
      expect(container.read(cloudAccountsProvider).remotes.map((r) => r.name), contains('MyDrive'));

      // Error path sets state.error and rethrows
      fakeRclone.throwOnSetRemote = true;
      await expectLater(
        () => notifier.addRemote(name: 'Bad', type: 'drive'),
        throwsA(isA<Exception>()),
      );
      expect(container.read(cloudAccountsProvider).isLoading, isFalse);
      expect(container.read(cloudAccountsProvider).error, contains('Failed to set remote'));
    });

    test('deleteRemote removes remote, saves config, refreshes, and rethrows errors', () async {
      final fakeRclone = _FakeRcloneService()
        ..remotes = const [CloudRemote(name: 'Drop', type: 'dropbox')];
      final fakeSecure = _FakeSecureConfigService();

      final container = ProviderContainer(
        overrides: [
          rcloneServiceProvider.overrideWithValue(fakeRclone),
          secureConfigServiceProvider.overrideWithValue(fakeSecure),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(cloudAccountsProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(cloudAccountsProvider).remotes, hasLength(1));

      await notifier.deleteRemote('Drop');
      expect(fakeRclone.lastDeletedRemote, equals('Drop'));
      expect(fakeSecure.savedConfigs, isNotEmpty);
      expect(container.read(cloudAccountsProvider).remotes, isEmpty);

      fakeRclone.throwOnDeleteRemote = true;
      await expectLater(
        () => notifier.deleteRemote('Drop'),
        throwsA(isA<Exception>()),
      );
      expect(container.read(cloudAccountsProvider).isLoading, isFalse);
      expect(container.read(cloudAccountsProvider).error, contains('Failed to delete remote'));
    });
  });
}
