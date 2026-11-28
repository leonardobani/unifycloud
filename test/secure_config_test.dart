import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/services/oauth_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';
import 'package:unifycloud/src/utils/url_utils.dart';

class _InMemorySecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _data = {};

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
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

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
      _data[key];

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
    _data.remove(key);
  }
}

void main() {
  group('In-Memory Rclone Configuration & Security Tests', () {
    late RcloneService rcloneService;

    setUp(() async {
      rcloneService = RcloneService();
      await rcloneService.init();
      await rcloneService.loadConfigInMemory('');
    });

    test('loads INI configuration directly into memory and preserves all remote options', () async {
      const sampleIni = '''
[test_drive]
type = drive
client_id = fake-client-id
token = {"access_token":"fake_token","token_type":"Bearer"}

[test_sftp]
type = sftp
host = test.example.com
user = testuser
''';

      final remotes = await rcloneService.loadConfigInMemory(sampleIni);
      expect(remotes, containsAll(['test_drive', 'test_sftp']));

      final list = await rcloneService.listRemotes();
      expect(list.map((r) => r.name), containsAll(['test_drive', 'test_sftp']));

      final exported = await rcloneService.exportConfigInMemory();
      expect(exported, contains('[test_drive]'));
      expect(exported, contains('client_id = fake-client-id'));
      expect(exported, contains('[test_sftp]'));
      expect(exported, contains('host = test.example.com'));
      expect(exported, contains('user = testuser'));
    });

    test('SetRemoteConfig, ExportConfigInMemory, and DeleteRemote manage isolated lifecycle', () async {
      await rcloneService.setRemoteConfig(
        remoteName: 'dynamic_dropbox',
        remoteType: 'dropbox',
        options: {
          'token': '{"access_token":"sl.xyz123","token_type":"bearer"}',
        },
      );

      final remotes = await rcloneService.listRemotes();
      expect(remotes.any((r) => r.name == 'dynamic_dropbox' && r.type == 'dropbox'), isTrue);

      final exportedIni = await rcloneService.exportConfigInMemory();
      expect(exportedIni, contains('[dynamic_dropbox]'));
      expect(exportedIni, contains('type = dropbox'));
      expect(exportedIni, contains('"access_token":"sl.xyz123"'));

      await rcloneService.deleteRemote('dynamic_dropbox');
      final remotesAfter = await rcloneService.listRemotes();
      expect(remotesAfter.any((r) => r.name == 'dynamic_dropbox'), isFalse);

      final exportedAfter = await rcloneService.exportConfigInMemory();
      expect(exportedAfter, isNot(contains('[dynamic_dropbox]')));
    });
  });

  group('OAuthService.buildAuthUrl Strict Tests', () {
    final oauthService = OAuthService();

    test('builds Google Drive auth URL with access_type=offline and scopes', () {
      final config = OAuthService.supportedProviders['drive']!;
      final url = oauthService.buildAuthUrl(
        config: config,
        clientId: 'my-client-id.apps.googleusercontent.com',
        redirectUri: 'http://127.0.0.1:53682/',
        state: 'xyz_state_123',
        codeChallenge: 'pkce_challenge_abc',
      );

      expect(url.scheme, equals('https'));
      expect(url.host, equals('accounts.google.com'));
      expect(url.queryParameters['client_id'], equals('my-client-id.apps.googleusercontent.com'));
      expect(url.queryParameters['redirect_uri'], equals('http://127.0.0.1:53682/'));
      expect(url.queryParameters['state'], equals('xyz_state_123'));
      expect(url.queryParameters['response_type'], equals('code'));
      expect(url.queryParameters['access_type'], equals('offline'));
      expect(url.queryParameters['prompt'], equals('consent'));
      expect(url.queryParameters['scope'], equals('https://www.googleapis.com/auth/drive'));
      expect(url.queryParameters['code_challenge'], equals('pkce_challenge_abc'));
      expect(url.queryParameters['code_challenge_method'], equals('S256'));
    });

    test('builds OneDrive auth URL without access_type and omits empty optional params', () {
      final config = OAuthService.supportedProviders['onedrive']!;
      final url = oauthService.buildAuthUrl(
        config: config,
        clientId: 'onedrive-client-id',
        redirectUri: 'http://localhost:53682/',
        codeChallenge: '',
      );

      expect(url.host, equals('login.microsoftonline.com'));
      expect(url.queryParameters['client_id'], equals('onedrive-client-id'));
      expect(url.queryParameters['scope'], contains('Files.ReadWrite.All'));
      expect(url.queryParameters.containsKey('access_type'), isFalse);
      expect(url.queryParameters.containsKey('state'), isFalse);
      expect(url.queryParameters.containsKey('code_challenge'), isFalse);
      expect(url.queryParameters.containsKey('code_challenge_method'), isFalse);
    });

    test('builds Dropbox auth URL omitting empty scope and access_type', () {
      final config = OAuthService.supportedProviders['dropbox']!;
      final url = oauthService.buildAuthUrl(
        config: config,
        clientId: 'dropbox-client-id',
        redirectUri: 'http://localhost:53682/',
        state: 'db_state',
      );

      expect(url.host, equals('www.dropbox.com'));
      expect(url.queryParameters.containsKey('scope'), isFalse);
      expect(url.queryParameters.containsKey('access_type'), isFalse);
      expect(url.queryParameters['state'], equals('db_state'));
    });
  });

  group('UrlUtils Validation & Launch Safety Tests', () {
    test('isValidWebUrl accepts http/https with host and rejects unsafe or malformed URIs', () {
      expect(UrlUtils.isValidWebUrl(Uri.parse('https://example.com/a')), isTrue);
      expect(UrlUtils.isValidWebUrl(Uri.parse('http://localhost:53682/')), isTrue);
      expect(UrlUtils.isValidWebUrl(Uri.parse('HTTPS://EXAMPLE.COM/path')), isTrue);

      expect(UrlUtils.isValidWebUrl(Uri()), isFalse);
      expect(UrlUtils.isValidWebUrl(Uri.parse('file:///etc/passwd')), isFalse);
      expect(UrlUtils.isValidWebUrl(Uri.parse('javascript:alert(1)')), isFalse);
      expect(UrlUtils.isValidWebUrl(Uri.parse('ftp://files.example.com/a')), isFalse);
      expect(UrlUtils.isValidWebUrl(Uri.parse('mailto:test@example.com')), isFalse);
      expect(UrlUtils.isValidWebUrl(Uri.parse('https://')), isFalse);
      expect(UrlUtils.isValidWebUrl(Uri.parse('https://:8080/path')), isFalse);
    });

    test('openWebUrl immediately returns false for invalid or non-web URLs', () async {
      expect(await UrlUtils.openWebUrl(Uri.parse('file:///etc/passwd')), isFalse);
      expect(await UrlUtils.openWebUrl(Uri.parse('javascript:alert(1)')), isFalse);
      expect(await UrlUtils.openWebUrl(Uri.parse('ftp://example.com')), isFalse);
      expect(await UrlUtils.openWebUrl(Uri()), isFalse);
    });
  });

  group('SecureConfigService CRUD Tests', () {
    test('saves, overwrites, loads, and clears encrypted config from secure storage', () async {
      final storage = _InMemorySecureStorage();
      final service = SecureConfigService(storage);

      // Initially empty
      expect(await service.loadEncryptedConfig(), isNull);

      // Save & read back
      const ini1 = '[Drive]\ntype = drive\n';
      await service.saveEncryptedConfig(ini1);
      expect(await service.loadEncryptedConfig(), equals(ini1));

      // Overwrite
      const ini2 = '[OneDrive]\ntype = onedrive\n';
      await service.saveEncryptedConfig(ini2);
      expect(await service.loadEncryptedConfig(), equals(ini2));

      // Clear
      await service.clearConfig();
      expect(await service.loadEncryptedConfig(), isNull);
    });
  });
}
