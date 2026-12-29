import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

/// Callback type for AES-256-GCM encryption/decryption in tests or native bridge.
typedef VaultCipherFn = Future<Uint8List> Function(
  Uint8List input,
  Uint8List key,
);

/// Linux-resilient wrapper around [FlutterSecureStorage].
///
/// On Linux desktops (such as COSMIC, Sway, or minimal setups) where neither
/// `org.freedesktop.secrets` nor `org.freedesktop.impl.portal.Secret` is
/// available, `flutter_secure_storage_linux` fails with `LibsecretError`.
///
/// - When the host keyring is **locked** (`KeyringLocked`), this wrapper fails
///   closed and rethrows so we never split-brain into an empty vault.
/// - When the Secret Service / Secret Portal is genuinely **unavailable**, it
///   falls back transparently to an AES-256-GCM encrypted local vault
///   (`vault.enc` + `vault.key` with `0700`/`0600` permissions) keyed with a
///   random 32-byte key derived with `/etc/machine-id`.
/// - When a Secret Service becomes available on a later launch, any keys stored
///   in the fallback vault that are missing from the keyring are auto-migrated
///   back and the fallback files are removed.
class ResilientLinuxSecureStorage extends FlutterSecureStorage {
  ResilientLinuxSecureStorage({
    required this.primary,
    @visibleForTesting this._isLinuxOverride,
    @visibleForTesting this._fallbackDirPathOverride,
    @visibleForTesting this._machineIdOverride,
    @visibleForTesting this._encryptOverride,
    @visibleForTesting this._decryptOverride,
  }) : super(
          iOptions: primary.iOptions,
          aOptions: primary.aOptions,
          lOptions: primary.lOptions,
          wOptions: primary.wOptions,
          webOptions: primary.webOptions,
          mOptions: primary.mOptions,
        );

  static const MethodChannel _channel =
      MethodChannel('dev.leonardobani.unifycloud/linux_vault_fallback');
  static const String _appId = 'dev.leonardobani.unifycloud';
  static const String _vaultFileName = 'vault.enc';
  static const String _keyFileName = 'vault.key';

  final FlutterSecureStorage primary;
  final bool Function()? _isLinuxOverride;
  final String? _fallbackDirPathOverride;
  final String? _machineIdOverride;
  final VaultCipherFn? _encryptOverride;
  final VaultCipherFn? _decryptOverride;

  bool _usingFallback = false;
  bool _loggedFallback = false;
  bool _checkedMigration = false;
  Future<void> _opQueue = Future<void>.value();

  /// Whether the fallback encrypted vault is currently active for this instance.
  @visibleForTesting
  bool get isUsingFallback => _usingFallback;

  bool get _shouldGuardLinux {
    if (_isLinuxOverride != null) return _isLinuxOverride();
    if (kIsWeb) return false;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
    return Platform.isLinux;
  }

  /// Returns `true` if [error] indicates the host keyring exists but is locked.
  ///
  /// Callers MUST fail closed on locked keyrings rather than falling back.
  static bool isKeyringLockedError(Object error) {
    if (error is! PlatformException) return false;
    final code = error.code.toLowerCase();
    if (code == 'keyringlocked') return true;
    final msg = (error.message ?? '').toLowerCase();
    return msg.contains('keyringlocked') || msg.contains('locked');
  }

  /// Returns `true` if [error] indicates the Linux Secret Service / Secret
  /// Portal is unavailable (not locked).
  static bool isSecretServiceUnavailableError(Object error) {
    if (error is MissingPluginException) return true;
    if (error is! PlatformException) return false;
    if (isKeyringLockedError(error)) return false;

    final code = error.code;
    if (code == 'Libsecret error' || code == 'StorageError') return true;

    final lowerCode = code.toLowerCase();
    final lowerMsg = (error.message ?? '').toLowerCase();
    final combined = '$lowerCode $lowerMsg';
    return combined.contains('libsecret') ||
        combined.contains('secret') ||
        combined.contains('org.freedesktop.secrets') ||
        combined.contains('portal') ||
        combined.contains('dbus') ||
        combined.contains('keyring');
  }

  void _activateFallback(Object error) {
    _usingFallback = true;
    if (!_loggedFallback) {
      _loggedFallback = true;
      debugPrint(
        '[ResilientLinuxSecureStorage] Secret Service unavailable ($error); '
        'using AES-256-GCM encrypted local vault fallback.',
      );
    }
  }

  Future<T> _enqueueFallbackOp<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opQueue = _opQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, stack) {
        completer.completeError(e, stack);
      }
    });
    return completer.future;
  }

  Directory _resolveVaultDir() {
    final override = _fallbackDirPathOverride;
    if (override != null && override.isNotEmpty) {
      return Directory(override);
    }
    final xdgDataHome = Platform.environment['XDG_DATA_HOME'];
    if (xdgDataHome != null && xdgDataHome.trim().isNotEmpty) {
      return Directory(p.join(xdgDataHome.trim(), _appId));
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.trim().isNotEmpty) {
      return Directory(p.join(home.trim(), '.local', 'share', _appId));
    }
    throw StateError(
      'Unable to determine Linux data directory for fallback vault',
    );
  }

  File _vaultFile(Directory dir) => File(p.join(dir.path, _vaultFileName));
  File _keyFile(Directory dir) => File(p.join(dir.path, _keyFileName));

  Future<void> _chmod(String targetPath, String mode) async {
    try {
      await Process.run('chmod', [mode, targetPath]);
    } catch (_) {
      // Best-effort if chmod is unavailable.
    }
  }

  Future<Directory> _ensureVaultDir() async {
    final dir = _resolveVaultDir();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    await _chmod(dir.path, '0700');
    return dir;
  }

  Future<void> _writeFileAtomically(
    File destination,
    List<int> bytes, {
    required bool secretBeforeWrite,
  }) async {
    final rng = Random.secure();
    final tmpPath =
        '${destination.path}.tmp.${rng.nextInt(0x7fffffff).toRadixString(16)}';
    final tmpFile = File(tmpPath);
    try {
      if (secretBeforeWrite) {
        await tmpFile.create();
        await _chmod(tmpFile.path, '0600');
        await tmpFile.writeAsBytes(bytes, flush: true);
      } else {
        await tmpFile.writeAsBytes(bytes, flush: true);
        await _chmod(tmpFile.path, '0600');
      }
      await tmpFile.rename(destination.path);
    } catch (_) {
      try {
        if (tmpFile.existsSync()) {
          await tmpFile.delete();
        }
      } catch (_) {}
      rethrow;
    }
  }

  String _readMachineId() {
    final override = _machineIdOverride;
    if (override != null) return override;
    for (final candidate in const [
      '/etc/machine-id',
      '/var/lib/dbus/machine-id',
    ]) {
      try {
        final file = File(candidate);
        if (file.existsSync()) {
          final value = file.readAsStringSync().trim();
          if (value.isNotEmpty) return value;
        }
      } catch (_) {}
    }
    return '';
  }

  Future<Uint8List> _loadOrCreateDerivedKey(
    Directory dir, {
    required bool createIfMissing,
  }) async {
    final keyFile = _keyFile(dir);
    Uint8List rawKey;
    if (keyFile.existsSync()) {
      final decoded = base64Decode((await keyFile.readAsString()).trim());
      if (decoded.length != 32) {
        throw const FormatException('Fallback vault key has invalid length');
      }
      rawKey = Uint8List.fromList(decoded);
    } else {
      if (!createIfMissing) {
        throw StateError('Fallback vault key missing');
      }
      final rng = Random.secure();
      rawKey = Uint8List.fromList(
        List<int>.generate(32, (_) => rng.nextInt(256)),
      );
      await _writeFileAtomically(
        keyFile,
        utf8.encode(base64Encode(rawKey)),
        secretBeforeWrite: true,
      );
    }

    final machineId = _readMachineId();
    final prefix = utf8.encode('$_appId:vault:v1:$machineId:');
    final material = Uint8List(prefix.length + rawKey.length)
      ..setAll(0, prefix)
      ..setAll(prefix.length, rawKey);
    return Uint8List.fromList(sha256.convert(material).bytes);
  }

  Future<Uint8List> _encrypt(Uint8List plaintext, Uint8List key) async {
    final override = _encryptOverride;
    if (override != null) {
      return override(plaintext, key);
    }
    final result = await _channel.invokeMethod<Uint8List>('encrypt', {
      'plaintext': plaintext,
      'key': key,
    });
    if (result == null) {
      throw StateError('Native vault encrypt returned null');
    }
    return result;
  }

  Future<Uint8List> _decrypt(Uint8List blob, Uint8List key) async {
    final override = _decryptOverride;
    if (override != null) {
      return override(blob, key);
    }
    final result = await _channel.invokeMethod<Uint8List>('decrypt', {
      'blob': blob,
      'key': key,
    });
    if (result == null) {
      throw StateError('Native vault decrypt returned null');
    }
    return result;
  }

  Future<Map<String, String>> _readFallbackMapUnlocked() async {
    final dir = _resolveVaultDir();
    final vaultFile = _vaultFile(dir);
    if (!vaultFile.existsSync()) {
      return <String, String>{};
    }
    final blob = await vaultFile.readAsBytes();
    if (blob.isEmpty) {
      return <String, String>{};
    }
    final key = await _loadOrCreateDerivedKey(dir, createIfMissing: false);
    final plainBytes = await _decrypt(blob, key);
    final decoded = jsonDecode(utf8.decode(plainBytes));
    if (decoded is! Map) {
      return <String, String>{};
    }
    return decoded.map(
      (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
    );
  }

  Future<void> _writeFallbackMapUnlocked(Map<String, String> map) async {
    final dir = await _ensureVaultDir();
    final key = await _loadOrCreateDerivedKey(dir, createIfMissing: true);
    final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(map)));
    final blob = await _encrypt(plainBytes, key);
    await _writeFileAtomically(
      _vaultFile(dir),
      blob,
      secretBeforeWrite: false,
    );
  }

  Future<void> _deleteFallbackFilesUnlocked() async {
    try {
      final dir = _resolveVaultDir();
      final vaultFile = _vaultFile(dir);
      final keyFile = _keyFile(dir);
      if (vaultFile.existsSync()) {
        await vaultFile.delete();
      }
      if (keyFile.existsSync()) {
        await keyFile.delete();
      }
    } catch (_) {
      // Best-effort cleanup.
    }
  }

  Future<void> _migrateFallbackIfPresent({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (_checkedMigration || _usingFallback) return;
    _checkedMigration = true;

    try {
      final dir = _resolveVaultDir();
      if (!_vaultFile(dir).existsSync()) {
        return;
      }

      await _enqueueFallbackOp(() async {
        final fallbackData = await _readFallbackMapUnlocked();
        if (fallbackData.isEmpty) {
          await _deleteFallbackFilesUnlocked();
          return;
        }
        final existing = await primary.readAll(
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        for (final entry in fallbackData.entries) {
          if (!existing.containsKey(entry.key)) {
            await primary.write(
              key: entry.key,
              value: entry.value,
              iOptions: iOptions,
              aOptions: aOptions,
              lOptions: lOptions,
              webOptions: webOptions,
              mOptions: mOptions,
              wOptions: wOptions,
            );
          }
        }
        await _deleteFallbackFilesUnlocked();
        debugPrint(
          '[ResilientLinuxSecureStorage] Migrated ${fallbackData.length} '
          'key(s) from fallback vault back to Secret Service.',
        );
      });
    } catch (e) {
      // Never fail a caller's read if migration fails.
      debugPrint(
        '[ResilientLinuxSecureStorage] Fallback migration skipped: $e',
      );
    }
  }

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
    if (!_shouldGuardLinux) {
      await primary.write(
        key: key,
        value: value,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      return;
    }

    if (value == null) {
      await delete(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      return;
    }

    if (!_usingFallback) {
      try {
        await primary.write(
          key: key,
          value: value,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        return;
      } catch (e) {
        if (!isSecretServiceUnavailableError(e)) rethrow;
        _activateFallback(e);
      }
    }

    await _enqueueFallbackOp(() async {
      final map = await _readFallbackMapUnlocked();
      map[key] = value;
      await _writeFallbackMapUnlocked(map);
    });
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
  }) async {
    if (!_shouldGuardLinux) {
      return primary.read(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }

    if (!_usingFallback) {
      try {
        final primaryValue = await primary.read(
          key: key,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        if (!_checkedMigration) {
          await _migrateFallbackIfPresent(
            iOptions: iOptions,
            aOptions: aOptions,
            lOptions: lOptions,
            webOptions: webOptions,
            mOptions: mOptions,
            wOptions: wOptions,
          );
          if (primaryValue == null) {
            return await primary.read(
              key: key,
              iOptions: iOptions,
              aOptions: aOptions,
              lOptions: lOptions,
              webOptions: webOptions,
              mOptions: mOptions,
              wOptions: wOptions,
            );
          }
        }
        return primaryValue;
      } catch (e) {
        if (!isSecretServiceUnavailableError(e)) rethrow;
        _activateFallback(e);
      }
    }

    return _enqueueFallbackOp(() async {
      final map = await _readFallbackMapUnlocked();
      return map[key];
    });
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
  }) async {
    if (!_shouldGuardLinux) {
      return primary.containsKey(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }

    if (!_usingFallback) {
      try {
        final exists = await primary.containsKey(
          key: key,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        if (!_checkedMigration) {
          await _migrateFallbackIfPresent(
            iOptions: iOptions,
            aOptions: aOptions,
            lOptions: lOptions,
            webOptions: webOptions,
            mOptions: mOptions,
            wOptions: wOptions,
          );
          if (!exists) {
            return await primary.containsKey(
              key: key,
              iOptions: iOptions,
              aOptions: aOptions,
              lOptions: lOptions,
              webOptions: webOptions,
              mOptions: mOptions,
              wOptions: wOptions,
            );
          }
        }
        return exists;
      } catch (e) {
        if (!isSecretServiceUnavailableError(e)) rethrow;
        _activateFallback(e);
      }
    }

    return _enqueueFallbackOp(() async {
      final map = await _readFallbackMapUnlocked();
      return map.containsKey(key);
    });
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
    if (!_shouldGuardLinux) {
      await primary.delete(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      return;
    }

    if (!_usingFallback) {
      try {
        await primary.delete(
          key: key,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        return;
      } catch (e) {
        if (!isSecretServiceUnavailableError(e)) rethrow;
        _activateFallback(e);
      }
    }

    await _enqueueFallbackOp(() async {
      final map = await _readFallbackMapUnlocked();
      if (map.remove(key) != null) {
        await _writeFallbackMapUnlocked(map);
      }
    });
  }

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!_shouldGuardLinux) {
      return primary.readAll(
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }

    if (!_usingFallback) {
      try {
        final values = await primary.readAll(
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        if (!_checkedMigration) {
          await _migrateFallbackIfPresent(
            iOptions: iOptions,
            aOptions: aOptions,
            lOptions: lOptions,
            webOptions: webOptions,
            mOptions: mOptions,
            wOptions: wOptions,
          );
          return await primary.readAll(
            iOptions: iOptions,
            aOptions: aOptions,
            lOptions: lOptions,
            webOptions: webOptions,
            mOptions: mOptions,
            wOptions: wOptions,
          );
        }
        return values;
      } catch (e) {
        if (!isSecretServiceUnavailableError(e)) rethrow;
        _activateFallback(e);
      }
    }

    return _enqueueFallbackOp(_readFallbackMapUnlocked);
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
    if (!_shouldGuardLinux) {
      await primary.deleteAll(
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      return;
    }

    if (!_usingFallback) {
      try {
        await primary.deleteAll(
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        // Always wipe fallback vault files too so no stale encrypted secrets linger.
        await _enqueueFallbackOp(_deleteFallbackFilesUnlocked);
        return;
      } catch (e) {
        if (!isSecretServiceUnavailableError(e)) rethrow;
        _activateFallback(e);
      }
    }

    await _enqueueFallbackOp(_deleteFallbackFilesUnlocked);
  }
}
