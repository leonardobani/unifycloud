import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'resilient_secure_storage.dart';

/// Riverpod provider for [SecureConfigService].
final secureConfigServiceProvider = Provider<SecureConfigService>((ref) {
  return SecureConfigService();
});

/// Service responsible for managing encrypted credentials and configurations
/// in native Keychains/Keystores without writing plaintext files to disk.
class SecureConfigService {

  SecureConfigService([FlutterSecureStorage? storage])
      : _storage = storage ?? defaultStorage;
  static const FlutterSecureStorage platformDefaultStorage =
      FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
    ),
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );

  static final FlutterSecureStorage defaultStorage = ResilientLinuxSecureStorage(
    primary: platformDefaultStorage,
  );

  final FlutterSecureStorage _storage;
  static const String _configKey = 'unifycloud_rclone_config_encrypted';

  /// Saves the complete Rclone INI configuration into encrypted secure storage.
  Future<void> saveEncryptedConfig(String configContent) async {
    await _storage.write(key: _configKey, value: configContent);
  }

  /// Loads the decrypted Rclone INI configuration from secure storage.
  ///
  /// Returns `null` if no configuration has been stored yet.
  Future<String?> loadEncryptedConfig() async {
    return await _storage.read(key: _configKey);
  }

  /// Deletes the encrypted configuration from secure storage (e.g. on logout/reset).
  Future<void> clearConfig() async {
    await _storage.delete(key: _configKey);
  }
}
