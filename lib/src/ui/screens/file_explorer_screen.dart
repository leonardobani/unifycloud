import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../providers/file_explorer_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/commander_action_bar.dart';
import '../widgets/file_explorer_pane_view.dart';

/// Full-featured file explorer screen with responsive adaptive layout:
/// - Supports Dual-Pane Commander Mode whenever viewport width is at least
///   [kMinDualPaneWidth] (`600px`) based on [AppSettings.dualPaneMode]
///   (`always` / Yes, `landscapeOnly` / Landscape, `off` / No) and optional
///   per-session toggle via [dualPaneOverrideProvider].
class FileExplorerScreen extends ConsumerWidget {
  const FileExplorerScreen({super.key});

  void _handleBackNavigation(WidgetRef ref, {required bool isDualPane}) {
    final primaryState = ref.read(fileExplorerProvider);
    final primaryNotifier = ref.read(fileExplorerProvider.notifier);

    if (primaryState.isSelectionMode) {
      primaryNotifier.clearSelection();
      return;
    }
    if (primaryState.isSearching) {
      primaryNotifier.setSearching(false);
      return;
    }

    if (isDualPane) {
      final secondaryState = ref.read(secondaryFileExplorerProvider);
      final secondaryNotifier = ref.read(secondaryFileExplorerProvider.notifier);
      if (secondaryState.isSelectionMode) {
        secondaryNotifier.clearSelection();
        return;
      }
      if (secondaryState.isSearching) {
        secondaryNotifier.setSearching(false);
        return;
      }
    }

    if (primaryState.currentPath.isNotEmpty ||
        (primaryState.isSharedMode &&
            primaryState.sharedBreadcrumbs.length > 1)) {
      primaryNotifier.navigateUp();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final dualPaneMode = ref.watch(
      settingsProvider.select((s) => s.dualPaneMode),
    );
    final dualPaneOverride = ref.watch(dualPaneOverrideProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final canUseDualPane = constraints.maxWidth >= kMinDualPaneWidth;
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final showDualPane = resolveDualPaneActive(
          mode: dualPaneMode,
          isLandscape: isLandscape,
          viewportWidth: constraints.maxWidth,
          sessionOverride: dualPaneOverride,
        );

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            _handleBackNavigation(ref, isDualPane: showDualPane);
          },
          child: showDualPane
              ? Scaffold(
                  body: Column(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            // Left Pane
                            Expanded(
                              child: FileExplorerPaneView(
                                provider: fileExplorerProvider,
                                oppositeProvider: secondaryFileExplorerProvider,
                                paneTitle: l10n.paneLeft,
                                isDualPane: true,
                                showDualPaneToggle: canUseDualPane,
                              ),
                            ),
                            const VerticalDivider(width: 1, thickness: 1),
                            // Right Pane
                            Expanded(
                              child: FileExplorerPaneView(
                                provider: secondaryFileExplorerProvider,
                                oppositeProvider: fileExplorerProvider,
                                paneTitle: l10n.paneRight,
                                isDualPane: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Bottom Commander Bar
                      CommanderActionBar(
                        leftProvider: fileExplorerProvider,
                        rightProvider: secondaryFileExplorerProvider,
                      ),
                    ],
                  ),
                )
              : Scaffold(
                  body: FileExplorerPaneView(
                    provider: fileExplorerProvider,
                    oppositeProvider: secondaryFileExplorerProvider,
                    showDualPaneToggle: canUseDualPane,
                  ),
                ),
        );
      },
    );
  }
}
