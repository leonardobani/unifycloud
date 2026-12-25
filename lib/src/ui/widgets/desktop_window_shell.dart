import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart' as wm;

import '../../../l10n/app_localizations.dart';
import '../../providers/settings_provider.dart';
import 'unify_cloud_logo.dart';

/// Thin abstraction over native desktop window state and actions so
/// [DesktopWindowShell] and [DesktopTitleBar] can be unit/widget tested
/// without invoking native FFI.
abstract class DesktopWindowController {
  bool get isMaximized;
  bool get isFullScreen;
  bool get isFocused;

  /// Whether to wrap drag/resize/maximize regions with native `window_manager`
  /// widgets (`true` in production, `false` in widget test fakes).
  bool get useNativeWrappers;

  /// Subscribes to window state changes and returns an unsubscribe callback.
  VoidCallback addListener(VoidCallback onChanged);

  void minimize();
  void toggleMaximize();

  /// Requests a graceful window close (respecting `TrayService.onWindowClose`).
  void close();

  void dispose();
}

class _NativeDesktopWindowController implements DesktopWindowController {
  _NativeDesktopWindowController() {
    _readState();
    try {
      _listenerId = wm.WindowManager.instance.addListener(_onWindowEvent);
    } catch (_) {
      _listenerId = null;
    }
  }

  final List<VoidCallback> _listeners = [];
  wm.ListenerId? _listenerId;
  bool _isMaximized = false;
  bool _isFullScreen = false;
  bool _isFocused = true;

  wm.Window? get _window {
    try {
      return wm.WindowManager.instance.getCurrent();
    } catch (_) {
      return null;
    }
  }

  @override
  bool get isMaximized => _isMaximized;

  @override
  bool get isFullScreen => _isFullScreen;

  @override
  bool get isFocused => _isFocused;

  @override
  bool get useNativeWrappers => true;

  void _readState() {
    final w = _window;
    if (w == null) return;
    try {
      _isMaximized = w.isMaximized;
      _isFullScreen = w.isFullScreen;
      _isFocused = w.isFocused;
    } catch (_) {}
  }

  void _onWindowEvent(wm.WindowEvent event) {
    switch (event) {
      case wm.WindowFocusedEvent():
      case wm.WindowBlurredEvent():
      case wm.WindowMaximizedEvent():
      case wm.WindowRestoredEvent():
      case wm.WindowEnteredFullScreenEvent():
      case wm.WindowExitedFullScreenEvent():
        final prevMax = _isMaximized;
        final prevFull = _isFullScreen;
        final prevFocus = _isFocused;
        _readState();
        if (prevMax != _isMaximized ||
            prevFull != _isFullScreen ||
            prevFocus != _isFocused) {
          for (final listener in List<VoidCallback>.of(_listeners)) {
            listener();
          }
        }
      default:
        break;
    }
  }

  @override
  VoidCallback addListener(VoidCallback onChanged) {
    _listeners.add(onChanged);
    return () => _listeners.remove(onChanged);
  }

  @override
  void minimize() {
    final w = _window;
    if (w == null) return;
    try {
      if (w.isMinimized) {
        w.restore();
      } else {
        w.minimize();
      }
    } catch (_) {}
  }

  @override
  void toggleMaximize() {
    final w = _window;
    if (w == null) return;
    try {
      if (w.isMaximized) {
        w.unmaximize();
      } else {
        w.maximize();
      }
    } catch (_) {}
  }

  @override
  void close() {
    final w = _window;
    if (w == null) return;
    try {
      // Request close (never destroy/exit) so TrayService.onWindowClose handles
      // minimize-to-tray and vault cleanup identically to the native OS button.
      w.close();
    } catch (_) {}
  }

  @override
  void dispose() {
    final id = _listenerId;
    _listenerId = null;
    if (id != null) {
      try {
        wm.WindowManager.instance.removeListener(id);
      } catch (_) {}
    }
    _listeners.clear();
  }
}

/// Top-level desktop window wrapper that renders a slim, theme-integrated
/// [DesktopTitleBar] and native resize handles when custom title bars are
/// active on Linux, Windows, or macOS.
///
/// Passes [child] through untouched on mobile, web, tests, or when
/// [AppSettings.useCustomTitleBar] is `false`.
class DesktopWindowShell extends ConsumerStatefulWidget {
  const DesktopWindowShell({
    super.key,
    required this.child,
    @visibleForTesting this.enabledOverride,
    @visibleForTesting this.platformOverride,
    @visibleForTesting this.controllerOverride,
  });

  static const double titleBarHeight = 36.0;

  final Widget child;
  final bool? enabledOverride;
  final TargetPlatform? platformOverride;
  final DesktopWindowController? controllerOverride;

  @override
  ConsumerState<DesktopWindowShell> createState() => _DesktopWindowShellState();
}

class _DesktopWindowShellState extends ConsumerState<DesktopWindowShell> {
  DesktopWindowController? _ownedController;
  VoidCallback? _unsubscribe;
  DesktopWindowController? _subscribedController;

  TargetPlatform get _effectivePlatform =>
      widget.platformOverride ?? defaultTargetPlatform;

  bool _isSupportedPlatform(TargetPlatform platform) {
    if (widget.enabledOverride != null) {
      return widget.enabledOverride! &&
          (platform == TargetPlatform.linux ||
              platform == TargetPlatform.windows ||
              platform == TargetPlatform.macOS);
    }
    if (kIsWeb) return false;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
    return platform == TargetPlatform.linux ||
        platform == TargetPlatform.windows ||
        platform == TargetPlatform.macOS;
  }

  void _ensureController(bool active) {
    if (!active) {
      _detachController();
      return;
    }

    final target = widget.controllerOverride ??
        (_ownedController ??= _NativeDesktopWindowController());

    if (!identical(target, _subscribedController)) {
      _unsubscribe?.call();
      _subscribedController = target;
      _unsubscribe = target.addListener(_onWindowStateChanged);
    }
  }

  void _detachController() {
    _unsubscribe?.call();
    _unsubscribe = null;
    _subscribedController = null;
    _ownedController?.dispose();
    _ownedController = null;
  }

  void _onWindowStateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant DesktopWindowShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controllerOverride != widget.controllerOverride) {
      _unsubscribe?.call();
      _unsubscribe = null;
      _subscribedController = null;
      if (widget.controllerOverride != null) {
        _ownedController?.dispose();
        _ownedController = null;
      }
    }
  }

  @override
  void dispose() {
    _detachController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final platform = _effectivePlatform;
    final useCustomTitleBar = ref.watch(
      settingsProvider.select((s) => s.useCustomTitleBar),
    );
    final isActive = _isSupportedPlatform(platform) && useCustomTitleBar;
    _ensureController(isActive);

    if (!isActive) {
      return widget.child;
    }

    final controller = _subscribedController!;
    final isFilling = controller.isMaximized || controller.isFullScreen;
    final theme = Theme.of(context);

    // Wrap in Overlay.wrap so Tooltip widgets in DesktopTitleBar have an
    // Overlay spanning the full window height (MaterialApp.router.builder sits
    // above the Navigator's Overlay).
    Widget content = Overlay.wrap(
      child: Column(
        children: [
          if (!controller.isFullScreen)
            DesktopTitleBar(
              controller: controller,
              platform: platform,
            ),
          Expanded(child: widget.child),
        ],
      ),
    );

    if (platform == TargetPlatform.linux) {
      // Avoid ClipRRect here: FlView on Linux initializes with an opaque
      // #000000 background, so rounded clips expose black corner triangles on
      // light themes. Use a crisp 1 px theme border when floating instead.
      content = DecoratedBox(
        key: const ValueKey('desktop_window_border'),
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: isFilling
              ? null
              : Border.all(
                  color: theme.dividerColor.withValues(
                    alpha: controller.isFocused ? 0.65 : 0.35,
                  ),
                  width: 1,
                ),
        ),
        child: content,
      );

      if (controller.useNativeWrappers) {
        content = wm.DragToResizeArea(
          resizeEdgeSize: 6,
          enableResizeEdges: isFilling ? const [] : null,
          child: content,
        );
      }
    } else if (platform == TargetPlatform.windows &&
        controller.useNativeWrappers) {
      content = wm.DragToResizeArea(
        resizeEdgeSize: 6,
        enableResizeEdges: isFilling
            ? const []
            : const [
                wm.ResizeEdge.topLeft,
                wm.ResizeEdge.top,
                wm.ResizeEdge.topRight,
              ],
        child: content,
      );
    }

    return content;
  }
}

/// Slim (36 px) theme-integrated desktop window title bar.
class DesktopTitleBar extends StatelessWidget {
  const DesktopTitleBar({
    super.key,
    required this.controller,
    required this.platform,
  });

  final DesktopWindowController controller;
  final TargetPlatform platform;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final isMacOS = platform == TargetPlatform.macOS;
    final isMaximized = controller.isMaximized;

    final dragContent = isMacOS
        ? const SizedBox(
            height: DesktopWindowShell.titleBarHeight,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(width: 76),
            ),
          )
        : SizedBox(
            height: DesktopWindowShell.titleBarHeight,
            child: Row(
              children: [
                const SizedBox(width: 12),
                const UnifyCloudLogo(size: 16),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n?.appTitle ?? 'UnifyCloud',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ],
            ),
          );

    final dragArea = controller.useNativeWrappers
        ? wm.DragToMoveArea(child: dragContent)
        : GestureDetector(
            behavior: HitTestBehavior.translucent,
            onDoubleTap: controller.toggleMaximize,
            child: dragContent,
          );

    Widget maximizeButton = _WindowControlButton(
      key: const ValueKey('desktop_titlebar_maximize'),
      icon: isMaximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
      iconSize: isMaximized ? 13 : 15,
      tooltip: isMaximized
          ? (l10n?.windowRestoreTooltip ?? 'Restore')
          : (l10n?.windowMaximizeTooltip ?? 'Maximize'),
      onPressed: controller.toggleMaximize,
    );

    if (platform == TargetPlatform.windows && controller.useNativeWrappers) {
      maximizeButton = wm.MaximizeButtonArea(child: maximizeButton);
    }

    return Material(
      key: const ValueKey('desktop_title_bar'),
      color: theme.scaffoldBackgroundColor,
      child: SizedBox(
        height: DesktopWindowShell.titleBarHeight,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 140),
          opacity: controller.isFocused ? 1.0 : 0.55,
          child: Row(
            children: [
              Expanded(child: dragArea),
              if (!isMacOS)
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _WindowControlButton(
                          key: const ValueKey('desktop_titlebar_minimize'),
                          icon: Icons.remove_rounded,
                          iconSize: 16,
                          tooltip: l10n?.windowMinimizeTooltip ?? 'Minimize',
                          onPressed: controller.minimize,
                        ),
                        maximizeButton,
                        _WindowControlButton(
                          key: const ValueKey('desktop_titlebar_close'),
                          icon: Icons.close_rounded,
                          iconSize: 16,
                          tooltip: l10n?.windowCloseTooltip ?? 'Close',
                          isClose: true,
                          onPressed: controller.close,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  const _WindowControlButton({
    super.key,
    required this.icon,
    required this.iconSize,
    required this.tooltip,
    required this.onPressed,
    this.isClose = false,
  });

  final IconData icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isClose;

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final Color backgroundColor;
    final Color iconColor;
    if (widget.isClose && (_isHovered || _isPressed)) {
      backgroundColor =
          _isPressed ? const Color(0xFFC62828) : const Color(0xFFE53935);
      iconColor = Colors.white;
    } else if (_isPressed) {
      backgroundColor = colorScheme.onSurface.withValues(alpha: 0.14);
      iconColor = colorScheme.onSurface;
    } else if (_isHovered) {
      backgroundColor = colorScheme.onSurface.withValues(alpha: 0.08);
      iconColor = colorScheme.onSurface;
    } else {
      backgroundColor = Colors.transparent;
      iconColor = colorScheme.onSurfaceVariant;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 500),
        child: MouseRegion(
          cursor: SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() {
            _isHovered = false;
            _isPressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _isPressed = true),
            onTapUp: (_) => setState(() => _isPressed = false),
            onTapCancel: () => setState(() => _isPressed = false),
            onTap: widget.onPressed,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              curve: Curves.easeOut,
              width: 36,
              height: 28,
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(
                child: Icon(
                  widget.icon,
                  size: widget.iconSize,
                  color: iconColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
