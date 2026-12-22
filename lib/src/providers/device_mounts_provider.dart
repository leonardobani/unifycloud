import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/device_mount.dart';
import '../services/device_mounts_service.dart';
import '../services/rclone_service.dart';
import 'settings_provider.dart';

/// State for auto-discovered device storage mounts (USB, SD, HDD, SSD, internal).
class DeviceMountsState {
  const DeviceMountsState({
    this.isLoading = false,
    this.mounts = const [],
    this.error,
  });

  final bool isLoading;
  final List<DeviceMount> mounts;
  final String? error;

  DeviceMount? findByRemoteName(String? remoteName) {
    if (remoteName == null || remoteName.isEmpty) return null;
    for (final m in mounts) {
      if (m.remoteName == remoteName) return m;
    }
    return null;
  }

  DeviceMountsState copyWith({
    bool? isLoading,
    List<DeviceMount>? mounts,
    String? error,
  }) {
    return DeviceMountsState(
      isLoading: isLoading ?? this.isLoading,
      mounts: mounts ?? this.mounts,
      error: error,
    );
  }
}

/// Provider exposing currently mounted device disks.
final deviceMountsProvider =
    NotifierProvider<DeviceMountsNotifier, DeviceMountsState>(
  DeviceMountsNotifier.new,
);

/// Discovers mounted disks, registers ephemeral in-memory rclone `local` remotes
/// for each mount, and cleans up unplugged volumes on resume or refresh.
class DeviceMountsNotifier extends Notifier<DeviceMountsState>
    with WidgetsBindingObserver {
  bool _disposed = false;
  bool _isRefreshing = false;
  bool _refreshPending = false;
  bool _refreshPendingQuiet = true;
  final Set<String> _registeredRemotes = {};

  DeviceMountsService get _service => ref.read(deviceMountsServiceProvider);
  RcloneService get _rclone => ref.read(rcloneServiceProvider);

  @override
  DeviceMountsState build() {
    _disposed = false;
    ref.listen<bool>(
      settingsProvider.select((s) => s.showAllDeviceMounts),
      (previous, next) {
        if (previous != next) {
          unawaited(refresh());
        }
      },
    );
    try {
      final binding = WidgetsBinding.instance;
      binding.addObserver(this);
      ref.onDispose(() {
        _disposed = true;
        binding.removeObserver(this);
      });
    } catch (_) {
      ref.onDispose(() {
        _disposed = true;
      });
    }

    if (_service.isHermeticTestNoop) {
      return const DeviceMountsState();
    }
    scheduleMicrotask(refresh);
    return const DeviceMountsState(isLoading: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(refresh());
    }
  }

  /// Re-scans OS storage mounts and syncs ephemeral in-memory rclone remotes.
  Future<void> refresh() => _refreshInternal(quiet: false);

  /// Quietly refreshes OS storage mounts and quotas without toggling `isLoading`
  /// or clobbering state on transient errors when mounts are already loaded.
  Future<void> refreshQuietly() => _refreshInternal(quiet: true);

  Future<void> _refreshInternal({required bool quiet}) async {
    if (_disposed) return;
    if (_isRefreshing) {
      _refreshPending = true;
      _refreshPendingQuiet = _refreshPendingQuiet && quiet;
      return;
    }
    _isRefreshing = true;
    _refreshPendingQuiet = true;
    if (!quiet || state.mounts.isEmpty) {
      state = state.copyWith(isLoading: true);
    }
    try {
      var includeAll = false;
      try {
        includeAll = ref.read(settingsProvider).showAllDeviceMounts;
      } catch (_) {}
      final discovered = await _service.discoverMounts(
        includeReadOnlyAndSystem: includeAll,
      );
      if (_disposed) return;

      final activeNames = discovered.map((m) => m.remoteName).toSet();
      final staleNames = _registeredRemotes.difference(activeNames).toList();
      for (final stale in staleNames) {
        try {
          await _rclone.deleteRemote(stale);
        } catch (_) {}
        _registeredRemotes.remove(stale);
      }

      final enriched = await Future.wait(
        discovered.map((mount) async {
          try {
            await _rclone.setRemoteConfig(
              remoteName: mount.remoteName,
              remoteType: 'local',
              options: {
                'root': mount.mountPath,
              },
            );
            _registeredRemotes.add(mount.remoteName);
          } catch (_) {}

          if (mount.quota != null && mount.quota!.hasData) {
            return mount;
          }
          try {
            final quota = await _rclone.getRemoteAbout(mount.remoteName);
            return mount.copyWith(quota: quota);
          } catch (_) {
            return mount;
          }
        }),
      );

      if (_disposed) return;
      state = state.copyWith(isLoading: false, mounts: enriched);
    } catch (e) {
      if (_disposed) return;
      if (!quiet || state.mounts.isEmpty) {
        state = state.copyWith(isLoading: false, error: e.toString());
      }
    } finally {
      _isRefreshing = false;
      if (_refreshPending && !_disposed) {
        final nextQuiet = _refreshPendingQuiet;
        _refreshPending = false;
        _refreshPendingQuiet = true;
        unawaited(_refreshInternal(quiet: nextQuiet));
      }
    }
  }
}
