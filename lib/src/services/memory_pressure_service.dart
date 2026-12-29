import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'directory_cache_service.dart';
import 'rclone_service.dart';
import 'thumbnail_service.dart';

/// Riverpod provider exposing [MemoryPressureService].
final memoryPressureServiceProvider = Provider<MemoryPressureService>((ref) {
  final service = MemoryPressureService(
    rcloneService: ref.read(rcloneServiceProvider),
    thumbnailService: ref.read(thumbnailServiceProvider),
    directoryCacheService: ref.read(directoryCacheServiceProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Coordinates cache trimming and Go heap compaction across app backgrounding
/// and OS memory-pressure warnings (`onTrimMemory` / `didHaveMemoryPressure`).
///
/// On mobile platforms (Android/iOS), also caps Flutter's global [ImageCache]
/// to a tighter budget (36 MB / 300 images) and clears it when backgrounded so
/// the OS is far less likely to kill backgrounded transfers/syncs.
class MemoryPressureService with WidgetsBindingObserver {
  MemoryPressureService({
    required this.rcloneService,
    required this.thumbnailService,
    required this.directoryCacheService,
    @visibleForTesting this.isMobileOverride,
    DateTime Function()? clock,
    this.backgroundTrimCooldown = const Duration(seconds: 5),
    this.pressureTrimCooldown = const Duration(seconds: 3),
  }) : _clock = clock ?? DateTime.now;

  static const int mobileImageCacheMaxBytes = 36 * 1024 * 1024;
  static const int mobileImageCacheMaxCount = 300;

  final RcloneService rcloneService;
  final ThumbnailService thumbnailService;
  final DirectoryCacheService directoryCacheService;
  final bool Function()? isMobileOverride;
  final DateTime Function() _clock;
  final Duration backgroundTrimCooldown;
  final Duration pressureTrimCooldown;

  bool _initialized = false;
  DateTime? _lastBackgroundTrimAt;
  DateTime? _lastPressureTrimAt;

  bool get _isMobile {
    if (isMobileOverride != null) return isMobileOverride!();
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  /// Registers lifecycle/memory-pressure observer and applies mobile imageCache cap.
  void initialize() {
    if (_initialized) return;
    _initialized = true;
    try {
      WidgetsBinding.instance.addObserver(this);
      if (_isMobile) {
        final imageCache = PaintingBinding.instance.imageCache;
        imageCache.maximumSizeBytes = mobileImageCacheMaxBytes;
        imageCache.maximumSize = mobileImageCacheMaxCount;
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      unawaited(handleBackgrounded());
    }
  }

  @override
  void didHaveMemoryPressure() {
    unawaited(handleMemoryPressure());
  }

  /// Releases decoded bitmaps, thumbnail LRU, idle FFI worker isolates, and
  /// idle Go heap pages when the app moves to the background.
  ///
  /// Preserves [DirectoryCacheService] so returning to the app stays instant
  /// unless the OS signals actual memory pressure.
  Future<void> handleBackgrounded() async {
    final now = _clock();
    if (_lastBackgroundTrimAt != null &&
        now.difference(_lastBackgroundTrimAt!) < backgroundTrimCooldown) {
      return;
    }
    _lastBackgroundTrimAt = now;

    try {
      final imageCache = PaintingBinding.instance.imageCache;
      imageCache.clear();
      imageCache.clearLiveImages();
    } catch (_) {}
    try {
      thumbnailService.clearMemoryCache();
    } catch (_) {}
    try {
      rcloneService.shutdownIdleWorkers();
    } catch (_) {}
    try {
      await rcloneService.trimMemory();
    } catch (_) {}
  }

  /// Aggressively drops all in-memory caches and returns freed Go heap pages
  /// to the OS when Android/iOS signals memory pressure.
  Future<void> handleMemoryPressure() async {
    final now = _clock();
    if (_lastPressureTrimAt != null &&
        now.difference(_lastPressureTrimAt!) < pressureTrimCooldown) {
      return;
    }
    _lastPressureTrimAt = now;

    try {
      final imageCache = PaintingBinding.instance.imageCache;
      imageCache.clear();
      imageCache.clearLiveImages();
    } catch (_) {}
    try {
      thumbnailService.clearMemoryCache();
    } catch (_) {}
    try {
      directoryCacheService.clearAll();
    } catch (_) {}
    try {
      rcloneService.shutdownIdleWorkers();
    } catch (_) {}
    try {
      await rcloneService.trimMemory(aggressive: true);
    } catch (_) {}
  }

  /// Unregisters the lifecycle observer.
  void dispose() {
    if (!_initialized) return;
    _initialized = false;
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
  }
}
