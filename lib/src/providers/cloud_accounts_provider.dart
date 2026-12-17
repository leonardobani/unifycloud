import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/cloud_models.dart';
import '../models/device_mount.dart';
import '../services/directory_cache_service.dart';
import '../services/local_cloud_doc_service.dart';
import '../services/rclone_service.dart';
import '../services/secure_config_service.dart';
import '../services/thumbnail_service.dart';
import '../utils/token_utils.dart';
import 'favorites_provider.dart';
import 'file_explorer_provider.dart';
import 'settings_provider.dart';

/// State for configured cloud accounts.
class CloudAccountsState {

  const CloudAccountsState({
    this.isLoading = false,
    this.error,
    this.remotes = const [],
  });
  final bool isLoading;
  final String? error;
  final List<CloudRemote> remotes;

  bool get hasStorageData =>
      remotes.any((r) => r.quota != null && r.quota!.hasData);

  int get totalStorageBytes {
    int total = 0;
    for (final r in remotes) {
      if (r.quota != null && r.quota!.effectiveTotal > 0) {
        total += r.quota!.effectiveTotal;
      }
    }
    return total;
  }

  int get usedStorageBytes {
    int used = 0;
    for (final r in remotes) {
      if (r.quota != null && r.quota!.effectiveUsed > 0) {
        used += r.quota!.effectiveUsed;
      }
    }
    return used;
  }

  int get freeStorageBytes {
    int free = 0;
    for (final r in remotes) {
      if (r.quota != null && r.quota!.effectiveFree > 0) {
        free += r.quota!.effectiveFree;
      }
    }
    return free;
  }

  double get usedStoragePercentage {
    final t = totalStorageBytes;
    if (t <= 0) return 0.0;
    return (usedStorageBytes / t).clamp(0.0, 1.0);
  }

  CloudAccountsState copyWith({
    bool? isLoading,
    String? error,
    List<CloudRemote>? remotes,
  }) {
    return CloudAccountsState(
      isLoading: isLoading ?? this.isLoading,
      error: error,
      remotes: remotes ?? this.remotes,
    );
  }
}

/// Notifier managing connected cloud storage accounts in Riverpod 3.
class CloudAccountsNotifier extends Notifier<CloudAccountsState> {
  RcloneService get _rcloneService => ref.read(rcloneServiceProvider);
  SecureConfigService get _secureConfigService =>
      ref.read(secureConfigServiceProvider);

  bool _didHealInitialConfig = false;
  int _loadGeneration = 0;

  @override
  CloudAccountsState build() {
    _didHealInitialConfig = false;
    _loadGeneration = 0;
    scheduleMicrotask(() {
      if (ref.mounted && _loadGeneration == 0) {
        unawaited(loadRemotes());
      }
    });
    return const CloudAccountsState(isLoading: true);
  }

  /// Refreshes the list of remotes from the Go core.
  /// Emits remote metadata immediately once `listRemotes()` returns, then fills
  /// storage quotas progressively without blocking the initial cloud list.
  Future<void> loadRemotes() async {
    final generation = ++_loadGeneration;
    state = state.copyWith(isLoading: true);
    try {
      // Auto-heal any malformed token lines once on initial load (avoiding full-INI
      // plaintext export on every subsequent refresh).
      if (!_didHealInitialConfig) {
        _didHealInitialConfig = true;
        try {
          final currentIni = await _rcloneService.exportConfigInMemory();
          if (!ref.mounted || generation != _loadGeneration) return;
          final sanitized = TokenUtils.sanitizeIniConfig(currentIni);
          if (sanitized != currentIni) {
            await _rcloneService.loadConfigInMemory(sanitized);
            await _secureConfigService.saveEncryptedConfig(sanitized);
          }
        } catch (_) {}
      }

      if (!ref.mounted || generation != _loadGeneration) return;

      final list = (await _rcloneService.listRemotes())
          .where((r) => !DeviceMount.isDeviceMountRemoteName(r.name))
          .toList();
      if (!ref.mounted || generation != _loadGeneration) return;

      // Preserve any previously known quota while updated quota fetches are in flight.
      final existingQuotas = {
        for (final r in state.remotes)
          if (r.quota != null) r.name: r.quota,
      };
      final immediateRemotes = list
          .map(
            (r) => existingQuotas.containsKey(r.name)
                ? r.copyWith(quota: existingQuotas[r.name])
                : r,
          )
          .toList();

      state = state.copyWith(isLoading: false, remotes: immediateRemotes);

      final remotesWithQuota = await Future.wait(
        list.map((remote) async {
          try {
            final quota = await _rcloneService.getRemoteAbout(remote.name);
            return remote.copyWith(quota: quota);
          } catch (_) {
            return remote;
          }
        }),
      );
      if (!ref.mounted || generation != _loadGeneration) return;

      state = state.copyWith(isLoading: false, remotes: remotesWithQuota);
      try {
        ref
            .read(directoryCacheServiceProvider)
            .prewarmRemotes(remotesWithQuota.map((r) => r.name));
      } catch (_) {}
    } catch (e) {
      if (!ref.mounted || generation != _loadGeneration) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Quietly refreshes storage quotas for only [remoteNames] in the background
  /// (e.g. after a transfer or sync batch finishes) without setting `isLoading: true`.
  Future<void> refreshQuotasForRemotes(Set<String> remoteNames) async {
    if (!ref.mounted || remoteNames.isEmpty || state.remotes.isEmpty) return;
    final cleanTargets = remoteNames
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty)
        .toSet();
    if (cleanTargets.isEmpty) return;

    final matching = state.remotes
        .where((r) => cleanTargets.contains(r.name))
        .toList(growable: false);
    if (matching.isEmpty) return;

    final updatedByName = <String, StorageQuota>{};
    await Future.wait(
      matching.map((remote) async {
        try {
          final quota = await _rcloneService.getRemoteAbout(remote.name);
          if (quota != null && quota.hasData) {
            updatedByName[remote.name] = quota;
          }
        } catch (_) {}
      }),
    );
    if (!ref.mounted || updatedByName.isEmpty) return;

    final nextRemotes = state.remotes
        .map(
          (r) => updatedByName.containsKey(r.name)
              ? r.copyWith(quota: updatedByName[r.name])
              : r,
        )
        .toList(growable: false);
    state = state.copyWith(remotes: nextRemotes);
  }

  /// Adds a new remote directly in RAM and persists the encrypted configuration.
  Future<void> addRemote({
    required String name,
    required String type,
    Map<String, String> options = const {},
  }) async {
    state = state.copyWith(isLoading: true);
    try {
      final sanitizedOptions = Map<String, String>.from(options);
      if (sanitizedOptions.containsKey('token')) {
        sanitizedOptions['token'] =
            TokenUtils.normalizeTokenJson(sanitizedOptions['token']!);
      }

      await _rcloneService.setRemoteConfig(
        remoteName: name,
        remoteType: type,
        options: sanitizedOptions,
      );

      // Export updated configuration from RAM and save to secure storage
      // (excluding ephemeral auto-discovered device mounts)
      final exportedIni = stripTransientMountSections(
        await _rcloneService.exportConfigInMemory(),
      );
      await _secureConfigService.saveEncryptedConfig(exportedIni);
      try {
        ref.read(directoryCacheServiceProvider).invalidateRemote(name);
      } catch (_) {}
      try {
        unawaited(ref.read(thumbnailServiceProvider).invalidateRemote(name));
      } catch (_) {}
      try {
        ref.read(fileExplorerProvider.notifier)
          ..invalidateSharedRemote(name)
          ..invalidateTrashRemote(name);
        ref.read(secondaryFileExplorerProvider.notifier)
          ..invalidateSharedRemote(name)
          ..invalidateTrashRemote(name);
      } catch (_) {}

      await loadRemotes();
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  /// Removes a remote from RAM and updates encrypted secure storage.
  Future<void> deleteRemote(String name) async {
    state = state.copyWith(isLoading: true);
    try {
      await _rcloneService.deleteRemote(name);
      final exportedIni = stripTransientMountSections(
        await _rcloneService.exportConfigInMemory(),
      );
      await _secureConfigService.saveEncryptedConfig(exportedIni);
      try {
        ref.read(directoryCacheServiceProvider).invalidateRemote(name);
      } catch (_) {}
      try {
        unawaited(ref.read(thumbnailServiceProvider).invalidateRemote(name));
      } catch (_) {}
      try {
        ref.read(fileExplorerProvider.notifier)
          ..invalidateSharedRemote(name)
          ..invalidateTrashRemote(name)
          ..resetIfViewingRemote(name);
        ref.read(secondaryFileExplorerProvider.notifier)
          ..invalidateSharedRemote(name)
          ..invalidateTrashRemote(name)
          ..resetIfViewingRemote(name);
      } catch (_) {}
      try {
        await ref.read(favoritesProvider.notifier).removeByRemote(name);
      } catch (_) {}
      try {
        await ref
            .read(settingsProvider.notifier)
            .pruneSearchDriveOverridesForRemote(name);
      } catch (_) {}
      try {
        await ref
            .read(localCloudDocRegistryProvider.notifier)
            .removeByRemote(name);
      } catch (_) {}

      await loadRemotes();
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  /// Strips ephemeral auto-discovered `__uc_mount_*` INI sections before persisting config.
  static String stripTransientMountSections(String ini) {
    final lines = ini.split('\n');
    final out = <String>[];
    var skipping = false;
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
        final sectionName = trimmed.substring(1, trimmed.length - 1).trim();
        skipping = DeviceMount.isDeviceMountRemoteName(sectionName);
      }
      if (!skipping) {
        out.add(line);
      }
    }
    return out.join('\n').trim();
  }
}

/// Provider for [CloudAccountsNotifier].
final cloudAccountsProvider =
    NotifierProvider<CloudAccountsNotifier, CloudAccountsState>(
  CloudAccountsNotifier.new,
);
