import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/app_lock_provider.dart';
import '../../router/app_router.dart';
import '../../services/cloud_link_service.dart';
import 'app_lock_screen.dart';
import 'open_cloud_link_dialog.dart';

/// Top-level gate widget that intercepts the app rendering when [AppLockState.isLocked] is true.
///
/// Ensures no route, screen, or deep link can be accessed while UnifyCloud is locked,
/// and automatically dispatches queued OS deep links once the user unlocks.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> {
  bool _dispatchScheduled = false;

  void _schedulePendingLinkDispatch() {
    if (_dispatchScheduled) return;
    _dispatchScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _dispatchScheduled = false;
      if (!mounted) return;
      if (ref.read(appLockProvider).isLocked) return;

      final pending = ref.read(pendingCloudLinkProvider);
      if (pending == null) return;

      final navCtx = rootNavigatorKey.currentContext ??
          (Navigator.maybeOf(context) != null ? context : null);
      if (navCtx == null || !navCtx.mounted) return;

      final url = ref.read(pendingCloudLinkProvider.notifier).take();
      if (url == null) return;

      unawaited(
        OpenCloudLinkDialog.show(
          navCtx,
          ref,
          initialUrl: url,
          autoResolve: true,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final isLocked = ref.watch(appLockProvider.select((s) => s.isLocked));
    final pendingLink = ref.watch(pendingCloudLinkProvider);

    if (isLocked) {
      return const AppLockScreen();
    }

    if (pendingLink != null) {
      _schedulePendingLinkDispatch();
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) =>
          ref.read(appLockProvider.notifier).recordActivity(),
      onPointerSignal: (_) =>
          ref.read(appLockProvider.notifier).recordActivity(),
      child: widget.child,
    );
  }
}
