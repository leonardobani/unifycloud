import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../providers/settings_provider.dart';

/// Persistence helper tracking whether the user has already seen the first-launch
/// interactive Quick Guide. Stored separately from [AppSettings] so resetting
/// preferences never re-triggers onboarding and upgrading users are never interrupted.
class QuickGuideService {
  QuickGuideService._();

  static const String quickGuideSeenStorageKey =
      'unifycloud_quick_guide_seen_v1';

  /// Returns `true` only on a genuine brand-new install (no seen flag, no
  /// previously persisted settings, and no saved cloud remotes).
  ///
  /// For existing upgrading users, best-effort marks the guide as seen and
  /// returns `false`.
  static Future<bool> shouldShowOnStartup(
    FlutterSecureStorage storage, {
    required bool hasSavedConfig,
  }) async {
    try {
      final seen = await storage.read(key: quickGuideSeenStorageKey);
      if (seen == 'true') {
        return false;
      }

      if (hasSavedConfig) {
        await markSeen(storage);
        return false;
      }

      final existingSettings =
          await storage.read(key: SettingsNotifier.settingsStorageKey);
      if (existingSettings != null && existingSettings.trim().isNotEmpty) {
        await markSeen(storage);
        return false;
      }

      return true;
    } catch (_) {
      return false;
    }
  }

  /// Persists that the Quick Guide has been seen (best-effort).
  static Future<void> markSeen(FlutterSecureStorage storage) async {
    try {
      await storage.write(key: quickGuideSeenStorageKey, value: 'true');
    } catch (_) {}
  }
}

/// Riverpod notifier holding whether the first-launch Quick Guide is pending display.
class QuickGuidePendingNotifier extends Notifier<bool> {
  QuickGuidePendingNotifier([this._initialPending = false]);

  final bool _initialPending;

  @override
  bool build() => _initialPending;

  /// Consumes the pending flag so the modal is presented at most once.
  bool consume() {
    if (!state) return false;
    state = false;
    return true;
  }
}

/// Provider indicating whether the first-launch Quick Guide should be shown.
/// Defaults to `false` so existing widget tests are never blocked by a modal.
final quickGuidePendingProvider =
    NotifierProvider<QuickGuidePendingNotifier, bool>(
  QuickGuidePendingNotifier.new,
);
