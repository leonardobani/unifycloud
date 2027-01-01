import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:unifycloud/src/services/oauth_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/resilient_secure_storage.dart';
import 'package:unifycloud/src/services/secure_config_service.dart';
import 'package:unifycloud/src/utils/url_utils.dart';

class _InMemorySecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _data = {};

  @override
  IOSOptions get iOptions => IOSOptions.defaultOptions;
  @override
  AndroidOptions get aOptions => AndroidOptions.defaultOptions;
  @override
  LinuxOptions get lOptions => LinuxOptions.defaultOptions;
  @override
  WindowsOptions get wOptions => WindowsOptions.defaultOptions;
  @override
  WebOptions get webOptions => WebOptions.defaultOptions;
  @override
  AppleOptions get mOptions => MacOsOptions.defaultOptions;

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

  @override
  Future<bool> containsKey({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _data.containsKey(key);

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      Map<String, String>.from(_data);

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _data.clear();
  }
}

class _ThrowingSecureStorage extends Fake implements FlutterSecureStorage {
  _ThrowingSecureStorage(this.error);
  final Object error;

  @override
  IOSOptions get iOptions => IOSOptions.defaultOptions;
  @override
  AndroidOptions get aOptions => AndroidOptions.defaultOptions;
  @override
  LinuxOptions get lOptions => LinuxOptions.defaultOptions;
  @override
  WindowsOptions get wOptions => WindowsOptions.defaultOptions;
  @override
  WebOptions get webOptions => WebOptions.defaultOptions;
  @override
  AppleOptions get mOptions => MacOsOptions.defaultOptions;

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
  }) async =>
      throw error;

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
      throw error;

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      throw error;

  @override
  Future<bool> containsKey({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      throw error;

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      throw error;

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      throw error;
}

Future<Uint8List> _testEncrypt(Uint8List plaintext, Uint8List key) async {
  final mask = sha256.convert(key).bytes;
  final cipher = Uint8List(plaintext.length);
  for (var i = 0; i < plaintext.length; i++) {
    cipher[i] = plaintext[i] ^ mask[i % mask.length];
  }
  final tag = Hmac(sha256, key).convert(cipher).bytes;
  return Uint8List.fromList([...utf8.encode('TST1'), ...tag, ...cipher]);
}

Future<Uint8List> _testDecrypt(Uint8List blob, Uint8List key) async {
  final header = utf8.decode(blob.sublist(0, 4));
  if (header != 'TST1') throw const FormatException('Bad header');
  final tag = blob.sublist(4, 36);
  final cipher = blob.sublist(36);
  final expectedTag = Hmac(sha256, key).convert(cipher).bytes;
  for (var i = 0; i < tag.length; i++) {
    if (tag[i] != expectedTag[i]) {
      throw const FormatException('Auth failed');
    }
  }
  final mask = sha256.convert(key).bytes;
  final plain = Uint8List(cipher.length);
  for (var i = 0; i < cipher.length; i++) {
    plain[i] = cipher[i] ^ mask[i % mask.length];
  }
  return plain;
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

  group('ResilientLinuxSecureStorage Fallback & Migration Tests', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('unifycloud_vault_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('uses primary directly and never creates fallback files when Secret Service works', () async {
      final vaultDirPath = p.join(tempDir.path, 'vault');
      final primary = _InMemorySecureStorage();
      final storage = ResilientLinuxSecureStorage(
        primary: primary,
        isLinuxOverride: () => true,
        fallbackDirPathOverride: vaultDirPath,
        machineIdOverride: 'machine-123',
        encryptOverride: _testEncrypt,
        decryptOverride: _testDecrypt,
      );

      await storage.write(key: 'k1', value: 'v1');
      expect(await storage.read(key: 'k1'), 'v1');
      expect(await storage.containsKey(key: 'k1'), isTrue);
      expect(await storage.readAll(), {'k1': 'v1'});
      await storage.delete(key: 'k1');
      expect(await storage.read(key: 'k1'), isNull);

      expect(storage.isUsingFallback, isFalse);
      expect(Directory(vaultDirPath).existsSync(), isFalse);
    });

    test('falls back on LibsecretError, persists encrypted vault with 0700/0600 perms, and handles concurrent writes', () async {
      final vaultDirPath = p.join(tempDir.path, 'vault');
      final error = PlatformException(
        code: 'Libsecret error',
        message: 'secret_password_lookupv_sync: Failed to communicate with secret portal',
      );

      final storage1 = ResilientLinuxSecureStorage(
        primary: _ThrowingSecureStorage(error),
        isLinuxOverride: () => true,
        fallbackDirPathOverride: vaultDirPath,
        machineIdOverride: 'machine-abc',
        encryptOverride: _testEncrypt,
        decryptOverride: _testDecrypt,
      );

      // Concurrent writes must not clobber one another
      await Future.wait([
        storage1.write(key: 'token', value: 'super-secret-oauth-token'),
        storage1.write(key: 'settings', value: '{"theme":"cosmic"}'),
        storage1.write(key: 'favorites', value: '["Photos"]'),
      ]);

      expect(storage1.isUsingFallback, isTrue);

      final vaultFile = File(p.join(vaultDirPath, 'vault.enc'));
      final keyFile = File(p.join(vaultDirPath, 'vault.key'));
      expect(vaultFile.existsSync(), isTrue);
      expect(keyFile.existsSync(), isTrue);

      // No plaintext written to disk
      final rawVaultBytes = await vaultFile.readAsBytes();
      final rawVaultString = latin1.decode(rawVaultBytes);
      expect(rawVaultString, isNot(contains('super-secret-oauth-token')));
      expect(rawVaultString, isNot(contains('cosmic')));

      if (Platform.isLinux) {
        final dirMode = (await FileStat.stat(vaultDirPath)).mode & 0x1ff;
        final vaultMode = (await FileStat.stat(vaultFile.path)).mode & 0x1ff;
        final keyMode = (await FileStat.stat(keyFile.path)).mode & 0x1ff;
        expect(dirMode, equals(0x1c0)); // 0700
        expect(vaultMode, equals(0x180)); // 0600
        expect(keyMode, equals(0x180)); // 0600
      }

      // Fresh instance pointing at the same dir recovers all keys
      final storage2 = ResilientLinuxSecureStorage(
        primary: _ThrowingSecureStorage(error),
        isLinuxOverride: () => true,
        fallbackDirPathOverride: vaultDirPath,
        machineIdOverride: 'machine-abc',
        encryptOverride: _testEncrypt,
        decryptOverride: _testDecrypt,
      );

      expect(await storage2.read(key: 'token'), 'super-secret-oauth-token');
      expect(await storage2.containsKey(key: 'settings'), isTrue);
      expect(await storage2.containsKey(key: 'missing'), isFalse);
      final all = await storage2.readAll();
      expect(all, {
        'token': 'super-secret-oauth-token',
        'settings': '{"theme":"cosmic"}',
        'favorites': '["Photos"]',
      });

      await storage2.delete(key: 'favorites');
      expect(await storage2.containsKey(key: 'favorites'), isFalse);
      expect(await storage2.read(key: 'token'), 'super-secret-oauth-token');

      await storage2.deleteAll();
      expect(await storage2.readAll(), isEmpty);
      expect(vaultFile.existsSync(), isFalse);
      expect(keyFile.existsSync(), isFalse);
    });

    test('fails closed on KeyringLocked and never creates fallback vault', () async {
      final vaultDirPath = p.join(tempDir.path, 'vault');
      final lockedError = PlatformException(
        code: 'KeyringLocked',
        message: 'KeyringLocked',
      );
      final storage = ResilientLinuxSecureStorage(
        primary: _ThrowingSecureStorage(lockedError),
        isLinuxOverride: () => true,
        fallbackDirPathOverride: vaultDirPath,
        machineIdOverride: 'machine-locked',
        encryptOverride: _testEncrypt,
        decryptOverride: _testDecrypt,
      );

      await expectLater(
        () => storage.read(key: 'token'),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'KeyringLocked')),
      );
      await expectLater(
        () => storage.write(key: 'token', value: 'new-val'),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'KeyringLocked')),
      );
      expect(storage.isUsingFallback, isFalse);
      expect(Directory(vaultDirPath).existsSync(), isFalse);
    });

    test('auto-migrates missing fallback keys back to primary and cleans up vault files when Secret Service recovers', () async {
      final vaultDirPath = p.join(tempDir.path, 'vault');
      final unavailable = PlatformException(
        code: 'Libsecret error',
        message: 'No Secret Service on bus',
      );

      // Populate fallback vault while Secret Service is unavailable
      final fallbackWriter = ResilientLinuxSecureStorage(
        primary: _ThrowingSecureStorage(unavailable),
        isLinuxOverride: () => true,
        fallbackDirPathOverride: vaultDirPath,
        machineIdOverride: 'machine-mig',
        encryptOverride: _testEncrypt,
        decryptOverride: _testDecrypt,
      );
      await fallbackWriter.write(key: 'migrated_key', value: 'from_fallback');
      await fallbackWriter.write(key: 'existing_key', value: 'stale_fallback');

      final vaultFile = File(p.join(vaultDirPath, 'vault.enc'));
      final keyFile = File(p.join(vaultDirPath, 'vault.key'));
      expect(vaultFile.existsSync(), isTrue);
      expect(keyFile.existsSync(), isTrue);

      // Secret Service is now available with a newer value for existing_key
      final recoveredPrimary = _InMemorySecureStorage();
      await recoveredPrimary.write(key: 'existing_key', value: 'fresh_primary');

      final recoveredStorage = ResilientLinuxSecureStorage(
        primary: recoveredPrimary,
        isLinuxOverride: () => true,
        fallbackDirPathOverride: vaultDirPath,
        machineIdOverride: 'machine-mig',
        encryptOverride: _testEncrypt,
        decryptOverride: _testDecrypt,
      );

      expect(await recoveredStorage.read(key: 'migrated_key'), 'from_fallback');
      expect(await recoveredPrimary.read(key: 'migrated_key'), 'from_fallback');
      expect(await recoveredPrimary.read(key: 'existing_key'), 'fresh_primary');
      expect(vaultFile.existsSync(), isFalse);
      expect(keyFile.existsSync(), isFalse);
      expect(recoveredStorage.isUsingFallback, isFalse);
    });

    test('native dart:ffi OpenSSL UCV1 encrypt/decrypt round-trip rejects tampering', () async {
      if (!Platform.isLinux) return;
      final vaultDirPath = p.join(tempDir.path, 'vault_ffi');
      final unavailable = PlatformException(
        code: 'Libsecret error',
        message: 'No Secret Service on bus',
      );
      final storage = ResilientLinuxSecureStorage(
        primary: _ThrowingSecureStorage(unavailable),
        isLinuxOverride: () => true,
        fallbackDirPathOverride: vaultDirPath,
        machineIdOverride: 'machine-ffi',
      );
      await storage.write(key: 'native_secret', value: 'hello-openssl-gcm');
      expect(await storage.read(key: 'native_secret'), 'hello-openssl-gcm');

      final key = Uint8List.fromList(List<int>.generate(32, (i) => i * 5 + 1));
      final plain = Uint8List.fromList(utf8.encode('ucv1-ffi-payload'));
      final blob = ResilientLinuxSecureStorage.encryptNativeUcv1(plain, key);
      expect(ResilientLinuxSecureStorage.decryptNativeUcv1(blob, key), equals(plain));

      // Flip magic byte -> must fail
      final badMagic = Uint8List.fromList(blob)..[0] ^= 0x01;
      expect(
        () => ResilientLinuxSecureStorage.decryptNativeUcv1(badMagic, key),
        throwsFormatException,
      );
      // Flip IV byte -> must fail
      final badIv = Uint8List.fromList(blob)..[6] ^= 0x40;
      expect(
        () => ResilientLinuxSecureStorage.decryptNativeUcv1(badIv, key),
        throwsFormatException,
      );
      // Flip GCM tag byte -> must fail
      final badTag = Uint8List.fromList(blob)..[20] ^= 0x80;
      expect(
        () => ResilientLinuxSecureStorage.decryptNativeUcv1(badTag, key),
        throwsFormatException,
      );
      // Flip ciphertext byte -> must fail
      final badCt = Uint8List.fromList(blob)..[34] ^= 0x04;
      expect(
        () => ResilientLinuxSecureStorage.decryptNativeUcv1(badCt, key),
        throwsFormatException,
      );
      // Wrong key -> must fail
      final wrongKey = Uint8List.fromList(key)..[31] ^= 0xFF;
      expect(
        () => ResilientLinuxSecureStorage.decryptNativeUcv1(blob, wrongKey),
        throwsFormatException,
      );
    });
  });
}
