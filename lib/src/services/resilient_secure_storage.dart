import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

/// Callback type for AES-256-GCM encryption/decryption in tests or native bridge.
typedef VaultCipherFn = Future<Uint8List> Function(
  Uint8List input,
  Uint8List key,
);

typedef _EvpCtxNewNative = ffi.Pointer<ffi.Void> Function();
typedef _EvpCtxNewDart = ffi.Pointer<ffi.Void> Function();
typedef _EvpCtxFreeNative = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _EvpCtxFreeDart = void Function(ffi.Pointer<ffi.Void>);
typedef _EvpAes256GcmNative = ffi.Pointer<ffi.Void> Function();
typedef _EvpAes256GcmDart = ffi.Pointer<ffi.Void> Function();
typedef _EvpInitExNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Uint8>,
  ffi.Pointer<ffi.Uint8>,
);
typedef _EvpInitExDart = int Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Uint8>,
  ffi.Pointer<ffi.Uint8>,
);
typedef _EvpUpdateNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Uint8>,
  ffi.Pointer<ffi.Int32>,
  ffi.Pointer<ffi.Uint8>,
  ffi.Int32,
);
typedef _EvpUpdateDart = int Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Uint8>,
  ffi.Pointer<ffi.Int32>,
  ffi.Pointer<ffi.Uint8>,
  int,
);
typedef _EvpFinalExNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Uint8>,
  ffi.Pointer<ffi.Int32>,
);
typedef _EvpFinalExDart = int Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Uint8>,
  ffi.Pointer<ffi.Int32>,
);
typedef _EvpCtrlNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Void>,
  ffi.Int32,
  ffi.Int32,
  ffi.Pointer<ffi.Void>,
);
typedef _EvpCtrlDart = int Function(
  ffi.Pointer<ffi.Void>,
  int,
  int,
  ffi.Pointer<ffi.Void>,
);
typedef _RandBytesNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Uint8>,
  ffi.Int32,
);
typedef _RandBytesDart = int Function(ffi.Pointer<ffi.Uint8>, int);

/// Direct OpenSSL `libcrypto` AES-256-GCM bridge using the UCV1 wire format
/// (`'UCV1'` + 12-byte IV + 16-byte GCM tag + ciphertext). Eliminates the need
/// for a MethodChannel round-trip for Linux fallback vault crypto.
class _LinuxOpenSslGcm {
  static const int _magicLen = 4;
  static const int _keyLen = 32;
  static const int _ivLen = 12;
  static const int _tagLen = 16;
  static const int _headerLen = _magicLen + _ivLen + _tagLen;
  static const List<int> _magic = [0x55, 0x43, 0x56, 0x31]; // 'UCV1'
  static const int _evpCtrlGcmSetIvLen = 0x9;
  static const int _evpCtrlGcmGetTag = 0x10;
  static const int _evpCtrlGcmSetTag = 0x11;

  static _LinuxOpenSslGcm? _instance;

  late final _EvpCtxNewDart _ctxNew;
  late final _EvpCtxFreeDart _ctxFree;
  late final _EvpAes256GcmDart _aes256Gcm;
  late final _EvpInitExDart _encryptInitEx;
  late final _EvpUpdateDart _encryptUpdate;
  late final _EvpFinalExDart _encryptFinalEx;
  late final _EvpInitExDart _decryptInitEx;
  late final _EvpUpdateDart _decryptUpdate;
  late final _EvpFinalExDart _decryptFinalEx;
  late final _EvpCtrlDart _ctxCtrl;
  late final _RandBytesDart _randBytes;

  _LinuxOpenSslGcm._(ffi.DynamicLibrary lib) {
    _ctxNew = lib.lookupFunction<_EvpCtxNewNative, _EvpCtxNewDart>(
      'EVP_CIPHER_CTX_new',
    );
    _ctxFree = lib.lookupFunction<_EvpCtxFreeNative, _EvpCtxFreeDart>(
      'EVP_CIPHER_CTX_free',
    );
    _aes256Gcm = lib.lookupFunction<_EvpAes256GcmNative, _EvpAes256GcmDart>(
      'EVP_aes_256_gcm',
    );
    _encryptInitEx = lib.lookupFunction<_EvpInitExNative, _EvpInitExDart>(
      'EVP_EncryptInit_ex',
    );
    _encryptUpdate = lib.lookupFunction<_EvpUpdateNative, _EvpUpdateDart>(
      'EVP_EncryptUpdate',
    );
    _encryptFinalEx = lib.lookupFunction<_EvpFinalExNative, _EvpFinalExDart>(
      'EVP_EncryptFinal_ex',
    );
    _decryptInitEx = lib.lookupFunction<_EvpInitExNative, _EvpInitExDart>(
      'EVP_DecryptInit_ex',
    );
    _decryptUpdate = lib.lookupFunction<_EvpUpdateNative, _EvpUpdateDart>(
      'EVP_DecryptUpdate',
    );
    _decryptFinalEx = lib.lookupFunction<_EvpFinalExNative, _EvpFinalExDart>(
      'EVP_DecryptFinal_ex',
    );
    _ctxCtrl = lib.lookupFunction<_EvpCtrlNative, _EvpCtrlDart>(
      'EVP_CIPHER_CTX_ctrl',
    );
    _randBytes = lib.lookupFunction<_RandBytesNative, _RandBytesDart>(
      'RAND_bytes',
    );
  }

  static _LinuxOpenSslGcm load() {
    final cached = _instance;
    if (cached != null) return cached;
    ffi.DynamicLibrary? lib;
    Object? lastError;
    for (final name in const ['libcrypto.so.3', 'libcrypto.so.1.1']) {
      try {
        lib = ffi.DynamicLibrary.open(name);
        break;
      } catch (e) {
        lastError = e;
      }
    }
    if (lib == null) {
      throw StateError('OpenSSL libcrypto could not be loaded: $lastError');
    }
    final created = _LinuxOpenSslGcm._(lib);
    _instance = created;
    return created;
  }

  static void _wipe(ffi.Pointer<ffi.Uint8> ptr, int len) {
    final view = ptr.asTypedList(len);
    view.fillRange(0, len, 0);
  }

  Uint8List encrypt(Uint8List plaintext, Uint8List key) {
    if (key.length != _keyLen) {
      throw ArgumentError('Expected 32-byte encryption key');
    }
    final keyBuf = calloc<ffi.Uint8>(_keyLen);
    final ivBuf = calloc<ffi.Uint8>(_ivLen);
    final tagBuf = calloc<ffi.Uint8>(_tagLen);
    final lenPtr = calloc<ffi.Int32>();
    final plainBuf =
        plaintext.isEmpty ? ffi.nullptr : calloc<ffi.Uint8>(plaintext.length);
    final outBuf = calloc<ffi.Uint8>(plaintext.length + _tagLen);
    final ctx = _ctxNew();
    try {
      if (ctx == ffi.nullptr) {
        throw StateError('EVP_CIPHER_CTX_new failed');
      }
      keyBuf.asTypedList(_keyLen).setAll(0, key);
      if (plaintext.isNotEmpty) {
        plainBuf.asTypedList(plaintext.length).setAll(0, plaintext);
      }
      if (_randBytes(ivBuf, _ivLen) != 1) {
        throw StateError('RAND_bytes failed');
      }
      if (_encryptInitEx(ctx, _aes256Gcm(), ffi.nullptr, ffi.nullptr, ffi.nullptr) !=
              1 ||
          _ctxCtrl(ctx, _evpCtrlGcmSetIvLen, _ivLen, ffi.nullptr) != 1 ||
          _encryptInitEx(ctx, ffi.nullptr, ffi.nullptr, keyBuf, ivBuf) != 1) {
        throw StateError('EVP_EncryptInit_ex failed');
      }

      var cipherLen = 0;
      if (plaintext.isNotEmpty) {
        if (_encryptUpdate(ctx, outBuf, lenPtr, plainBuf, plaintext.length) !=
            1) {
          throw StateError('EVP_EncryptUpdate failed');
        }
        cipherLen += lenPtr.value;
      }
      final tailPtr =
          ffi.Pointer<ffi.Uint8>.fromAddress(outBuf.address + cipherLen);
      if (_encryptFinalEx(ctx, tailPtr, lenPtr) != 1) {
        throw StateError('EVP_EncryptFinal_ex failed');
      }
      cipherLen += lenPtr.value;

      if (_ctxCtrl(ctx, _evpCtrlGcmGetTag, _tagLen, tagBuf.cast<ffi.Void>()) !=
          1) {
        throw StateError('Failed to read GCM tag');
      }

      final result = Uint8List(_headerLen + cipherLen);
      result.setAll(0, _magic);
      result.setAll(_magicLen, ivBuf.asTypedList(_ivLen));
      result.setAll(_magicLen + _ivLen, tagBuf.asTypedList(_tagLen));
      if (cipherLen > 0) {
        result.setAll(_headerLen, outBuf.asTypedList(cipherLen));
      }
      return result;
    } finally {
      if (ctx != ffi.nullptr) _ctxFree(ctx);
      _wipe(keyBuf, _keyLen);
      calloc.free(keyBuf);
      calloc.free(ivBuf);
      calloc.free(tagBuf);
      calloc.free(lenPtr);
      if (plainBuf != ffi.nullptr) {
        _wipe(plainBuf, plaintext.length);
        calloc.free(plainBuf);
      }
      calloc.free(outBuf);
    }
  }

  Uint8List decrypt(Uint8List blob, Uint8List key) {
    if (key.length != _keyLen) {
      throw ArgumentError('Expected 32-byte encryption key');
    }
    if (blob.length < _headerLen) {
      throw const FormatException('Fallback vault payload is truncated');
    }
    for (var i = 0; i < _magicLen; i++) {
      if (blob[i] != _magic[i]) {
        throw const FormatException('Fallback vault magic mismatch');
      }
    }

    final cipherLen = blob.length - _headerLen;
    final keyBuf = calloc<ffi.Uint8>(_keyLen);
    final ivBuf = calloc<ffi.Uint8>(_ivLen);
    final tagBuf = calloc<ffi.Uint8>(_tagLen);
    final lenPtr = calloc<ffi.Int32>();
    final ctBuf =
        cipherLen == 0 ? ffi.nullptr : calloc<ffi.Uint8>(cipherLen);
    final outBuf = calloc<ffi.Uint8>(cipherLen + _tagLen);
    final ctx = _ctxNew();
    try {
      if (ctx == ffi.nullptr) {
        throw StateError('EVP_CIPHER_CTX_new failed');
      }
      keyBuf.asTypedList(_keyLen).setAll(0, key);
      ivBuf.asTypedList(_ivLen).setAll(0, blob.sublist(_magicLen, _magicLen + _ivLen));
      tagBuf.asTypedList(_tagLen).setAll(0, blob.sublist(_magicLen + _ivLen, _headerLen));
      if (cipherLen > 0) {
        ctBuf.asTypedList(cipherLen).setAll(0, blob.sublist(_headerLen));
      }

      if (_decryptInitEx(ctx, _aes256Gcm(), ffi.nullptr, ffi.nullptr, ffi.nullptr) !=
              1 ||
          _ctxCtrl(ctx, _evpCtrlGcmSetIvLen, _ivLen, ffi.nullptr) != 1 ||
          _decryptInitEx(ctx, ffi.nullptr, ffi.nullptr, keyBuf, ivBuf) != 1) {
        throw StateError('EVP_DecryptInit_ex failed');
      }

      var plainLen = 0;
      if (cipherLen > 0) {
        if (_decryptUpdate(ctx, outBuf, lenPtr, ctBuf, cipherLen) != 1) {
          throw StateError('EVP_DecryptUpdate failed');
        }
        plainLen += lenPtr.value;
      }
      if (_ctxCtrl(ctx, _evpCtrlGcmSetTag, _tagLen, tagBuf.cast<ffi.Void>()) !=
          1) {
        throw StateError('Failed to set GCM tag');
      }
      final tailPtr =
          ffi.Pointer<ffi.Uint8>.fromAddress(outBuf.address + plainLen);
      if (_decryptFinalEx(ctx, tailPtr, lenPtr) != 1) {
        throw const FormatException('Fallback vault authentication failed');
      }
      plainLen += lenPtr.value;

      return Uint8List.fromList(outBuf.asTypedList(plainLen));
    } finally {
      if (ctx != ffi.nullptr) _ctxFree(ctx);
      _wipe(keyBuf, _keyLen);
      calloc.free(keyBuf);
      calloc.free(ivBuf);
      calloc.free(tagBuf);
      calloc.free(lenPtr);
      if (ctBuf != ffi.nullptr) calloc.free(ctBuf);
      _wipe(outBuf, cipherLen + _tagLen);
      calloc.free(outBuf);
    }
  }
}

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

  static const String _appId = 'dev.leonardobani.unifycloud';
  static const String _vaultFileName = 'vault.enc';
  static const String _keyFileName = 'vault.key';

  /// Encrypts [plaintext] using OpenSSL `libcrypto` AES-256-GCM (`UCV1` format).
  @visibleForTesting
  static Uint8List encryptNativeUcv1(Uint8List plaintext, Uint8List key) {
    return _LinuxOpenSslGcm.load().encrypt(plaintext, key);
  }

  /// Decrypts a `UCV1` blob using OpenSSL `libcrypto` AES-256-GCM.
  @visibleForTesting
  static Uint8List decryptNativeUcv1(Uint8List blob, Uint8List key) {
    return _LinuxOpenSslGcm.load().decrypt(blob, key);
  }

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
      return Directory(p.canonicalize(override));
    }
    final xdgDataHome = Platform.environment['XDG_DATA_HOME'];
    if (xdgDataHome != null && xdgDataHome.trim().isNotEmpty) {
      final trimmed = xdgDataHome.trim();
      if (p.isAbsolute(trimmed)) {
        final base = p.canonicalize(trimmed);
        final candidate = p.canonicalize(p.join(base, _appId));
        if (candidate.startsWith('$base${Platform.pathSeparator}')) {
          return Directory(candidate);
        }
      }
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.trim().isNotEmpty) {
      final trimmed = home.trim();
      if (p.isAbsolute(trimmed)) {
        final base = p.canonicalize(trimmed);
        final candidate = p.canonicalize(p.join(base, '.local', 'share', _appId));
        if (candidate.startsWith('$base${Platform.pathSeparator}')) {
          return Directory(candidate);
        }
      }
    }
    throw StateError(
      'Unable to determine Linux data directory for fallback vault',
    );
  }

  File _resolveContainedFile(Directory dir, String fileName) {
    final base = p.canonicalize(dir.path);
    final safeName = p.basename(fileName);
    final candidate = p.canonicalize(p.join(base, safeName));
    if (!candidate.startsWith('$base${Platform.pathSeparator}')) {
      throw StateError('Refusing vault file path outside vault directory');
    }
    return File(candidate);
  }

  File _vaultFile(Directory dir) => _resolveContainedFile(dir, _vaultFileName);
  File _keyFile(Directory dir) => _resolveContainedFile(dir, _keyFileName);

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
    return encryptNativeUcv1(plaintext, key);
  }

  Future<Uint8List> _decrypt(Uint8List blob, Uint8List key) async {
    final override = _decryptOverride;
    if (override != null) {
      return override(blob, key);
    }
    return decryptNativeUcv1(blob, key);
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
