import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ffi/rclone_bindings.dart';
import '../models/cloud_link_models.dart';
import '../models/cloud_models.dart';
import '../models/provider_catalog.dart';
import '../models/search_models.dart';
import '../models/shared_models.dart';
import '../models/transfer_models.dart';
import '../models/trash_models.dart';

/// Priority levels for directory listing & FFI RPC requests on the background worker pool.
class ListDirectoryPriority {
  static const int foreground = 0;
  static const int hover = 1;
  static const int prefetch = 2;
  static const int thumbnail = 3;
}

const String _opListDir = 'listDir';
const String _opGetRemoteAbout = 'getRemoteAbout';
const String _opListSupportedBackends = 'listSupportedBackends';
const String _opGetTransferProgress = 'getTransferProgress';
const String _opGetAllTransfers = 'getAllTransfers';
const String _opCopyFile = 'copyFile';
const String _opMoveItem = 'moveItem';
const String _opDeleteFile = 'deleteFile';
const String _opMakeDir = 'makeDir';
const String _opCreatePublicLink = 'createPublicLink';
const String _opStartSearch = 'startSearch';
const String _opGetSearchStatus = 'getSearchStatus';
const String _opGetSearchStatusSince = 'getSearchStatusSince';
const String _opCancelSearch = 'cancelSearch';
const String _opClearSearch = 'clearSearch';
const String _opGetThumbnail = 'getThumbnail';
const String _opListSharedWithMe = 'listSharedWithMe';
const String _opGetWebOpenUrl = 'getWebOpenUrl';
const String _opResolveCloudLink = 'resolveCloudLink';
const String _opStartMediaStream = 'startMediaStream';
const String _opStopMediaStream = 'stopMediaStream';
const String _opStopAllMediaStreams = 'stopAllMediaStreams';
const String _opListTrash = 'listTrash';
const String _opRestoreTrashItem = 'restoreTrashItem';
const String _opDeleteTrashItem = 'deleteTrashItem';
const String _opEmptyTrash = 'emptyTrash';
const String _opSetManagedTrashEnabled = 'setManagedTrashEnabled';

void _ffiWorkerMain(SendPort mainPort) {
  final receivePort = ReceivePort();
  late final RcloneService worker;
  try {
    worker = RcloneService();
  } catch (e) {
    mainPort.send(('init_error', e.toString()));
    receivePort.close();
    return;
  }
  mainPort.send(('ready', receivePort.sendPort));

  receivePort.listen((dynamic message) {
    if (message == null) {
      receivePort.close();
      return;
    }
    final request = message as (SendPort, String, List<Object?>);
    final (replyPort, op, args) = request;
    try {
      final Object? result = switch (op) {
        _opListDir => worker._listDirectoryInternal(
            remote: args[0]! as String,
            path: args[1]! as String,
          ),
        _opGetRemoteAbout => worker._getRemoteAboutInternal(args[0]! as String),
        _opListSupportedBackends => worker._listSupportedBackendsInternal(),
        _opGetTransferProgress => worker._getTransferProgressInternal(args[0]! as String),
        _opGetAllTransfers => worker._getAllTransfersInternal(),
        _opCopyFile => () {
            worker._copyFileInternal(
              srcRemote: args[0]! as String,
              srcPath: args[1]! as String,
              dstRemote: args[2]! as String,
              dstPath: args[3]! as String,
            );
            return null;
          }(),
        _opMoveItem => () {
            worker._moveItemInternal(
              remote: args[0]! as String,
              srcPath: args[1]! as String,
              dstPath: args[2]! as String,
              isDir: args[3]! as bool,
            );
            return null;
          }(),
        _opDeleteFile => () {
            worker._deleteFileInternal(
              remote: args[0]! as String,
              filePath: args[1]! as String,
            );
            return null;
          }(),
        _opMakeDir => () {
            worker._makeDirInternal(
              remote: args[0]! as String,
              dirPath: args[1]! as String,
            );
            return null;
          }(),
        _opCreatePublicLink => worker._createPublicLinkInternal(
            remote: args[0]! as String,
            filePath: args[1]! as String,
            unlink: args[2]! as bool,
          ),
        _opStartSearch => worker._startSearchInternal(args[0]! as String),
        _opGetSearchStatus =>
          worker._getSearchStatusInternal(args[0]! as String),
        _opGetSearchStatusSince => worker._getSearchStatusSinceInternal(
            args[0]! as String,
            args[1]! as int,
          ),
        _opCancelSearch => worker._cancelSearchInternal(args[0]! as String),
        _opClearSearch => () {
            worker._clearSearchInternal(args[0]! as String);
            return null;
          }(),
        _opGetThumbnail => worker._getThumbnailInternal(
            remote: args[0]! as String,
            filePath: args[1]! as String,
            fileId: args[2] as String?,
            maxSize: args[3]! as int,
            allowRangeFallback: args[4]! as bool,
          ),
        _opListSharedWithMe => worker._listSharedWithMeInternal(
            remote: args[0]! as String,
            folderId: args[1]! as String,
            remoteDriveId: args[2]! as String,
            folderPath: args[3]! as String,
          ),
        _opGetWebOpenUrl => worker._getWebOpenUrlInternal(
            remote: args[0]! as String,
            filePath: args[1]! as String,
            fileId: args[2]! as String,
            remoteDriveId: args[3]! as String,
          ),
        _opResolveCloudLink => worker._resolveCloudLinkInternal(
            rawUrl: args[0]! as String,
            preferredRemote: args[1]! as String,
          ),
        _opStartMediaStream => worker._startMediaStreamInternal(
            args[0]! as String,
          ),
        _opStopMediaStream => worker._stopMediaStreamInternal(
            args[0]! as String,
          ),
        _opStopAllMediaStreams => worker._stopAllMediaStreamsInternal(),
        _opListTrash => worker._listTrashInternal(
            remote: args[0]! as String,
          ),
        _opRestoreTrashItem => () {
            worker._restoreTrashItemInternal(
              remote: args[0]! as String,
              itemId: args[1]! as String,
              originalPath: args[2]! as String,
            );
            return null;
          }(),
        _opDeleteTrashItem => () {
            worker._deleteTrashItemInternal(
              remote: args[0]! as String,
              itemId: args[1]! as String,
            );
            return null;
          }(),
        _opEmptyTrash => () {
            worker._emptyTrashInternal(
              remote: args[0]! as String,
            );
            return null;
          }(),
        _opSetManagedTrashEnabled => () {
            worker._setManagedTrashEnabledInternal(
              enabled: args[0]! as bool,
            );
            return null;
          }(),
        _ => throw UnsupportedError('Unknown FFI worker op: $op'),
      };
      replyPort.send((true, result));
    } catch (e) {
      replyPort.send((false, e.toString()));
    }
  });
}

class _FfiTask {
  _FfiTask({
    required this.op,
    required this.args,
    required this.priority,
    required this.sequence,
    required this.completer,
  });

  final String op;
  final List<Object?> args;
  final int priority;
  final int sequence;
  final Completer<Object?> completer;
}

class _FfiWorker {
  _FfiWorker(this.isolate, this.sendPort);

  final Isolate isolate;
  final SendPort sendPort;
  bool busy = false;
  bool runningBackgroundTask = false;
  Timer? idleTimer;

  void shutdown() {
    idleTimer?.cancel();
    idleTimer = null;
    try {
      sendPort.send(null);
    } catch (_) {}
    isolate.kill();
  }
}

class _FfiWorkerPool {
  _FfiWorkerPool({
    Duration? idleTimeout,
  }) : idleTimeout = idleTimeout ??
            (Platform.environment.containsKey('FLUTTER_TEST')
                ? const Duration(seconds: 2)
                : const Duration(seconds: 45));

  static const int maxWorkers = 3;
  // Reserve 1 worker slot for foreground/hover navigation so low-priority
  // thumbnail and prefetch RPCs can never saturate the pool.
  static const int maxBackgroundWorkers = maxWorkers - 1;
  final Duration idleTimeout;
  final List<_FfiWorker> _workers = [];
  final List<_FfiTask> _queue = [];
  int _busyBackgroundWorkers = 0;
  int _spawning = 0;
  int _seq = 0;
  bool _disposed = false;

  Future<T> enqueue<T>({
    required String op,
    required List<Object?> args,
    int priority = ListDirectoryPriority.foreground,
  }) {
    if (_disposed) {
      return Future<T>.error(
        StateError('RcloneService worker pool is disposed'),
      );
    }
    final completer = Completer<Object?>();
    final task = _FfiTask(
      op: op,
      args: args,
      priority: priority,
      sequence: ++_seq,
      completer: completer,
    );
    _insertTask(task);
    _pump();
    return completer.future.then((value) => value as T);
  }

  void _insertTask(_FfiTask task) {
    var insertAt = _queue.length;
    for (var i = 0; i < _queue.length; i++) {
      if (task.priority < _queue[i].priority) {
        insertAt = i;
        break;
      }
    }
    _queue.insert(insertAt, task);
  }

  static bool _isBackgroundPriority(int priority) =>
      priority >= ListDirectoryPriority.prefetch;

  int _nextEligibleTaskIndex() {
    for (var i = 0; i < _queue.length; i++) {
      final isBg = _isBackgroundPriority(_queue[i].priority);
      if (!isBg || _busyBackgroundWorkers < maxBackgroundWorkers) {
        return i;
      }
    }
    return -1;
  }

  void _pump() {
    if (_disposed || _queue.isEmpty) return;

    for (final worker in _workers) {
      if (!worker.busy && _queue.isNotEmpty) {
        final idx = _nextEligibleTaskIndex();
        if (idx < 0) break;
        final task = _queue.removeAt(idx);
        _dispatchToWorker(worker, task);
      }
    }

    while (_nextEligibleTaskIndex() >= 0 &&
        _workers.length + _spawning < maxWorkers) {
      final hasForegroundQueued =
          _queue.any((t) => !_isBackgroundPriority(t.priority));
      final totalCapacityForBg = _workers.length + _spawning;
      if (!hasForegroundQueued && totalCapacityForBg >= maxBackgroundWorkers) {
        break;
      }
      _spawning++;
      unawaited(_spawnWorker());
    }
  }

  Future<void> _spawnWorker() async {
    final readyPort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    Isolate? spawnedIsolate;
    try {
      spawnedIsolate = await Isolate.spawn(
        _ffiWorkerMain,
        readyPort.sendPort,
        onError: errorPort.sendPort,
        onExit: exitPort.sendPort,
        debugName: 'unifycloud_rclone_worker',
      );

      final handshake = Completer<SendPort>();
      late final StreamSubscription<dynamic> readySub;
      late final StreamSubscription<dynamic> errorSub;
      late final StreamSubscription<dynamic> exitSub;

      readySub = readyPort.listen((dynamic msg) {
        if (handshake.isCompleted) return;
        if (msg is (String, Object?)) {
          if (msg.$1 == 'ready' && msg.$2 is SendPort) {
            handshake.complete(msg.$2! as SendPort);
          } else {
            handshake.completeError(
              Exception('Worker initialization failed: ${msg.$2}'),
            );
          }
        } else if (msg is SendPort) {
          handshake.complete(msg);
        }
      });
      errorSub = errorPort.listen((dynamic err) {
        if (!handshake.isCompleted) {
          handshake.completeError(Exception('Worker isolate error: $err'));
        }
      });
      exitSub = exitPort.listen((_) {
        if (!handshake.isCompleted) {
          handshake.completeError(
            StateError('Worker isolate exited before ready'),
          );
        }
      });

      final SendPort sendPort;
      try {
        sendPort = await handshake.future.timeout(const Duration(seconds: 10));
      } finally {
        await readySub.cancel();
        await errorSub.cancel();
        await exitSub.cancel();
        readyPort.close();
        errorPort.close();
        exitPort.close();
      }

      if (_disposed) {
        sendPort.send(null);
        spawnedIsolate.kill(priority: Isolate.immediate);
        return;
      }

      final worker = _FfiWorker(spawnedIsolate, sendPort);
      _workers.add(worker);
    } catch (e) {
      readyPort.close();
      errorPort.close();
      exitPort.close();
      spawnedIsolate?.kill(priority: Isolate.immediate);
      if (_workers.isEmpty && _spawning <= 1 && _queue.isNotEmpty) {
        final failed = List<_FfiTask>.from(_queue);
        _queue.clear();
        for (final t in failed) {
          if (!t.completer.isCompleted) {
            t.completer.completeError(e);
          }
        }
      }
    } finally {
      _spawning--;
      _pump();
    }
  }

  void _dispatchToWorker(_FfiWorker worker, _FfiTask task) {
    final isBg = _isBackgroundPriority(task.priority);
    worker.busy = true;
    worker.runningBackgroundTask = isBg;
    if (isBg) {
      _busyBackgroundWorkers++;
    }
    worker.idleTimer?.cancel();
    worker.idleTimer = null;

    final replyPort = ReceivePort();
    replyPort.first.then((dynamic result) {
      replyPort.close();
      final tuple = result as (bool, Object?);
      if (!task.completer.isCompleted) {
        if (tuple.$1) {
          task.completer.complete(tuple.$2);
        } else {
          task.completer.completeError(Exception(tuple.$2.toString()));
        }
      }
    }).catchError((Object err) {
      replyPort.close();
      if (!task.completer.isCompleted) {
        task.completer.completeError(err);
      }
    }).whenComplete(() {
      if (worker.runningBackgroundTask) {
        worker.runningBackgroundTask = false;
        if (_busyBackgroundWorkers > 0) {
          _busyBackgroundWorkers--;
        }
      }
      worker.busy = false;
      if (_disposed) {
        worker.shutdown();
        _workers.remove(worker);
        return;
      }
      if (_queue.isNotEmpty) {
        _pump();
      } else {
        worker.idleTimer = Timer(idleTimeout, () {
          if (!worker.busy) {
            _workers.remove(worker);
            worker.shutdown();
          }
        });
      }
    });

    try {
      worker.sendPort.send((replyPort.sendPort, task.op, task.args));
    } catch (e) {
      replyPort.close();
      if (worker.runningBackgroundTask) {
        worker.runningBackgroundTask = false;
        if (_busyBackgroundWorkers > 0) {
          _busyBackgroundWorkers--;
        }
      }
      worker.busy = false;
      _workers.remove(worker);
      worker.shutdown();
      if (!task.completer.isCompleted) {
        task.completer.completeError(e);
      }
      _pump();
    }
  }

  void shutdownIdleWorkers() {
    for (final worker in List<_FfiWorker>.from(_workers)) {
      if (!worker.busy) {
        _workers.remove(worker);
        worker.shutdown();
      }
    }
  }

  void dispose() {
    _disposed = true;
    for (final worker in List<_FfiWorker>.from(_workers)) {
      worker.shutdown();
    }
    _workers.clear();
    for (final task in List<_FfiTask>.from(_queue)) {
      if (!task.completer.isCompleted) {
        task.completer.completeError(StateError('Worker pool disposed'));
      }
    }
    _queue.clear();
  }
}

/// Riverpod provider for [RcloneService].
final rcloneServiceProvider = Provider<RcloneService>((ref) {
  final service = RcloneService();
  ref.onDispose(service.dispose);
  return service;
});

/// Cached metadata and configurator schemas for every compiled-in rclone backend.
///
/// Falls back to an empty list if native FFI is unavailable (e.g. widget tests),
/// allowing [CloudProviderCatalog] to display the built-in curated catalog.
final supportedBackendsProvider = FutureProvider<List<RcloneBackendInfo>>(
  (ref) async {
    try {
      return await ref.read(rcloneServiceProvider).listSupportedBackends();
    } catch (_) {
      return const [];
    }
  },
);

/// Service providing typed Dart APIs over the Go Rclone CGO native shared library.
class RcloneService {

  RcloneService([ffi.DynamicLibrary? dylib]) : _isCustomDylib = dylib != null {
    _dylib = dylib ?? _loadLibrary();
    _bindings = RcloneBindings(_dylib);
  }
  late final ffi.DynamicLibrary _dylib;
  late final RcloneBindings _bindings;
  final bool _isCustomDylib;
  _FfiWorkerPool? _workerPool;
  List<RcloneBackendInfo>? _cachedBackends;

  _FfiWorkerPool get _pool => _workerPool ??= _FfiWorkerPool();

  /// Disposes any persistent background worker isolates.
  void dispose() {
    _workerPool?.dispose();
    _workerPool = null;
  }

  static bool get _allowDevWorkingDirLibrary =>
      kDebugMode || Platform.environment.containsKey('FLUTTER_TEST');

  static ffi.DynamicLibrary _loadLibrary() {
    if (Platform.isLinux) {
      // 1. ALWAYS check executable-adjacent bundled library FIRST (prevents CWD .so hijacking)
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final bundledLib = File('$exeDir/lib/librclone_wrapper.so');
      if (bundledLib.existsSync()) {
        return ffi.DynamicLibrary.open(bundledLib.path);
      }

      // 2. Allow CWD go_backend/ ONLY in debug builds or flutter test environments
      if (_allowDevWorkingDirLibrary) {
        final localBackendLib = File(
          '${Directory.current.path}/go_backend/librclone_wrapper.so',
        );
        if (localBackendLib.existsSync()) {
          return ffi.DynamicLibrary.open(localBackendLib.path);
        }
      }

      // 3. Fallback to system dynamic library search path
      return ffi.DynamicLibrary.open('librclone_wrapper.so');
    } else if (Platform.isMacOS) {
      // 1. ALWAYS check app-bundle Frameworks directory FIRST (prevents CWD dylib hijacking)
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final bundledLib = File('$exeDir/../Frameworks/librclone_wrapper.dylib');
      if (bundledLib.existsSync()) {
        return ffi.DynamicLibrary.open(bundledLib.path);
      }

      // 2. Allow CWD go_backend/ ONLY in debug builds or flutter test environments
      if (_allowDevWorkingDirLibrary) {
        final localBackendLib = File(
          '${Directory.current.path}/go_backend/librclone_wrapper.dylib',
        );
        if (localBackendLib.existsSync()) {
          return ffi.DynamicLibrary.open(localBackendLib.path);
        }
      }

      // 3. Fallback to dyld @rpath / system dynamic library search path
      return ffi.DynamicLibrary.open('librclone_wrapper.dylib');
    } else if (Platform.isWindows) {
      // 1. ALWAYS check executable-adjacent bundled library FIRST (prevents CWD DLL hijacking)
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final bundledLib = File('$exeDir/librclone_wrapper.dll');
      if (bundledLib.existsSync()) {
        return ffi.DynamicLibrary.open(bundledLib.path);
      }

      // 2. Allow CWD go_backend/ ONLY in debug builds or flutter test environments
      if (_allowDevWorkingDirLibrary) {
        final localBackendLib = File(
          '${Directory.current.path}/go_backend/librclone_wrapper.dll',
        );
        if (localBackendLib.existsSync()) {
          return ffi.DynamicLibrary.open(localBackendLib.path);
        }
      }

      // 3. Fallback to system dynamic library search path
      return ffi.DynamicLibrary.open('librclone_wrapper.dll');
    } else if (Platform.isAndroid) {
      return ffi.DynamicLibrary.open('librclone_wrapper.so');
    } else if (Platform.isIOS) {
      return ffi.DynamicLibrary.process();
    }
    throw UnsupportedError('Unsupported platform: ${Platform.operatingSystem}');
  }

  /// Helper that converts native C string pointer to Dart string, and deallocates
  /// native memory using `FreeString` to avoid memory leaks.
  String _invokeAndFree(ffi.Pointer<ffi.Char> Function() fn) {
    final ptr = fn();
    if (ptr.address == 0) {
      throw StateError('Null pointer returned from native library');
    }
    try {
      return ptr.cast<Utf8>().toDartString();
    } finally {
      _bindings.FreeString(ptr);
    }
  }

  /// Initializes the Rclone engine.
  ///
  /// If [configPath] is provided, loads from the specified file.
  /// Otherwise, defaults to secure in-memory mode.
  Future<Map<String, dynamic>> init({String? configPath}) async {
    return using((Arena arena) {
      ffi.Pointer<ffi.Char> cPath = ffi.nullptr;
      if (configPath != null && configPath.isNotEmpty) {
        cPath = configPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      }

      final raw = _invokeAndFree(() => _bindings.InitRclone(cPath));
      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      if (!response.success) {
        throw Exception('InitRclone failed: ${response.error}');
      }
      return response.data ?? {};
    });
  }

  /// Injects an encrypted or decrypted INI configuration string directly into Go RAM memory.
  ///
  /// Guarantees that zero plaintext configuration or tokens are ever written to the disk.
  Future<List<String>> loadConfigInMemory(String configContent) async {
    return using((Arena arena) {
      final cContent = configContent
          .toNativeUtf8(allocator: arena)
          .cast<ffi.Char>();
      final raw = _invokeAndFree(
        () => _bindings.LoadConfigInMemory(cContent),
      );
      final response = RcloneResponse.fromJson(raw, (data) {
        final map = data as Map<String, dynamic>;
        final remotes =
            (map['remotes'] as List<dynamic>?)?.cast<String>() ?? [];
        return remotes;
      });

      if (!response.success) {
        throw Exception('LoadConfigInMemory failed: ${response.error}');
      }
      return response.data ?? [];
    });
  }

  /// Exports the current in-memory Rclone configuration into an INI string.
  ///
  /// Can be passed to [SecureConfigService] to be encrypted and persisted in Keychain/Keystore.
  Future<String> exportConfigInMemory() async {
    final raw = _invokeAndFree(() => _bindings.ExportConfigInMemory());
    final response = RcloneResponse.fromJson(
      raw,
      (data) => data as String,
    );

    if (!response.success) {
      throw Exception('ExportConfigInMemory failed: ${response.error}');
    }
    return response.data ?? '';
  }

  /// Adds or updates a remote configuration directly in Go memory.
  Future<void> setRemoteConfig({
    required String remoteName,
    required String remoteType,
    Map<String, String> options = const {},
  }) async {
    return using((Arena arena) {
      final cName = remoteName.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cType = remoteType.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cOptions = jsonEncode(options)
          .toNativeUtf8(allocator: arena)
          .cast<ffi.Char>();

      final raw = _invokeAndFree(
        () => _bindings.SetRemoteConfig(cName, cType, cOptions),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      if (!response.success) {
        throw Exception('SetRemoteConfig failed: ${response.error}');
      }
    });
  }

  /// Deletes a remote configuration from Go memory.
  Future<void> deleteRemote(String remoteName) async {
    return using((Arena arena) {
      final cName = remoteName.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.DeleteRemote(cName));
      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      if (!response.success) {
        throw Exception('DeleteRemote failed: ${response.error}');
      }
    });
  }

  /// Lists all cloud remotes currently configured in Rclone.
  Future<List<CloudRemote>> listRemotes() async {
    final raw = _invokeAndFree(() => _bindings.ListRemotes());
    final response = RcloneResponse.fromJson(raw, (data) {
      final list = data as List<dynamic>;
      return list
          .map((item) => CloudRemote.fromJson(item as Map<String, dynamic>))
          .toList();
    });

    if (!response.success) {
      throw Exception('ListRemotes failed: ${response.error}');
    }
    return response.data ?? [];
  }

  /// Lists metadata and visible configurator options for every compiled-in
  /// rclone backend. Cached in memory after the first call.
  Future<List<RcloneBackendInfo>> listSupportedBackends() async {
    final cached = _cachedBackends;
    if (cached != null) return cached;

    final result = _isCustomDylib
        ? _listSupportedBackendsInternal()
        : await _pool.enqueue<List<RcloneBackendInfo>>(
            op: _opListSupportedBackends,
            args: const [],
          );
    _cachedBackends = result;
    return result;
  }

  List<RcloneBackendInfo> _listSupportedBackendsInternal() {
    final raw = _invokeAndFree(() => _bindings.ListSupportedBackends());
    final response = RcloneResponse.fromJson(raw, (data) {
      final list = data as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(RcloneBackendInfo.fromJson)
          .toList(growable: false);
    });

    if (!response.success) {
      throw Exception('ListSupportedBackends failed: ${response.error}');
    }
    return response.data ?? const <RcloneBackendInfo>[];
  }

  /// Gets storage quota and usage information for [remote].
  Future<StorageQuota?> getRemoteAbout(String remote) async {
    if (_isCustomDylib) {
      return _getRemoteAboutInternal(remote);
    }
    return _pool.enqueue<StorageQuota?>(
      op: _opGetRemoteAbout,
      args: [remote],
      priority: ListDirectoryPriority.prefetch,
    );
  }

  StorageQuota? _getRemoteAboutInternal(String remote) {
    return using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.GetRemoteAbout(cRemote));
      final response = RcloneResponse.fromJson(raw, (data) {
        if (data == null) return null;
        return StorageQuota.fromJson(data as Map<String, dynamic>);
      });

      if (!response.success) {
        return null;
      }
      return response.data;
    });
  }


  /// Lists files and folders in [remote] at directory [path].
  ///
  /// For local filesystem, [remote] can be empty and [path] can be a directory path.
  /// Offloads execution to a persistent priority worker isolate pool so the main UI
  /// thread never freezes and user clicks jump ahead of background prefetches.
  Future<List<CloudItem>> listDirectory({
    required String remote,
    String path = '',
  }) =>
      listDirectoryWithPriority(
        remote: remote,
        path: path,
      );

  /// Lists files and folders with an explicit worker-pool [priority]
  /// (see [ListDirectoryPriority]).
  Future<List<CloudItem>> listDirectoryWithPriority({
    required String remote,
    String path = '',
    int priority = ListDirectoryPriority.foreground,
  }) async {
    if (_isCustomDylib) {
      return _listDirectoryInternal(remote: remote, path: path);
    }
    return _pool.enqueue<List<CloudItem>>(
      op: _opListDir,
      args: [remote, path],
      priority: priority,
    );
  }

  List<CloudItem> _listDirectoryInternal({
    required String remote,
    String path = '',
  }) {
    return using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cPath = path.toNativeUtf8(allocator: arena).cast<ffi.Char>();

      final raw = _invokeAndFree(
        () => _bindings.ListDirectory(cRemote, cPath),
      );

      final response = RcloneResponse.fromJson(raw, (data) {
        final list = data as List<dynamic>;
        return list
            .map((item) => CloudItem.fromJson(item as Map<String, dynamic>))
            .toList();
      });

      if (!response.success) {
        throw Exception('ListDirectory failed: ${response.error}');
      }
      return response.data ?? [];
    });
  }

  /// Copies a file from source to destination.
  ///
  /// Works across remotes (cloud-to-cloud, cloud-to-local, local-to-cloud).
  /// Offloads execution to the persistent background worker pool so the UI thread stays responsive.
  Future<void> copyFile({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
  }) async {
    if (_isCustomDylib) {
      return _copyFileInternal(
        srcRemote: srcRemote,
        srcPath: srcPath,
        dstRemote: dstRemote,
        dstPath: dstPath,
      );
    }
    await _pool.enqueue<void>(
      op: _opCopyFile,
      args: [srcRemote, srcPath, dstRemote, dstPath],
    );
  }

  void _copyFileInternal({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
  }) {
    using((Arena arena) {
      final cSrcRemote = srcRemote
          .toNativeUtf8(allocator: arena)
          .cast<ffi.Char>();
      final cSrcPath = srcPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cDstRemote = dstRemote
          .toNativeUtf8(allocator: arena)
          .cast<ffi.Char>();
      final cDstPath = dstPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();

      final raw = _invokeAndFree(
        () => _bindings.CopyFile(cSrcRemote, cSrcPath, cDstRemote, cDstPath),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      if (!response.success) {
        throw Exception('CopyFile failed: ${response.error}');
      }
    });
  }

  /// Atomically moves or renames a file or directory within [remote].
  Future<void> moveItem({
    required String remote,
    required String srcPath,
    required String dstPath,
    required bool isDir,
  }) async {
    if (_isCustomDylib) {
      return _moveItemInternal(
        remote: remote,
        srcPath: srcPath,
        dstPath: dstPath,
        isDir: isDir,
      );
    }
    await _pool.enqueue<void>(
      op: _opMoveItem,
      args: [remote, srcPath, dstPath, isDir],
    );
  }

  void _moveItemInternal({
    required String remote,
    required String srcPath,
    required String dstPath,
    required bool isDir,
  }) {
    using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cSrcPath = srcPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cDstPath = dstPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();

      final raw = _invokeAndFree(
        () => _bindings.MoveItem(cRemote, cSrcPath, cDstPath, isDir ? 1 : 0),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      if (!response.success) {
        throw Exception('MoveItem failed: ${response.error}');
      }
    });
  }

  /// Deletes a file or directory at [filePath] on [remote].
  Future<void> deleteFile({
    required String remote,
    required String filePath,
  }) async {
    if (_isCustomDylib) {
      return _deleteFileInternal(remote: remote, filePath: filePath);
    }
    await _pool.enqueue<void>(
      op: _opDeleteFile,
      args: [remote, filePath],
    );
  }

  void _deleteFileInternal({
    required String remote,
    required String filePath,
  }) {
    using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cFilePath = filePath
          .toNativeUtf8(allocator: arena)
          .cast<ffi.Char>();

      final raw = _invokeAndFree(() => _bindings.DeleteFile(cRemote, cFilePath));
      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      if (!response.success) {
        throw Exception('DeleteFile failed: ${response.error}');
      }
    });
  }

  /// Creates a directory at [dirPath] on [remote].
  Future<void> makeDir({
    required String remote,
    required String dirPath,
  }) async {
    if (_isCustomDylib) {
      return _makeDirInternal(remote: remote, dirPath: dirPath);
    }
    await _pool.enqueue<void>(
      op: _opMakeDir,
      args: [remote, dirPath],
    );
  }

  void _makeDirInternal({
    required String remote,
    required String dirPath,
  }) {
    using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cDirPath = dirPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();

      final raw = _invokeAndFree(() => _bindings.MakeDir(cRemote, cDirPath));
      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      if (!response.success) {
        throw Exception('MakeDir failed: ${response.error}');
      }
    });
  }

  /// Generates (or removes if [unlink] is true) a public shareable link for [filePath] on [remote].
  ///
  /// Supported by cloud backends like Google Drive, OneDrive, Dropbox, Nextcloud, Box, Mega.
  Future<String> createPublicLink({
    required String remote,
    required String filePath,
    bool unlink = false,
  }) async {
    if (_isCustomDylib) {
      return _createPublicLinkInternal(
        remote: remote,
        filePath: filePath,
        unlink: unlink,
      );
    }
    return _pool.enqueue<String>(
      op: _opCreatePublicLink,
      args: [remote, filePath, unlink],
    );
  }

  String _createPublicLinkInternal({
    required String remote,
    required String filePath,
    bool unlink = false,
  }) {
    return using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cFilePath = filePath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cUnlink = unlink ? 1 : 0;

      final raw = _invokeAndFree(
        () => _bindings.CreatePublicLink(cRemote, cFilePath, cUnlink),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      if (!response.success) {
        throw Exception('CreatePublicLink failed: ${response.error}');
      }

      final data = response.data;
      final link = data != null ? data['link'] as String? : null;
      return link ?? '';
    });
  }

  /// Starts an asynchronous transfer (copy or move) in a background Go goroutine.
  ///
  /// Returns the initial [TransferJob] with status `queued` or `running`.
  Future<TransferJob> startTransfer({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    bool isMove = false,
  }) async {
    return using((Arena arena) {
      final cSrcRemote =
          srcRemote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cSrcPath = srcPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cDstRemote =
          dstRemote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cDstPath = dstPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();

      final raw = _invokeAndFree(
        () => _bindings.StartTransfer(
          cSrcRemote,
          cSrcPath,
          cDstRemote,
          cDstPath,
          isMove ? 1 : 0,
        ),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => TransferJob.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success || response.data == null) {
        throw Exception('StartTransfer failed: ${response.error}');
      }
      return response.data!;
    });
  }

  /// Starts an asynchronous directory synchronization or incremental backup in a background Go goroutine.
  ///
  /// [mode] can be:
  /// - `'sync'`: Mirror mode (destination is made identical to source, removing deleted files on destination)
  /// - `'copy'`: Backup mode (incremental copy of new/modified files, preserving all files on destination)
  Future<TransferJob> startSync({
    required String srcRemote,
    required String srcPath,
    required String dstRemote,
    required String dstPath,
    String mode = 'sync',
  }) async {
    return using((Arena arena) {
      final cSrcRemote =
          srcRemote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cSrcPath = srcPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cDstRemote =
          dstRemote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cDstPath = dstPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cSyncMode = mode.toNativeUtf8(allocator: arena).cast<ffi.Char>();

      final raw = _invokeAndFree(
        () => _bindings.StartSync(
          cSrcRemote,
          cSrcPath,
          cDstRemote,
          cDstPath,
          cSyncMode,
        ),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => TransferJob.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success || response.data == null) {
        throw Exception('StartSync failed: ${response.error}');
      }
      return response.data!;
    });
  }

  /// Returns the live progress of a specific transfer job by [jobId].
  Future<TransferJob?> getTransferProgress(String jobId) async {
    if (_isCustomDylib) {
      return _getTransferProgressInternal(jobId);
    }
    return _pool.enqueue<TransferJob?>(
      op: _opGetTransferProgress,
      args: [jobId],
      priority: ListDirectoryPriority.prefetch,
    );
  }

  TransferJob? _getTransferProgressInternal(String jobId) {
    return using((Arena arena) {
      final cJobId = jobId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(
        () => _bindings.GetTransferProgress(cJobId),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => TransferJob.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success) {
        return null;
      }
      return response.data;
    });
  }

  /// Returns a snapshot of all active, queued, and recent transfers.
  Future<List<TransferJob>> getAllTransfers() async {
    if (_isCustomDylib) {
      return _getAllTransfersInternal();
    }
    return _pool.enqueue<List<TransferJob>>(
      op: _opGetAllTransfers,
      args: const [],
      priority: ListDirectoryPriority.prefetch,
    );
  }

  List<TransferJob> _getAllTransfersInternal() {
    return using((Arena arena) {
      final cEmpty = ''.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(
        () => _bindings.GetTransferProgress(cEmpty),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) {
          final list = data as List<dynamic>? ?? [];
          return list
              .map((e) => TransferJob.fromJson(e as Map<String, dynamic>))
              .toList();
        },
      );

      if (!response.success) {
        throw Exception('GetAllTransfers failed: ${response.error}');
      }
      return response.data ?? [];
    });
  }

  /// Cancels an active or queued transfer job.
  Future<bool> cancelTransfer(String jobId) async {
    return using((Arena arena) {
      final cJobId = jobId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(
        () => _bindings.CancelTransfer(cJobId),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      return response.success;
    });
  }

  /// Clears completed, failed, and cancelled transfers from memory.
  Future<void> clearCompletedTransfers() async {
    final raw = _invokeAndFree(() => _bindings.ClearCompletedTransfers());
    final response = RcloneResponse.fromJson(
      raw,
      (data) => data as Map<String, dynamic>,
    );

    if (!response.success) {
      throw Exception('ClearCompletedTransfers failed: ${response.error}');
    }
  }

  /// Starts an asynchronous cross-cloud global search job in Go.
  Future<SearchJobSnapshot> startSearch(SearchRequest request) async {
    final requestJson = jsonEncode(request.toJson());
    if (_isCustomDylib) {
      return _startSearchInternal(requestJson);
    }
    return _pool.enqueue<SearchJobSnapshot>(
      op: _opStartSearch,
      args: [requestJson],
    );
  }

  SearchJobSnapshot _startSearchInternal(String requestJson) {
    return using((Arena arena) {
      final cReq = requestJson.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.StartSearch(cReq));

      final response = RcloneResponse.fromJson(
        raw,
        (data) => SearchJobSnapshot.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success || response.data == null) {
        throw Exception('StartSearch failed: ${response.error}');
      }
      return response.data!;
    });
  }

  /// Polls the live status, counters, warnings, and matched items of a search job.
  Future<SearchJobSnapshot> getSearchStatus(String jobId) async {
    if (_isCustomDylib) {
      return _getSearchStatusInternal(jobId);
    }
    return _pool.enqueue<SearchJobSnapshot>(
      op: _opGetSearchStatus,
      args: [jobId],
      priority: ListDirectoryPriority.hover,
    );
  }

  /// Polls the live status and only results appended at or after [offset].
  Future<SearchJobSnapshot> getSearchStatusSince(
    String jobId,
    int offset,
  ) async {
    if (_isCustomDylib) {
      return _getSearchStatusSinceInternal(jobId, offset);
    }
    return _pool.enqueue<SearchJobSnapshot>(
      op: _opGetSearchStatusSince,
      args: [jobId, offset],
      priority: ListDirectoryPriority.hover,
    );
  }

  SearchJobSnapshot _getSearchStatusInternal(String jobId) {
    return using((Arena arena) {
      final cJobId = jobId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.GetSearchStatus(cJobId));

      final response = RcloneResponse.fromJson(
        raw,
        (data) => SearchJobSnapshot.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success || response.data == null) {
        throw Exception('GetSearchStatus failed: ${response.error}');
      }
      return response.data!;
    });
  }

  SearchJobSnapshot _getSearchStatusSinceInternal(String jobId, int offset) {
    return using((Arena arena) {
      final cJobId = jobId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(
        () => _bindings.GetSearchStatusSince(cJobId, offset),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => SearchJobSnapshot.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success || response.data == null) {
        throw Exception('GetSearchStatusSince failed: ${response.error}');
      }
      return response.data!;
    });
  }

  /// Cancels an active global search job.
  Future<bool> cancelSearch(String jobId) async {
    if (_isCustomDylib) {
      return _cancelSearchInternal(jobId);
    }
    return _pool.enqueue<bool>(
      op: _opCancelSearch,
      args: [jobId],
    );
  }

  bool _cancelSearchInternal(String jobId) {
    return using((Arena arena) {
      final cJobId = jobId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.CancelSearch(cJobId));

      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      return response.success;
    });
  }

  /// Removes a finished search job from Go memory.
  Future<void> clearSearch(String jobId) async {
    if (_isCustomDylib) {
      return _clearSearchInternal(jobId);
    }
    await _pool.enqueue<void>(
      op: _opClearSearch,
      args: [jobId],
      priority: ListDirectoryPriority.prefetch,
    );
  }

  void _clearSearchInternal(String jobId) {
    using((Arena arena) {
      final cJobId = jobId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.ClearSearch(cJobId));

      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );

      if (!response.success) {
        throw Exception('ClearSearch failed: ${response.error}');
      }
    });
  }

  /// Fetches a lightweight thumbnail via Go without ever downloading full-size files.
  /// Runs at [ListDirectoryPriority.thumbnail] so folder navigation is never starved.
  Future<ThumbnailFetchResult> getThumbnail({
    required String remote,
    required String filePath,
    String? fileId,
    int maxSize = 256,
    bool allowRangeFallback = true,
  }) async {
    if (_isCustomDylib) {
      return _getThumbnailInternal(
        remote: remote,
        filePath: filePath,
        fileId: fileId,
        maxSize: maxSize,
        allowRangeFallback: allowRangeFallback,
      );
    }
    return _pool.enqueue<ThumbnailFetchResult>(
      op: _opGetThumbnail,
      args: [remote, filePath, fileId, maxSize, allowRangeFallback],
      priority: ListDirectoryPriority.thumbnail,
    );
  }

  ThumbnailFetchResult _getThumbnailInternal({
    required String remote,
    required String filePath,
    String? fileId,
    int maxSize = 256,
    bool allowRangeFallback = true,
  }) {
    return using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cFilePath =
          filePath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cFileId =
          (fileId ?? '').toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(
        () => _bindings.GetThumbnail(
          cRemote,
          cFilePath,
          cFileId,
          maxSize,
          allowRangeFallback ? 1 : 0,
        ),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => ThumbnailFetchResult.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success) {
        throw Exception('GetThumbnail failed: ${response.error}');
      }
      return response.data ?? const ThumbnailFetchResult();
    });
  }

  /// Lists root "Shared with me" items or subfolder children on a supported cloud [remote].
  Future<SharedListResult> listSharedWithMe({
    required String remote,
    String folderId = '',
    String remoteDriveId = '',
    String folderPath = '',
    int priority = ListDirectoryPriority.foreground,
  }) async {
    if (_isCustomDylib) {
      return _listSharedWithMeInternal(
        remote: remote,
        folderId: folderId,
        remoteDriveId: remoteDriveId,
        folderPath: folderPath,
      );
    }
    return _pool.enqueue<SharedListResult>(
      op: _opListSharedWithMe,
      args: [remote, folderId, remoteDriveId, folderPath],
      priority: priority,
    );
  }

  SharedListResult _listSharedWithMeInternal({
    required String remote,
    String folderId = '',
    String remoteDriveId = '',
    String folderPath = '',
  }) {
    return using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cFolderId =
          folderId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cDriveId =
          remoteDriveId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cFolderPath =
          folderPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();

      final raw = _invokeAndFree(
        () => _bindings.ListSharedWithMe(
          cRemote,
          cFolderId,
          cDriveId,
          cFolderPath,
        ),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => SharedListResult.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success) {
        throw Exception('ListSharedWithMe failed: ${response.error}');
      }
      return response.data ?? const SharedListResult();
    });
  }

  /// Starts an asynchronous streaming download or cloud-to-cloud copy of a shared file
  /// registered in Go's live `globalTransferManager`.
  Future<TransferJob> startSharedTransfer(SharedTransferRequest request) async {
    return using((Arena arena) {
      final cReq = jsonEncode(request.toJson())
          .toNativeUtf8(allocator: arena)
          .cast<ffi.Char>();

      final raw = _invokeAndFree(() => _bindings.StartSharedTransfer(cReq));

      final response = RcloneResponse.fromJson(
        raw,
        (data) => TransferJob.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success || response.data == null) {
        throw Exception('StartSharedTransfer failed: ${response.error}');
      }
      return response.data!;
    });
  }

  /// Lightweight metadata lookup returning the native web-app URL (`webViewLink` on
  /// Google Drive or `webUrl` on Microsoft OneDrive) for both normal and shared items.
  Future<WebOpenUrlResult> getWebOpenUrl({
    required String remote,
    String filePath = '',
    String fileId = '',
    String remoteDriveId = '',
  }) async {
    if (_isCustomDylib) {
      return _getWebOpenUrlInternal(
        remote: remote,
        filePath: filePath,
        fileId: fileId,
        remoteDriveId: remoteDriveId,
      );
    }
    return _pool.enqueue<WebOpenUrlResult>(
      op: _opGetWebOpenUrl,
      args: [remote, filePath, fileId, remoteDriveId],
    );
  }

  WebOpenUrlResult _getWebOpenUrlInternal({
    required String remote,
    String filePath = '',
    String fileId = '',
    String remoteDriveId = '',
  }) {
    return using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cFilePath =
          filePath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cFileId = fileId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cDriveId =
          remoteDriveId.toNativeUtf8(allocator: arena).cast<ffi.Char>();

      final raw = _invokeAndFree(
        () => _bindings.GetWebOpenURL(cRemote, cFilePath, cFileId, cDriveId),
      );

      final response = RcloneResponse.fromJson(
        raw,
        (data) => WebOpenUrlResult.fromJson(data as Map<String, dynamic>),
      );

      if (!response.success) {
        throw Exception('GetWebOpenURL failed: ${response.error}');
      }
      return response.data ?? const WebOpenUrlResult();
    });
  }

  /// Resolves a pasted or OS-dispatched cloud link (Google Drive/Docs, OneDrive/SharePoint,
  /// Dropbox, or connected Nextcloud/ownCloud) into a browsable folder or actionable [SharedItem].
  Future<CloudLinkResolutionResult> resolveCloudLink({
    required String url,
    String preferredRemote = '',
  }) async {
    if (_isCustomDylib) {
      return _resolveCloudLinkInternal(
        rawUrl: url,
        preferredRemote: preferredRemote,
      );
    }
    return _pool.enqueue<CloudLinkResolutionResult>(
      op: _opResolveCloudLink,
      args: [url, preferredRemote],
    );
  }

  CloudLinkResolutionResult _resolveCloudLinkInternal({
    required String rawUrl,
    String preferredRemote = '',
  }) {
    return using((Arena arena) {
      final cUrl = rawUrl.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cPref =
          preferredRemote.toNativeUtf8(allocator: arena).cast<ffi.Char>();

      final raw = _invokeAndFree(() => _bindings.ResolveCloudLink(cUrl, cPref));

      final response = RcloneResponse.fromJson(
        raw,
        (data) => CloudLinkResolutionResult.fromJson(
          data as Map<String, dynamic>,
        ),
      );

      if (!response.success || response.data == null) {
        throw Exception('ResolveCloudLink failed: ${response.error}');
      }
      return response.data!;
    });
  }

  /// Starts an authenticated loopback HTTP Range stream for a cloud, shared, or
  /// Crypt E2E vault media item.
  Future<MediaStreamInfo> startMediaStream(
    Map<String, dynamic> requestPayload,
  ) async {
    final encoded = jsonEncode(requestPayload);
    if (_isCustomDylib) {
      return _startMediaStreamInternal(encoded);
    }
    return _pool.enqueue<MediaStreamInfo>(
      op: _opStartMediaStream,
      args: [encoded],
    );
  }

  MediaStreamInfo _startMediaStreamInternal(String requestJson) {
    return using((Arena arena) {
      final cReq = requestJson.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.StartMediaStream(cReq));
      final response = RcloneResponse.fromJson(
        raw,
        (data) => MediaStreamInfo.fromJson(data as Map<String, dynamic>),
      );
      if (!response.success || response.data == null) {
        throw Exception('StartMediaStream failed: ${response.error}');
      }
      return response.data!;
    });
  }

  /// Revokes a loopback media stream token and cancels any active upstream reads.
  Future<bool> stopMediaStream(String streamId) async {
    if (streamId.trim().isEmpty) return false;
    if (_isCustomDylib) {
      return _stopMediaStreamInternal(streamId);
    }
    return _pool.enqueue<bool>(
      op: _opStopMediaStream,
      args: [streamId],
    );
  }

  bool _stopMediaStreamInternal(String streamId) {
    return using((Arena arena) {
      final cId = streamId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.StopMediaStream(cId));
      final response = RcloneResponse.fromJson(
        raw,
        (data) => data as Map<String, dynamic>,
      );
      return response.success && (response.data?['stopped'] as bool? ?? false);
    });
  }

  /// Revokes every active loopback media stream session in the Go backend
  /// (invoked on App Lock and Clear All Credentials).
  Future<int> stopAllMediaStreams() async {
    if (_isCustomDylib) {
      return _stopAllMediaStreamsInternal();
    }
    return _pool.enqueue<int>(
      op: _opStopAllMediaStreams,
      args: const [],
    );
  }

  int _stopAllMediaStreamsInternal() {
    final raw = _invokeAndFree(() => _bindings.StopAllMediaStreams());
    final response = RcloneResponse.fromJson(
      raw,
      (data) => data as Map<String, dynamic>,
    );
    if (!response.success) return 0;
    return (response.data?['stopped_count'] as num?)?.toInt() ?? 0;
  }

  /// Lists trashed / deleted items inside [remote]'s cloud Trash / Recycle Bin.
  Future<TrashListResult> listTrash({
    required String remote,
    int priority = ListDirectoryPriority.foreground,
  }) async {
    if (_isCustomDylib) {
      return _listTrashInternal(remote: remote);
    }
    return _pool.enqueue<TrashListResult>(
      op: _opListTrash,
      args: [remote],
      priority: priority,
    );
  }

  TrashListResult _listTrashInternal({required String remote}) {
    return using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.ListTrash(cRemote));
      final response = RcloneResponse.fromJson(
        raw,
        (data) => TrashListResult.fromJson(data as Map<String, dynamic>),
      );
      if (!response.success) {
        throw Exception('ListTrash failed: ${response.error}');
      }
      return response.data ?? const TrashListResult();
    });
  }

  /// Restores a trashed item back to [remote].
  Future<void> restoreTrashItem({
    required String remote,
    required String itemId,
    String originalPath = '',
  }) async {
    if (_isCustomDylib) {
      _restoreTrashItemInternal(
        remote: remote,
        itemId: itemId,
        originalPath: originalPath,
      );
      return;
    }
    await _pool.enqueue<void>(
      op: _opRestoreTrashItem,
      args: [remote, itemId, originalPath],
    );
  }

  void _restoreTrashItemInternal({
    required String remote,
    required String itemId,
    String originalPath = '',
  }) {
    using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cId = itemId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cOrig =
          originalPath.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(
        () => _bindings.RestoreTrashItem(cRemote, cId, cOrig),
      );
      final response = RcloneResponse.fromJson(raw, (data) => data);
      if (!response.success) {
        throw Exception('RestoreTrashItem failed: ${response.error}');
      }
    });
  }

  /// Permanently deletes a single item from [remote]'s Trash.
  Future<void> deleteTrashItem({
    required String remote,
    required String itemId,
  }) async {
    if (_isCustomDylib) {
      _deleteTrashItemInternal(remote: remote, itemId: itemId);
      return;
    }
    await _pool.enqueue<void>(
      op: _opDeleteTrashItem,
      args: [remote, itemId],
    );
  }

  void _deleteTrashItemInternal({
    required String remote,
    required String itemId,
  }) {
    using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final cId = itemId.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(
        () => _bindings.DeleteTrashItem(cRemote, cId),
      );
      final response = RcloneResponse.fromJson(raw, (data) => data);
      if (!response.success) {
        throw Exception('DeleteTrashItem failed: ${response.error}');
      }
    });
  }

  /// Permanently empties [remote]'s Trash / Recycle Bin where supported.
  Future<void> emptyTrash({required String remote}) async {
    if (_isCustomDylib) {
      _emptyTrashInternal(remote: remote);
      return;
    }
    await _pool.enqueue<void>(
      op: _opEmptyTrash,
      args: [remote],
    );
  }

  void _emptyTrashInternal({required String remote}) {
    using((Arena arena) {
      final cRemote = remote.toNativeUtf8(allocator: arena).cast<ffi.Char>();
      final raw = _invokeAndFree(() => _bindings.EmptyTrash(cRemote));
      final response = RcloneResponse.fromJson(raw, (data) => data);
      if (!response.success) {
        throw Exception('EmptyTrash failed: ${response.error}');
      }
    });
  }

  /// Toggles UnifyCloud's opt-in `.unifycloud_trash/` managed trash folder
  /// for writable remotes that lack a native cloud Trash API.
  Future<void> setManagedTrashEnabled(bool enabled) async {
    if (_isCustomDylib) {
      _setManagedTrashEnabledInternal(enabled: enabled);
      return;
    }
    await _pool.enqueue<void>(
      op: _opSetManagedTrashEnabled,
      args: [enabled],
    );
  }

  void _setManagedTrashEnabledInternal({required bool enabled}) {
    final raw = _invokeAndFree(
      () => _bindings.SetManagedTrashEnabled(enabled ? 1 : 0),
    );
    final response = RcloneResponse.fromJson(raw, (data) => data);
    if (!response.success) {
      throw Exception('SetManagedTrashEnabled failed: ${response.error}');
    }
  }

  /// Immediately shuts down idle background FFI worker isolates without
  /// interrupting active requests.
  void shutdownIdleWorkers() {
    _pool.shutdownIdleWorkers();
  }

  /// Flushes idle Go/rclone caches and returns freed heap pages to the OS.
  ///
  /// Safe to call while transfers/searches are active: Go preserves active job
  /// caches and still runs `runtime.GC()` + `debug.FreeOSMemory()`.
  Future<void> trimMemory({bool aggressive = false}) async {
    try {
      _invokeAndFree(() => _bindings.TrimMemory(aggressive ? 1 : 0));
    } catch (_) {
      // Safe no-op on platforms with older prebuilt native libraries or test fakes.
    }
  }
}

/// Loopback HTTP Range stream descriptor returned by [RcloneService.startMediaStream].
class MediaStreamInfo {
  const MediaStreamInfo({
    required this.streamId,
    required this.url,
    required this.size,
    required this.mimeType,
    required this.supportsRange,
  });

  factory MediaStreamInfo.fromJson(Map<String, dynamic> json) {
    return MediaStreamInfo(
      streamId: json['stream_id'] as String? ?? '',
      url: json['url'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      mimeType: json['mime_type'] as String? ?? 'application/octet-stream',
      supportsRange: json['supports_range'] as bool? ?? false,
    );
  }

  final String streamId;
  final String url;
  final int size;
  final String mimeType;
  final bool supportsRange;
}
