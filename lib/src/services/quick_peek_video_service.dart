import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/quick_peek_models.dart';
import 'file_opener_service.dart';
import 'rclone_service.dart';

/// Playback lifecycle status for a QuickPeek video session.
enum QuickPeekVideoStatus {
  initializing,
  ready,
  playing,
  paused,
  buffering,
  completed,
  unavailable,
  error,
}

/// Immutable state snapshot emitted by [QuickPeekVideoController].
class QuickPeekVideoState {
  const QuickPeekVideoState({
    this.status = QuickPeekVideoStatus.initializing,
    this.textureId,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.width = 0,
    this.height = 0,
    this.volume = 1.0,
    this.muted = false,
    this.speed = 1.0,
    this.looping = false,
    this.sourceLabel = 'stream',
    this.errorMessage,
  });

  final QuickPeekVideoStatus status;
  final int? textureId;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final int width;
  final int height;
  final double volume;
  final bool muted;
  final double speed;
  final bool looping;
  final String sourceLabel;
  final String? errorMessage;

  bool get isPlaying => status == QuickPeekVideoStatus.playing;
  bool get isBuffering =>
      status == QuickPeekVideoStatus.initializing ||
      status == QuickPeekVideoStatus.buffering;
  bool get hasTexture => textureId != null && textureId! >= 0;
  double get aspectRatio => (width > 0 && height > 0) ? width / height : 16 / 9;

  QuickPeekVideoState copyWith({
    QuickPeekVideoStatus? status,
    int? textureId,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    int? width,
    int? height,
    double? volume,
    bool? muted,
    double? speed,
    bool? looping,
    String? sourceLabel,
    String? errorMessage,
  }) {
    return QuickPeekVideoState(
      status: status ?? this.status,
      textureId: textureId ?? this.textureId,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      buffered: buffered ?? this.buffered,
      width: width ?? this.width,
      height: height ?? this.height,
      volume: volume ?? this.volume,
      muted: muted ?? this.muted,
      speed: speed ?? this.speed,
      looping: looping ?? this.looping,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Abstract platform adapter for native texture video playback (Android MediaPlayer
/// / Linux dlopen GStreamer) — injectable in widget & unit tests.
abstract class QuickPeekVideoPlatform {
  Stream<Map<String, dynamic>> get events;

  Future<({int playerId, int textureId})> create({
    required String uri,
    bool autoPlay = true,
  });
  Future<void> play(int playerId);
  Future<void> pause(int playerId);
  Future<void> seekTo(int playerId, Duration position);
  Future<void> setVolume(int playerId, double volume);
  Future<void> setPlaybackSpeed(int playerId, double speed);
  Future<void> setLooping(int playerId, bool looping);
  Future<void> disposePlayer(int playerId);
}

class MethodChannelQuickPeekVideoPlatform implements QuickPeekVideoPlatform {
  static const MethodChannel _method =
      MethodChannel('dev.leonardobani.unifycloud/quick_peek_video');
  static const EventChannel _event =
      EventChannel('dev.leonardobani.unifycloud/quick_peek_video_events');

  Stream<Map<String, dynamic>>? _broadcastEvents;

  @override
  Stream<Map<String, dynamic>> get events {
    _broadcastEvents ??= _event
        .receiveBroadcastStream()
        .map((dynamic raw) {
          if (raw is Map) {
            return raw.map((k, v) => MapEntry(k.toString(), v));
          }
          return const <String, dynamic>{};
        })
        .asBroadcastStream(
          onCancel: (sub) {
            sub.cancel();
            _broadcastEvents = null;
          },
        );
    return _broadcastEvents!;
  }

  @override
  Future<({int playerId, int textureId})> create({
    required String uri,
    bool autoPlay = true,
  }) async {
    final res = await _method.invokeMapMethod<String, dynamic>(
      'create',
      {'uri': uri, 'autoPlay': autoPlay},
    );
    if (res == null) {
      throw PlatformException(
        code: 'UNAVAILABLE',
        message: 'Native video player returned null',
      );
    }
    return (
      playerId: (res['playerId'] as num).toInt(),
      textureId: (res['textureId'] as num).toInt(),
    );
  }

  @override
  Future<void> play(int playerId) =>
      _method.invokeMethod<void>('play', {'playerId': playerId});

  @override
  Future<void> pause(int playerId) =>
      _method.invokeMethod<void>('pause', {'playerId': playerId});

  @override
  Future<void> seekTo(int playerId, Duration position) =>
      _method.invokeMethod<void>('seekTo', {
        'playerId': playerId,
        'positionMs': position.inMilliseconds,
      });

  @override
  Future<void> setVolume(int playerId, double volume) =>
      _method.invokeMethod<void>('setVolume', {
        'playerId': playerId,
        'volume': volume.clamp(0.0, 1.0),
      });

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) =>
      _method.invokeMethod<void>('setPlaybackSpeed', {
        'playerId': playerId,
        'speed': speed.clamp(0.25, 4.0),
      });

  @override
  Future<void> setLooping(int playerId, bool looping) =>
      _method.invokeMethod<void>('setLooping', {
        'playerId': playerId,
        'looping': looping,
      });

  @override
  Future<void> disposePlayer(int playerId) =>
      _method.invokeMethod<void>('dispose', {'playerId': playerId});
}

/// Riverpod provider exposing [QuickPeekVideoPlatform] (overridable in tests).
final quickPeekVideoPlatformProvider = Provider<QuickPeekVideoPlatform>((ref) {
  return MethodChannelQuickPeekVideoPlatform();
});

/// Manages a single video playback session inside QuickPeek, resolving local/cached
/// files directly or opening a Go loopback HTTP Range stream for cloud/vault videos.
class QuickPeekVideoController extends ValueNotifier<QuickPeekVideoState> {
  QuickPeekVideoController({
    required this.entry,
    required this.rcloneService,
    required this.fileOpenerService,
    required this.platform,
    this.createTimeout = const Duration(seconds: 15),
    this.startupStallTimeout = const Duration(seconds: 20),
  }) : super(const QuickPeekVideoState());

  final QuickPeekEntry entry;
  final RcloneService rcloneService;
  final FileOpenerService fileOpenerService;
  final QuickPeekVideoPlatform platform;
  final Duration createTimeout;
  final Duration startupStallTimeout;

  int? _playerId;
  String? _streamId;
  StreamSubscription<Map<String, dynamic>>? _eventSub;
  final List<Map<String, dynamic>> _pendingEvents = [];
  Timer? _startupTimer;
  bool _disposed = false;

  Future<void> initialize({bool autoPlay = true}) async {
    if (_disposed) return;
    _startupTimer?.cancel();
    _startupTimer = null;
    await _eventSub?.cancel();
    _eventSub = null;
    _pendingEvents.clear();
    if (_playerId != null) {
      final oldId = _playerId!;
      _playerId = null;
      unawaited(platform.disposePlayer(oldId));
    }
    if (_streamId != null) {
      final oldStream = _streamId!;
      _streamId = null;
      unawaited(rcloneService.stopMediaStream(oldStream));
    }

    value = const QuickPeekVideoState();

    try {
      String mediaUri;
      String sourceLabel;

      // 1. Prefer direct local disk or already-cached regular preview (0 network bytes).
      final existingFile = await fileOpenerService.findCachedPreviewFile(
        item: entry.item,
        remote: entry.remote,
        currentPath: entry.currentPath,
        sharedItem: entry.sharedItem,
      );
      if (_disposed) return;

      if (existingFile != null && await existingFile.exists()) {
        mediaUri = existingFile.path;
        sourceLabel = entry.isLocal ? 'local_file' : 'preview_cache';
      } else {
        // 2. Open authenticated Go loopback HTTP Range stream (supports Drive,
        //    OneDrive, Dropbox, Nextcloud, S3, SFTP, Shared, and Crypt E2E Vaults).
        final streamInfo = await rcloneService.startMediaStream({
          'remote': entry.remote,
          if (entry.remoteType != null) 'remote_type': entry.remoteType,
          'file_path': entry.canonicalPath,
          'file_name': entry.item.name,
          if (entry.item.mimeType != null) 'mime_type': entry.item.mimeType,
          'size': entry.item.size,
          'is_shared': entry.isShared,
          if (entry.sharedItem != null) ...{
            'item_id': entry.sharedItem!.id,
            if (entry.sharedItem!.remoteDriveId != null)
              'remote_drive_id': entry.sharedItem!.remoteDriveId,
            'is_mounted': entry.sharedItem!.isMounted,
            if (entry.sharedItem!.webUrl != null)
              'web_url': entry.sharedItem!.webUrl,
            if (entry.sharedItem!.resourceKey != null)
              'resource_key': entry.sharedItem!.resourceKey,
          },
        }).timeout(createTimeout);
        if (_disposed) {
          unawaited(rcloneService.stopMediaStream(streamInfo.streamId));
          return;
        }
        _streamId = streamInfo.streamId;
        mediaUri = streamInfo.url;
        sourceLabel = entry.isCryptVault ? 'vault_stream' : 'live_stream';
      }

      if (!Platform.isAndroid &&
          !Platform.isLinux &&
          platform is MethodChannelQuickPeekVideoPlatform) {
        _releaseActiveResources();
        value = value.copyWith(
          status: QuickPeekVideoStatus.unavailable,
          sourceLabel: sourceLabel,
        );
        return;
      }

      // Subscribe BEFORE invoking native create() so fast local files never drop
      // their initial ready/playing/error event during the EventChannel handshake.
      _eventSub = platform.events.listen(
        _handleEvent,
        onError: (_) {},
      );

      final created = await platform
          .create(uri: mediaUri, autoPlay: autoPlay)
          .timeout(createTimeout);
      if (_disposed) {
        unawaited(platform.disposePlayer(created.playerId));
        return;
      }
      _playerId = created.playerId;
      value = value.copyWith(
        textureId: created.textureId,
        sourceLabel: sourceLabel,
      );

      if (_pendingEvents.isNotEmpty) {
        final buffered = List<Map<String, dynamic>>.from(_pendingEvents);
        _pendingEvents.clear();
        for (final ev in buffered) {
          _handleEvent(ev);
        }
      }

      // Guard against codecs/streams that stall forever in initializing state.
      if (value.status == QuickPeekVideoStatus.initializing &&
          startupStallTimeout > Duration.zero) {
        _startupTimer = Timer(startupStallTimeout, () {
          if (_disposed || value.status != QuickPeekVideoStatus.initializing) {
            return;
          }
          value = value.copyWith(
            status: QuickPeekVideoStatus.error,
            errorMessage: 'Timed out starting video playback',
          );
        });
      }
    } on PlatformException catch (e) {
      _releaseActiveResources();
      if (_disposed) return;
      if (e.code == 'UNAVAILABLE') {
        value = value.copyWith(
          status: QuickPeekVideoStatus.unavailable,
          errorMessage: e.message,
        );
      } else {
        value = value.copyWith(
          status: QuickPeekVideoStatus.error,
          errorMessage: e.message ?? e.code,
        );
      }
    } on MissingPluginException {
      _releaseActiveResources();
      if (_disposed) return;
      value = value.copyWith(status: QuickPeekVideoStatus.unavailable);
    } on TimeoutException {
      _releaseActiveResources();
      if (_disposed) return;
      value = value.copyWith(
        status: QuickPeekVideoStatus.error,
        errorMessage: 'Timed out initializing video player',
      );
    } catch (e) {
      _releaseActiveResources();
      if (_disposed) return;
      value = value.copyWith(
        status: QuickPeekVideoStatus.error,
        errorMessage: e.toString(),
      );
    }
  }

  void _releaseActiveResources() {
    _startupTimer?.cancel();
    _startupTimer = null;
    final sub = _eventSub;
    _eventSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    _pendingEvents.clear();
    final pid = _playerId;
    _playerId = null;
    if (pid != null) {
      unawaited(platform.disposePlayer(pid));
    }
    final sid = _streamId;
    _streamId = null;
    if (sid != null) {
      unawaited(rcloneService.stopMediaStream(sid));
    }
  }

  void _handleEvent(Map<String, dynamic> event) {
    if (_disposed) return;
    if (_playerId == null) {
      if (_pendingEvents.length < 32) {
        _pendingEvents.add(event);
      }
      return;
    }
    final pid = (event['playerId'] as num?)?.toInt();
    if (pid != _playerId) return;

    final stateStr = event['state'] as String? ?? '';
    final posMs = (event['positionMs'] as num?)?.toInt();
    final durMs = (event['durationMs'] as num?)?.toInt();
    final bufMs = (event['bufferedMs'] as num?)?.toInt();
    final w = (event['width'] as num?)?.toInt();
    final h = (event['height'] as num?)?.toInt();
    final err = event['error'] as String?;

    final QuickPeekVideoStatus nextStatus = switch (stateStr) {
      'ready' => QuickPeekVideoStatus.ready,
      'playing' => QuickPeekVideoStatus.playing,
      'paused' => QuickPeekVideoStatus.paused,
      'buffering' => QuickPeekVideoStatus.buffering,
      'completed' => QuickPeekVideoStatus.completed,
      'error' => QuickPeekVideoStatus.error,
      _ => value.status,
    };

    if (nextStatus != QuickPeekVideoStatus.initializing) {
      _startupTimer?.cancel();
      _startupTimer = null;
    }

    value = value.copyWith(
      status: nextStatus,
      position: posMs != null ? Duration(milliseconds: posMs) : null,
      duration: durMs != null ? Duration(milliseconds: durMs) : null,
      buffered: bufMs != null ? Duration(milliseconds: bufMs) : null,
      width: (w != null && w > 0) ? w : null,
      height: (h != null && h > 0) ? h : null,
      errorMessage: err,
    );
  }

  Future<void> togglePlayPause() async {
    if (_disposed || _playerId == null) return;
    if (value.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> play() async {
    if (_disposed || _playerId == null) return;
    await platform.play(_playerId!);
    if (!_disposed) {
      value = value.copyWith(status: QuickPeekVideoStatus.playing);
    }
  }

  Future<void> pause() async {
    if (_disposed || _playerId == null) return;
    await platform.pause(_playerId!);
    if (!_disposed) {
      value = value.copyWith(status: QuickPeekVideoStatus.paused);
    }
  }

  Future<void> seekTo(Duration target) async {
    if (_disposed || _playerId == null) return;
    final clampedMs = value.duration > Duration.zero
        ? target.inMilliseconds.clamp(0, value.duration.inMilliseconds)
        : target.inMilliseconds.clamp(0, 1 << 30);
    final clamped = Duration(milliseconds: clampedMs);
    value = value.copyWith(position: clamped);
    await platform.seekTo(_playerId!, clamped);
  }

  Future<void> skipBy(Duration delta) async {
    await seekTo(value.position + delta);
  }

  Future<void> toggleMute() async {
    if (_disposed || _playerId == null) return;
    final nextMuted = !value.muted;
    value = value.copyWith(muted: nextMuted);
    await platform.setVolume(_playerId!, nextMuted ? 0.0 : value.volume);
  }

  Future<void> setVolume(double volume) async {
    if (_disposed || _playerId == null) return;
    final clamped = volume.clamp(0.0, 1.0);
    value = value.copyWith(volume: clamped, muted: clamped == 0.0);
    await platform.setVolume(_playerId!, clamped);
  }

  Future<void> setPlaybackSpeed(double speed) async {
    if (_disposed || _playerId == null) return;
    value = value.copyWith(speed: speed);
    await platform.setPlaybackSpeed(_playerId!, speed);
  }

  Future<void> toggleLooping() async {
    if (_disposed || _playerId == null) return;
    final next = !value.looping;
    value = value.copyWith(looping: next);
    await platform.setLooping(_playerId!, next);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _startupTimer?.cancel();
    _startupTimer = null;
    _pendingEvents.clear();
    unawaited(_eventSub?.cancel());
    _eventSub = null;
    final pid = _playerId;
    _playerId = null;
    if (pid != null) {
      unawaited(platform.disposePlayer(pid));
    }
    final sid = _streamId;
    _streamId = null;
    if (sid != null) {
      unawaited(rcloneService.stopMediaStream(sid));
    }
    super.dispose();
  }
}
