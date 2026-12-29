import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/services/directory_cache_service.dart';
import 'package:unifycloud/src/services/memory_pressure_service.dart';
import 'package:unifycloud/src/services/rclone_service.dart';
import 'package:unifycloud/src/services/thumbnail_service.dart';

class _FakeRcloneService extends Fake implements RcloneService {
  int shutdownIdleCalls = 0;
  final List<bool> trimAggressiveArgs = [];

  @override
  void shutdownIdleWorkers() {
    shutdownIdleCalls++;
  }

  @override
  Future<void> trimMemory({bool aggressive = false}) async {
    trimAggressiveArgs.add(aggressive);
  }
}

class _FakeThumbnailService extends Fake implements ThumbnailService {
  int clearCalls = 0;

  @override
  void clearMemoryCache() {
    clearCalls++;
  }
}

class _FakeDirectoryCacheService extends Fake implements DirectoryCacheService {
  int clearCalls = 0;

  @override
  void clearAll() {
    clearCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MemoryPressureService Tests', () {
    test('initialize caps mobile imageCache to 36 MB / 300 images', () {
      final imageCache = PaintingBinding.instance.imageCache;
      final prevBytes = imageCache.maximumSizeBytes;
      final prevCount = imageCache.maximumSize;
      addTearDown(() {
        imageCache.maximumSizeBytes = prevBytes;
        imageCache.maximumSize = prevCount;
      });

      final service = MemoryPressureService(
        rcloneService: _FakeRcloneService(),
        thumbnailService: _FakeThumbnailService(),
        directoryCacheService: _FakeDirectoryCacheService(),
        isMobileOverride: () => true,
      );
      addTearDown(service.dispose);

      service.initialize();
      expect(imageCache.maximumSizeBytes, equals(36 * 1024 * 1024));
      expect(imageCache.maximumSize, equals(300));
    });

    test('handleBackgrounded clears image/thumb caches and trims Go non-aggressively while keeping dir cache', () async {
      final rclone = _FakeRcloneService();
      final thumbs = _FakeThumbnailService();
      final dirCache = _FakeDirectoryCacheService();
      var now = DateTime(2026, 12, 29, 12);

      final service = MemoryPressureService(
        rcloneService: rclone,
        thumbnailService: thumbs,
        directoryCacheService: dirCache,
        isMobileOverride: () => true,
        clock: () => now,
      );
      addTearDown(service.dispose);

      await service.handleBackgrounded();
      expect(thumbs.clearCalls, equals(1));
      expect(dirCache.clearCalls, equals(0));
      expect(rclone.shutdownIdleCalls, equals(1));
      expect(rclone.trimAggressiveArgs, equals([false]));

      // Rapid second hidden/paused transition is debounced.
      now = now.add(const Duration(seconds: 2));
      await service.handleBackgrounded();
      expect(thumbs.clearCalls, equals(1));
      expect(rclone.shutdownIdleCalls, equals(1));

      // After cooldown, trims again.
      now = now.add(const Duration(seconds: 5));
      await service.handleBackgrounded();
      expect(thumbs.clearCalls, equals(2));
      expect(rclone.shutdownIdleCalls, equals(2));
      expect(rclone.trimAggressiveArgs, equals([false, false]));
    });

    test('handleMemoryPressure aggressively clears all caches including DirectoryCacheService', () async {
      final rclone = _FakeRcloneService();
      final thumbs = _FakeThumbnailService();
      final dirCache = _FakeDirectoryCacheService();
      var now = DateTime(2026, 12, 29, 12);

      final service = MemoryPressureService(
        rcloneService: rclone,
        thumbnailService: thumbs,
        directoryCacheService: dirCache,
        isMobileOverride: () => true,
        clock: () => now,
      );
      addTearDown(service.dispose);

      await service.handleMemoryPressure();
      expect(thumbs.clearCalls, equals(1));
      expect(dirCache.clearCalls, equals(1));
      expect(rclone.shutdownIdleCalls, equals(1));
      expect(rclone.trimAggressiveArgs, equals([true]));

      // Debounced within cooldown.
      now = now.add(const Duration(seconds: 1));
      await service.handleMemoryPressure();
      expect(dirCache.clearCalls, equals(1));
    });
  });
}
