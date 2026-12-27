// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:tray_manager/tray_manager.dart';

import 'tray_service.dart';

/// Non-sensitive localized idle strings persisted by the Linux tray supervisor
/// so the tray menu remains localized while `unifycloud-ui` is hibernated.
@immutable
class SupervisorIdleLabels {
  const SupervisorIdleLabels({
    required this.tooltip,
    required this.showLabel,
    required this.hideLabel,
    required this.statusIdleLine,
    required this.quitLabel,
  });

  final String tooltip;
  final String showLabel;
  final String hideLabel;
  final String statusIdleLine;
  final String quitLabel;

  Map<String, String> toJson() => <String, String>{
        'tooltip': tooltip,
        'show_label': showLabel,
        'hide_label': hideLabel,
        'status_idle_line': statusIdleLine,
        'quit_label': quitLabel,
      };
}

/// Abstract IPC client between `unifycloud-ui` and the lightweight native
/// Linux tray supervisor (`unifycloud`).
abstract class LinuxTraySupervisorClient {
  Future<void> connect({
    required VoidCallback onShow,
    required VoidCallback onHide,
    required void Function(String url) onOpenUrl,
    required VoidCallback onQuit,
  });

  Future<void> sendState({
    required String tooltip,
    required List<TrayMenuEntry> menu,
    required bool windowVisible,
    required bool minimizeToTray,
    required SupervisorIdleLabels idleLabels,
    DateTime? nextSyncDueAt,
  });

  Future<void> sendHibernateReady();
  Future<void> sendQuitAll();
  Future<void> dispose();
}

/// Environment variable carrying the per-session random auth token for
/// loopback TCP supervisor IPC (Windows and macOS).
const String kIpcTokenEnvVar = 'UNIFYCLOUD_IPC_TOKEN';

/// Shared NDJSON line writer/reader mixin helpers for socket-based clients.
abstract class _NdjsonSocketTraySupervisorClient
    implements LinuxTraySupervisorClient {
  Socket? _socket;
  StreamSubscription<String>? _lineSub;
  bool _disposed = false;

  VoidCallback? _onShow;
  VoidCallback? _onHide;
  void Function(String url)? _onOpenUrl;
  VoidCallback? _onQuit;

  Future<Socket> openSocket();
  Future<void> onConnected(Socket socket) async {}

  @override
  Future<void> connect({
    required VoidCallback onShow,
    required VoidCallback onHide,
    required void Function(String url) onOpenUrl,
    required VoidCallback onQuit,
  }) async {
    _onShow = onShow;
    _onHide = onHide;
    _onOpenUrl = onOpenUrl;
    _onQuit = onQuit;
    if (_disposed) return;

    final socket = await openSocket();
    _socket = socket;
    await onConnected(socket);
    _lineSub = utf8.decoder
        .bind(socket)
        .transform(const LineSplitter())
        .listen(
          _handleLine,
          onError: (Object e) {
            debugPrint('[TrayIPC] Socket read error: $e');
          },
          onDone: () {
            _socket = null;
          },
          cancelOnError: false,
        );
  }

  void _handleLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map<String, dynamic>) return;
      switch (decoded['type']) {
        case 'show':
          _onShow?.call();
        case 'hide':
          _onHide?.call();
        case 'open_url':
          final url = decoded['url'];
          if (url is String && url.isNotEmpty) {
            _onOpenUrl?.call(url);
          } else {
            _onShow?.call();
          }
        case 'quit':
          _onQuit?.call();
      }
    } catch (e) {
      debugPrint('[TrayIPC] Failed to parse supervisor message: $e');
    }
  }

  Future<void> _sendJson(Map<String, Object?> payload, {bool flush = false}) async {
    final socket = _socket;
    if (socket == null || _disposed) return;
    try {
      socket.write('${jsonEncode(payload)}\n');
      if (flush) {
        await socket.flush().timeout(const Duration(milliseconds: 500));
      }
    } catch (e) {
      debugPrint('[TrayIPC] Socket write error: $e');
    }
  }

  @override
  Future<void> sendState({
    required String tooltip,
    required List<TrayMenuEntry> menu,
    required bool windowVisible,
    required bool minimizeToTray,
    required SupervisorIdleLabels idleLabels,
    DateTime? nextSyncDueAt,
  }) async {
    await _sendJson(<String, Object?>{
      'type': 'state',
      'tooltip': tooltip,
      'window_visible': windowVisible,
      'minimize_to_tray': minimizeToTray,
      'next_sync_due_ms': nextSyncDueAt?.toUtc().millisecondsSinceEpoch ?? 0,
      'idle_labels': idleLabels.toJson(),
      'menu': menu
          .map(
            (e) => <String, Object?>{
              'key': e.key,
              'label': e.label,
              'disabled': e.disabled,
              'separator': e.isSeparator,
            },
          )
          .toList(growable: false),
    });
  }

  Future<void> _sendTerminal(String type) async {
    final socket = _socket;
    if (socket == null || _disposed) return;
    try {
      socket.write('${jsonEncode(<String, String>{'type': type})}\n');
      await socket.flush().timeout(const Duration(milliseconds: 500));
      await socket.close().timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    await _lineSub?.cancel();
    _lineSub = null;
    _socket = null;
  }

  @override
  Future<void> sendHibernateReady() => _sendTerminal('hibernate_ready');

  @override
  Future<void> sendQuitAll() => _sendTerminal('quit_all');

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _lineSub?.cancel();
    _lineSub = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      try {
        await socket.close().timeout(const Duration(milliseconds: 250));
      } catch (_) {}
    }
    _onShow = null;
    _onHide = null;
    _onOpenUrl = null;
    _onQuit = null;
  }
}

/// Concrete NDJSON Unix-domain-socket client for [LinuxTraySupervisorClient].
class UnixSocketTraySupervisorClient extends _NdjsonSocketTraySupervisorClient {
  UnixSocketTraySupervisorClient(this.socketPath);

  final String socketPath;

  @override
  Future<Socket> openSocket() => Socket.connect(
        InternetAddress(socketPath, type: InternetAddressType.unix),
        0,
      );
}

/// Concrete authenticated loopback TCP NDJSON client used by Windows and macOS
/// tray supervisors (and supported on Linux as well).
class TcpTraySupervisorClient extends _NdjsonSocketTraySupervisorClient {
  TcpTraySupervisorClient({
    required this.port,
    required this.authToken,
    InternetAddress? host,
  }) : host = host ?? InternetAddress.loopbackIPv4;

  final int port;
  final String authToken;
  final InternetAddress host;

  @override
  Future<Socket> openSocket() async {
    final socket = await Socket.connect(host, port);
    socket.setOption(SocketOption.tcpNoDelay, true);
    return socket;
  }

  @override
  Future<void> onConnected(Socket socket) async {
    socket.write(
      '${jsonEncode(<String, String>{'type': 'auth', 'token': authToken})}\n',
    );
    await socket.flush().timeout(const Duration(milliseconds: 500));
  }
}

/// Parses `--ipc-socket <path>` or `--ipc-socket=<path>` from CLI args.
String? parseIpcSocketArg(List<String> args) {
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--ipc-socket' && i + 1 < args.length) {
      final value = args[i + 1].trim();
      return value.isEmpty ? null : value;
    }
    if (arg.startsWith('--ipc-socket=')) {
      final value = arg.substring('--ipc-socket='.length).trim();
      return value.isEmpty ? null : value;
    }
  }
  return null;
}

/// Parses `--ipc-port <port>` or `--ipc-port=<port>` from CLI args.
int? parseIpcPortArg(List<String> args) {
  String? raw;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--ipc-port' && i + 1 < args.length) {
      raw = args[i + 1].trim();
      break;
    }
    if (arg.startsWith('--ipc-port=')) {
      raw = arg.substring('--ipc-port='.length).trim();
      break;
    }
  }
  if (raw == null || raw.isEmpty) return null;
  final parsed = int.tryParse(raw);
  if (parsed == null || parsed < 1 || parsed > 65535) return null;
  return parsed;
}

/// Selects the appropriate IPC supervisor client from CLI flags and environment.
///
/// Returns `null` when running standalone (or in debug hot-reload sessions).
LinuxTraySupervisorClient? createTraySupervisorClient({
  required List<String> args,
  Map<String, String>? environment,
}) {
  final env = environment ?? Platform.environment;
  final socketPath = parseIpcSocketArg(args);
  if (socketPath != null && (Platform.isLinux || Platform.isMacOS)) {
    return UnixSocketTraySupervisorClient(socketPath);
  }
  final port = parseIpcPortArg(args);
  final token = env[kIpcTokenEnvVar]?.trim() ?? '';
  if (port != null && token.isNotEmpty) {
    return TcpTraySupervisorClient(port: port, authToken: token);
  }
  return null;
}

/// No-op [TrayBackend] placeholder used when the native Linux tray supervisor
/// owns the D-Bus StatusNotifierItem instead of `tray_manager`.
class SupervisorTrayBackend implements TrayBackend {
  @override
  Future<void> initialize({
    required String identifier,
    required String iconAssetPath,
    required bool isIconTemplate,
    required String tooltip,
    required ContextMenuTrigger menuTrigger,
    required List<TrayMenuEntry> initialMenu,
    required void Function(TrayEventKind event) onTrayEvent,
    required void Function(String menuItemKey) onMenuItemClick,
  }) async {}

  @override
  Future<void> setTooltip(String tooltip) async {}

  @override
  Future<void> setMenu(List<TrayMenuEntry> entries) async {}

  @override
  Future<void> openContextMenu() async {}

  @override
  Future<void> dispose() async {}
}
