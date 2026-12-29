import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/transfer_models.dart';
import 'package:unifycloud/src/providers/transfer_provider.dart';
import 'package:unifycloud/src/services/background_service.dart';

class _FakeAndroidForegroundBackend implements AndroidForegroundBackend {
  int startCalls = 0;
  int stopCalls = 0;
  bool running = false;
  String? lastTitle;
  String? lastContent;

  @override
  Future<bool> startOrUpdate({
    required String title,
    required String content,
  }) async {
    startCalls++;
    running = true;
    lastTitle = title;
    lastContent = content;
    return true;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    running = false;
  }

  @override
  Future<bool> isRunning() async => running;
}

class _FakeFlutterBackgroundService extends Fake
    implements FlutterBackgroundService {
  bool configureResult = true;
  bool throwOnConfigure = false;
  bool running = false;
  bool throwOnInvoke = false;
  int configureCalls = 0;
  int startServiceCalls = 0;
  final List<Map<String, dynamic>> invokedCalls = [];
  AndroidConfiguration? lastAndroidConfig;
  IosConfiguration? lastIosConfig;

  @override
  Future<bool> configure({
    required IosConfiguration iosConfiguration,
    required AndroidConfiguration androidConfiguration,
  }) async {
    configureCalls++;
    lastAndroidConfig = androidConfiguration;
    lastIosConfig = iosConfiguration;
    if (throwOnConfigure) {
      throw StateError('configure boom');
    }
    return configureResult;
  }

  @override
  Future<bool> isRunning() async => running;

  @override
  Future<bool> startService() async {
    startServiceCalls++;
    running = true;
    return true;
  }

  @override
  void invoke(String method, [Map<String, dynamic>? arg]) {
    if (throwOnInvoke) {
      throw StateError('invoke boom');
    }
    invokedCalls.add({'method': method, 'arg': arg});
  }
}

class _FakeAndroidServiceInstance extends Fake
    implements AndroidServiceInstance {
  final Map<String, StreamController<Map<String, dynamic>?>> _controllers = {};
  bool foreground = false;
  bool stopped = false;
  bool switchedToBackground = false;
  String? lastTitle;
  String? lastContent;

  StreamController<Map<String, dynamic>?> _controllerFor(String method) {
    return _controllers.putIfAbsent(
      method,
      StreamController<Map<String, dynamic>?>.broadcast,
    );
  }

  void emit(String method, [Map<String, dynamic>? payload]) {
    _controllerFor(method).add(payload);
  }

  @override
  Stream<Map<String, dynamic>?> on(String method) => _controllerFor(method).stream;

  @override
  Future<bool> isForegroundService() async => foreground;

  @override
  Future<void> setAsForegroundService() async {
    foreground = true;
  }

  @override
  Future<void> setAsBackgroundService() async {
    foreground = false;
    switchedToBackground = true;
  }

  @override
  Future<void> setForegroundNotificationInfo({
    required String title,
    required String content,
  }) async {
    lastTitle = title;
    lastContent = content;
  }

  @override
  Future<void> stopSelf() async {
    stopped = true;
  }

  Future<void> dispose() async {
    for (final c in _controllers.values) {
      await c.close();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppBackgroundService Platform & Lifecycle Tests', () {
    test('detects platform support and desktop initialize sets isInitialized without calling configure', () async {
      final fake = _FakeFlutterBackgroundService();
      final service = AppBackgroundService(fake);

      if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
        expect(service.isSupported, isFalse);
        expect(await service.initialize(), isTrue);
        expect(service.isInitialized, isTrue);
        expect(fake.configureCalls, equals(0));

        await service.notifyTransferProgress(
          activeCount: 1,
          totalSpeed: 500,
          averagePercentage: 25,
          formattedSpeed: '500 B/s',
        );
        await service.notifyTransfersIdle();
        await service.stop();
        expect(fake.invokedCalls, isEmpty);
      } else {
        expect(service.isSupported, isTrue);
      }
    });

    test('supported mobile path configures service, handles errors, and dispatches lifecycle events', () async {
      final fake = _FakeFlutterBackgroundService();
      final service = AppBackgroundService(fake, () => true);

      expect(service.isSupported, isTrue);
      expect(await service.initialize(locale: const Locale('it')), isTrue);
      expect(service.isInitialized, isTrue);
      expect(fake.configureCalls, equals(1));
      expect(fake.lastAndroidConfig?.notificationChannelId, equals('unifycloud_transfers'));

      // False configure result keeps isInitialized false
      fake.configureResult = false;
      final serviceFalse = AppBackgroundService(fake, () => true);
      expect(await serviceFalse.initialize(), isFalse);
      expect(serviceFalse.isInitialized, isFalse);

      // Exception during configure returns false cleanly
      fake.throwOnConfigure = true;
      final serviceErr = AppBackgroundService(fake, () => true);
      expect(await serviceErr.initialize(), isFalse);
      expect(serviceErr.isInitialized, isFalse);

      // Progress while not running and activeCount > 0 starts service and forwards locale
      fake.running = false;
      await service.notifyTransferProgress(
        activeCount: 2,
        totalSpeed: 1048576,
        averagePercentage: 50,
        formattedSpeed: '1.0 MB/s',
        locale: const Locale('it'),
      );
      expect(fake.startServiceCalls, equals(1));
      expect(fake.invokedCalls.last, equals({
        'method': 'updateTransferProgress',
        'arg': {
          'activeCount': 2,
          'totalSpeed': 1048576.0,
          'averagePercentage': 50,
          'formattedSpeed': '1.0 MB/s',
          'locale': 'it',
        },
      }));

      // Subsequent progress while already running does not call startService again
      await service.notifyTransferProgress(
        activeCount: 1,
        totalSpeed: 512,
        averagePercentage: 80,
        formattedSpeed: '512.0 B/s',
      );
      expect(fake.startServiceCalls, equals(1));

      // Idle notification when running
      await service.notifyTransfersIdle(locale: const Locale('en'));
      expect(fake.invokedCalls.last, equals({
        'method': 'setIdle',
        'arg': {'locale': 'en'},
      }));

      // Stop notification when running
      await service.stop();
      expect(fake.invokedCalls.last, equals({'method': 'stop', 'arg': null}));

      // Idle / stop when not running are no-ops
      fake.running = false;
      final countBefore = fake.invokedCalls.length;
      await service.notifyTransfersIdle();
      await service.stop();
      expect(fake.invokedCalls.length, equals(countBefore));
    });

    test('coordinates transfer and sync sources so setIdle only fires when both are idle', () async {
      final fake = _FakeFlutterBackgroundService();
      final service = AppBackgroundService(fake, () => true);
      fake.running = true;

      await service.notifyTransferProgress(
        activeCount: 1,
        totalSpeed: 1000,
        averagePercentage: 40,
        formattedSpeed: '1.0 KB/s',
      );
      await service.notifySyncProgress(
        activeCount: 1,
        totalSpeed: 2000,
        averagePercentage: 25,
        formattedSpeed: '2.0 KB/s',
      );

      // Releasing transfers while sync is still active must NOT drop foreground service to idle
      await service.notifyTransfersIdle(locale: const Locale('en'));
      expect(
        fake.invokedCalls.where((c) => c['method'] == 'setIdle'),
        isEmpty,
      );

      // Releasing sync afterwards makes all sources idle -> fires setIdle
      await service.notifySyncIdle(locale: const Locale('en'));
      expect(
        fake.invokedCalls.where((c) => c['method'] == 'setIdle'),
        hasLength(1),
      );
    });

    test('onStart handles updateTransferProgress (with null guard), setIdle, and stop; onIosBackground returns true', () async {
      final instance = _FakeAndroidServiceInstance();
      addTearDown(instance.dispose);

      onStart(instance);

      // Null event is safely ignored
      instance.emit('updateTransferProgress');
      await Future<void>.delayed(Duration.zero);
      expect(instance.foreground, isFalse);

      // Progress promotes to foreground and updates localized notification
      instance.emit('updateTransferProgress', {
        'activeCount': 3,
        'formattedSpeed': '2.5 MB/s',
        'averagePercentage': 60,
        'locale': 'en',
      });
      await Future<void>.delayed(Duration.zero);
      expect(instance.foreground, isTrue);
      expect(instance.lastTitle, contains('3'));
      expect(instance.lastContent, contains('2.5 MB/s'));
      expect(instance.lastContent, contains('60%'));

      // Idle switches back to background service and stops itself
      instance.emit('setIdle', {'locale': 'en'});
      await Future<void>.delayed(Duration.zero);
      expect(instance.foreground, isFalse);
      expect(instance.switchedToBackground, isTrue);
      expect(instance.stopped, isTrue);

      // Stop calls stopSelf
      instance.stopped = false;
      instance.emit('stop');
      await Future<void>.delayed(Duration.zero);
      expect(instance.stopped, isTrue);

      expect(await onIosBackground(instance), isTrue);
    });

    test('native Android foreground backend starts once, coordinates transfer+sync, and stops when idle', () async {
      final fakePlugin = _FakeFlutterBackgroundService();
      final fakeAndroid = _FakeAndroidForegroundBackend();
      final service = AppBackgroundService(
        fakePlugin,
        () => true,
        fakeAndroid,
        () => true,
      );

      expect(await service.initialize(locale: const Locale('en')), isTrue);
      expect(service.isInitialized, isTrue);
      // Must NEVER configure FlutterBackgroundService (no second Flutter Engine).
      expect(fakePlugin.configureCalls, equals(0));

      // First progress starts native foreground service once.
      await service.notifyTransferProgress(
        activeCount: 2,
        totalSpeed: 1024,
        averagePercentage: 20,
        formattedSpeed: '1.0 KB/s',
        locale: const Locale('en'),
      );
      expect(fakeAndroid.startCalls, equals(1));
      expect(fakeAndroid.lastTitle, contains('2'));

      // Subsequent progress ticks do NOT spam startOrUpdate (AppNotificationService owns ID 9876).
      await service.notifyTransferProgress(
        activeCount: 2,
        totalSpeed: 2048,
        averagePercentage: 50,
        formattedSpeed: '2.0 KB/s',
        locale: const Locale('en'),
      );
      expect(fakeAndroid.startCalls, equals(1));

      // Active sync alongside transfer keeps service alive when transfers go idle.
      await service.notifySyncProgress(
        activeCount: 1,
        totalSpeed: 512,
        averagePercentage: 10,
        formattedSpeed: '512 B/s',
        locale: const Locale('en'),
      );
      await service.notifyTransfersIdle(locale: const Locale('en'));
      expect(fakeAndroid.stopCalls, equals(0));

      // Once sync also goes idle, native service stops completely.
      await service.notifySyncIdle(locale: const Locale('en'));
      expect(fakeAndroid.stopCalls, equals(1));

      // Starting a new transfer afterwards re-enters foreground cleanly.
      await service.notifyTransferProgress(
        activeCount: 1,
        totalSpeed: 4096,
        averagePercentage: 5,
        formattedSpeed: '4.0 KB/s',
        locale: const Locale('en'),
      );
      expect(fakeAndroid.startCalls, equals(2));

      await service.stop();
      expect(fakeAndroid.stopCalls, equals(2));
    });

    test('Riverpod provider and TransferState speed/progress math behave accurately', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(appBackgroundServiceProvider), isA<AppBackgroundService>());

      const idleState = TransferState();
      expect(idleState.activeCount, equals(0));
      expect(idleState.formattedTotalSpeed, equals('0 B/s'));
      expect(idleState.averageProgress, equals(0.0));

      const activeState = TransferState(
        transfers: [
          TransferJob(
            id: '1',
            srcRemote: 'a',
            srcPath: '1.bin',
            dstRemote: 'b',
            dstPath: '1.bin',
            status: TransferStatus.running,
            percentage: 40,
            speed: 1024, // 1 KB/s
          ),
          TransferJob(
            id: '2',
            srcRemote: 'a',
            srcPath: '2.bin',
            dstRemote: 'b',
            dstPath: '2.bin',
            percentage: 80,
            speed: 2048, // 2 KB/s
          ),
          TransferJob(
            id: '3',
            srcRemote: 'a',
            srcPath: '3.bin',
            dstRemote: 'b',
            dstPath: '3.bin',
            status: TransferStatus.completed,
            percentage: 100,
            speed: 999999, // ignored because completed
          ),
        ],
      );
      expect(activeState.activeCount, equals(2));
      expect(activeState.formattedTotalSpeed, equals('3.0 KB/s'));
      expect(activeState.averageProgress, equals(0.6));
    });
  });
}
