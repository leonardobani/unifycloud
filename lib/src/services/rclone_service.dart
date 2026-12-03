import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ffi/rclone_bindings.dart';
import '../models/cloud_models.dart';
import '../models/search_models.dart';
import '../models/transfer_models.dart';

/// Priority levels for directory listing requests on the background FFI worker pool.
class ListDirectoryPriority {
  static const int foreground = 0;
  static const int hover = 1;
  static const int prefetch = 2;
}

void _listDirectoryWorkerMain(SendPort mainPort) {
  final receivePort = ReceivePort();
  mainPort.send(receivePort.sendPort);

  final worker = RcloneService();
  receivePort.listen((dynamic message) {
    if (message == null) {
      receivePort.close();
      return;
    }
    final request = message as (SendPort, String, String);
    final (replyPort, remote, path) = request;
    try {
      final items = worker._listDirectoryInternal(remote: remote, path: path);
      replyPort.send((true, items));
    } catch (e) {
      replyPort.send((false, e.toString()));
    }
  });
}

class _ListDirTask {
  _ListDirTask({
    required this.remote,
    required this.path,
    required this.priority,
    required this.sequence,
    required this.completer,
  });

  final String remote;
  final String path;
  final int priority;
  final int sequence;
  final Completer<List<CloudItem>> completer;
}

class _ListDirWorker {
  _ListDirWorker(this.isolate, this.sendPort);

  final Isolate isolate;
  final SendPort sendPort;
  bool busy = false;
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

class _ListDirectoryWorkerPool {
  _ListDirectoryWorkerPool({
    Duration? idleTimeout,
  }) : idleTimeout = idleTimeout ??
            (Platform.environment.containsKey('FLUTTER_TEST')
                ? const Duration(seconds: 2)
                : const Duration(seconds: 45));

  static const int maxWorkers = 3;
  final Duration idleTimeout;
  final List<_ListDirWorker> _workers = [];
  final List<_ListDirTask> _queue = [];
  int _spawning = 0;
  int _seq = 0;
  bool _disposed = false;

  Future<List<CloudItem>> enqueue({
    required String remote,
    required String path,
    int priority = ListDirectoryPriority.foreground,
  }) {
    if (_disposed) {
      return Future.error(StateError('RcloneService worker pool is disposed'));
    }
    final completer = Completer<List<CloudItem>>();
    final task = _ListDirTask(
      remote: remote,
      path: path,
      priority: priority,
      sequence: ++_seq,
      completer: completer,
    );
    _insertTask(task);
    _pump();
    return completer.future;
  }

  void _insertTask(_ListDirTask task) {
    var insertAt = _queue.length;
    for (var i = 0; i < _queue.length; i++) {
      if (task.priority < _queue[i].priority) {
        insertAt = i;
        break;
      }
    }
    _queue.insert(insertAt, task);
  }

  void _pump() {
    if (_disposed || _queue.isEmpty) return;

    for (final worker in _workers) {
      if (!worker.busy && _queue.isNotEmpty) {
        final task = _queue.removeAt(0);
        _dispatchToWorker(worker, task);
      }
    }

    while (_queue.isNotEmpty && _workers.length + _spawning < maxWorkers) {
      _spawning++;
      unawaited(_spawnWorker());
    }
  }

  Future<void> _spawnWorker() async {
    try {
      final readyPort = ReceivePort();
      final isolate = await Isolate.spawn(
        _listDirectoryWorkerMain,
        readyPort.sendPort,
        debugName: 'unifycloud_rclone_listdir',
      );
      final sendPort = await readyPort.first as SendPort;
      readyPort.close();

      if (_disposed) {
        sendPort.send(null);
        isolate.kill(priority: Isolate.immediate);
        return;
      }

      final worker = _ListDirWorker(isolate, sendPort);
      _workers.add(worker);
    } catch (e) {
      if (_workers.isEmpty && _spawning <= 1 && _queue.isNotEmpty) {
        final failed = List<_ListDirTask>.from(_queue);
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

  void _dispatchToWorker(_ListDirWorker worker, _ListDirTask task) {
    worker.busy = true;
    worker.idleTimer?.cancel();
    worker.idleTimer = null;

    final replyPort = ReceivePort();
    replyPort.first.then((dynamic result) {
      replyPort.close();
      final tuple = result as (bool, Object?);
      if (!task.completer.isCompleted) {
        if (tuple.$1) {
          task.completer.complete(tuple.$2! as List<CloudItem>);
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
      worker.sendPort.send((replyPort.sendPort, task.remote, task.path));
    } catch (e) {
      replyPort.close();
      worker.busy = false;
      _workers.remove(worker);
      worker.shutdown();
      if (!task.completer.isCompleted) {
        task.completer.completeError(e);
      }
      _pump();
    }
  }

  void dispose() {
    _disposed = true;
    for (final worker in List<_ListDirWorker>.from(_workers)) {
      worker.shutdown();
    }
    _workers.clear();
    for (final task in List<_ListDirTask>.from(_queue)) {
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

/// Service providing typed Dart APIs over the Go Rclone CGO native shared library.
class RcloneService {

  RcloneService([ffi.DynamicLibrary? dylib]) : _isCustomDylib = dylib != null {
    _dylib = dylib ?? _loadLibrary();
    _bindings = RcloneBindings(_dylib);
  }
  late final ffi.DynamicLibrary _dylib;
  late final RcloneBindings _bindings;
  final bool _isCustomDylib;
  _ListDirectoryWorkerPool? _listWorkerPool;

  /// Disposes any persistent background directory worker isolates.
  void dispose() {
    _listWorkerPool?.dispose();
    _listWorkerPool = null;
  }

  static ffi.DynamicLibrary _loadLibrary() {
    if (Platform.isLinux) {
      // 1. Check relative to current working directory (useful during dev & tests)
      final localBackendLib = File(
        '${Directory.current.path}/go_backend/librclone_wrapper.so',
      );
      if (localBackendLib.existsSync()) {
        return ffi.DynamicLibrary.open(localBackendLib.path);
      }

      // 2. Check relative to executable directory (packaged desktop app)
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final bundledLib = File('$exeDir/lib/librclone_wrapper.so');
      if (bundledLib.existsSync()) {
        return ffi.DynamicLibrary.open(bundledLib.path);
      }

      // 3. Fallback to system dynamic library search path
      return ffi.DynamicLibrary.open('librclone_wrapper.so');
    } else if (Platform.isMacOS) {
      return ffi.DynamicLibrary.open('librclone_wrapper.dylib');
    } else if (Platform.isWindows) {
      // 1. Check relative to current working directory (dev & tests)
      final localBackendLib = File(
        '${Directory.current.path}/go_backend/librclone_wrapper.dll',
      );
      if (localBackendLib.existsSync()) {
        return ffi.DynamicLibrary.open(localBackendLib.path);
      }

      // 2. Check relative to executable directory (packaged desktop app)
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final bundledLib = File('$exeDir/librclone_wrapper.dll');
      if (bundledLib.existsSync()) {
        return ffi.DynamicLibrary.open(bundledLib.path);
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

  /// Gets storage quota and usage information for [remote].
  Future<StorageQuota?> getRemoteAbout(String remote) async {
    if (_isCustomDylib) {
      return _getRemoteAboutInternal(remote);
    }
    return Isolate.run(() {
      final worker = RcloneService();
      return worker._getRemoteAboutInternal(remote);
    });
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
    _listWorkerPool ??= _ListDirectoryWorkerPool();
    return _listWorkerPool!.enqueue(
      remote: remote,
      path: path,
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
  /// Offloads execution to a background [Isolate] so the UI thread stays responsive.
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
    return Isolate.run(() {
      final worker = RcloneService();
      worker._copyFileInternal(
        srcRemote: srcRemote,
        srcPath: srcPath,
        dstRemote: dstRemote,
        dstPath: dstPath,
      );
    });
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

  /// Deletes a file or directory at [filePath] on [remote].
  Future<void> deleteFile({
    required String remote,
    required String filePath,
  }) async {
    if (_isCustomDylib) {
      return _deleteFileInternal(remote: remote, filePath: filePath);
    }
    return Isolate.run(() {
      final worker = RcloneService();
      worker._deleteFileInternal(remote: remote, filePath: filePath);
    });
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
    return using((Arena arena) {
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
    return Isolate.run(() {
      final worker = RcloneService();
      return worker._startSearchInternal(requestJson);
    });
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
    return Isolate.run(() {
      final worker = RcloneService();
      return worker._getSearchStatusInternal(jobId);
    });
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

  /// Cancels an active global search job.
  Future<bool> cancelSearch(String jobId) async {
    if (_isCustomDylib) {
      return _cancelSearchInternal(jobId);
    }
    return Isolate.run(() {
      final worker = RcloneService();
      return worker._cancelSearchInternal(jobId);
    });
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
    return Isolate.run(() {
      final worker = RcloneService();
      return worker._clearSearchInternal(jobId);
    });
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
}
