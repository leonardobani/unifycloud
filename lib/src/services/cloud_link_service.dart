import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/cloud_link_models.dart';

/// Riverpod notifier holding an incoming OS deep link / share intent URL waiting
/// to be processed by the mounted, unlocked UI.
class PendingCloudLinkNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void enqueue(String rawText) {
    final extracted = CloudLinkParser.extractUrl(rawText);
    if (extracted != null && extracted.isNotEmpty) {
      state = extracted;
    }
  }

  /// Consumes and clears the current pending URL, returning it to the caller.
  String? take() {
    final current = state;
    if (current != null) {
      state = null;
    }
    return current;
  }

  void clear() {
    state = null;
  }
}

final pendingCloudLinkProvider =
    NotifierProvider<PendingCloudLinkNotifier, String?>(
  PendingCloudLinkNotifier.new,
);

/// Bridges Android `ACTION_VIEW`/`ACTION_SEND` intents, Linux `GApplication::open`,
/// and desktop CLI URL arguments into [pendingCloudLinkProvider].
class CloudLinkService {
  CloudLinkService({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'dev.leonardobani.unifycloud/deep_links';

  final MethodChannel _channel;
  bool _initialized = false;

  /// Initializes platform channel listeners and checks for any cold-start deep link
  /// or CLI URL argument. Safe to call in tests or unsupported platforms.
  Future<void> initialize({
    required void Function(String url) onLinkReceived,
    List<String> startupArgs = const [],
  }) async {
    if (_initialized) return;
    _initialized = true;

    // 1. Check startup CLI arguments first (Windows, macOS, or Linux non-D-Bus launch).
    for (final arg in startupArgs) {
      final extracted = CloudLinkParser.extractUrl(arg);
      if (extracted != null) {
        onLinkReceived(extracted);
        break;
      }
    }

    if (kIsWeb || !(Platform.isAndroid || Platform.isLinux || Platform.isWindows)) {
      return;
    }

    // 2. Register live push handler for warm-start intents / single-instance Linux forwarding.
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink') {
        final raw = call.arguments as String?;
        if (raw != null && raw.trim().isNotEmpty) {
          final extracted = CloudLinkParser.extractUrl(raw);
          if (extracted != null) {
            onLinkReceived(extracted);
          }
        }
      }
    });

    // 3. Query any cold-start link buffered natively before Dart attached.
    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.trim().isNotEmpty) {
        final extracted = CloudLinkParser.extractUrl(initial);
        if (extracted != null) {
          onLinkReceived(extracted);
        }
      }
    } catch (_) {
      // Safe no-op in widget tests or platforms without native deep-link channel.
    }
  }

  void dispose() {
    if (!_initialized) return;
    _initialized = false;
    if (!kIsWeb && (Platform.isAndroid || Platform.isLinux || Platform.isWindows)) {
      try {
        _channel.setMethodCallHandler(null);
      } catch (_) {}
    }
  }
}

final cloudLinkServiceProvider = Provider<CloudLinkService>((ref) {
  final service = CloudLinkService();
  ref.onDispose(service.dispose);
  return service;
});
