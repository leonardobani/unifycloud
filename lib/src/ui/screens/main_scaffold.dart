import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../providers/file_explorer_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/transfer_panel.dart';
import '../widgets/unify_cloud_logo.dart';
import 'add_cloud_screen.dart';

/// Root scaffold providing an adaptive responsive layout:
/// - Desktop (> 768px): NavigationRail (side rail) with quick shortcuts
/// - Mobile (<= 768px): NavigationBar (bottom bar)
class MainScaffold extends ConsumerStatefulWidget {
  const MainScaffold({
    super.key,
    required this.navigationShell,
  });
  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends ConsumerState<MainScaffold> {
  bool? _isRailExtendedOverride;

  void _onDestinationSelected(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  Widget _buildSidebarShortcut({
    required BuildContext context,
    required bool isExtended,
    required IconData icon,
    required String label,
    String? tooltip,
    bool isActive = false,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    final fgColor = isActive ? cs.onSecondaryContainer : cs.onSurfaceVariant;

    if (!isExtended) {
      return IconButton(
        visualDensity: VisualDensity.compact,
        style: isActive
            ? IconButton.styleFrom(
                backgroundColor: cs.secondaryContainer,
                foregroundColor: cs.onSecondaryContainer,
              )
            : null,
        icon: Icon(icon, size: 20, color: isActive ? null : fgColor),
        tooltip: tooltip ?? label,
        onPressed: onTap,
      );
    }

    return Tooltip(
      message: tooltip ?? label,
      child: Material(
        color: isActive ? cs.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 20, color: fgColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                      color: isActive ? cs.onSecondaryContainer : cs.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (widget.navigationShell.currentIndex == 2) {
          // Pressing Back on Sync navigates back to Home instead of exiting.
          widget.navigationShell.goBranch(0);
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth > 768;

          if (isDesktop) {
            final isExtended =
                _isRailExtendedOverride ?? (constraints.maxWidth > 1000);
            final isDualPane = ref.watch(dualPaneActiveProvider);
            final showSidebarShortcuts = ref.watch(
              settingsProvider.select((s) => s.showSidebarShortcuts),
            );

            return Scaffold(
              body: Row(
                children: [
                  NavigationRail(
                    selectedIndex: widget.navigationShell.currentIndex,
                    onDestinationSelected: _onDestinationSelected,
                    extended: isExtended,
                    leading: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20.0),
                      child: UnifyCloudLogo(size: 32),
                    ),
                    trailing: Expanded(
                      child: LayoutBuilder(
                        builder: (context, railConstraints) {
                          return SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: railConstraints.maxHeight,
                              ),
                              child: IntrinsicHeight(
                                child: SizedBox(
                                  width: isExtended ? 224 : 56,
                                  child: Column(
                                    crossAxisAlignment: isExtended
                                        ? CrossAxisAlignment.stretch
                                        : CrossAxisAlignment.center,
                                    children: [
                                      if (showSidebarShortcuts) ...[
                                        const Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 8.0,
                                            vertical: 8.0,
                                          ),
                                          child: Divider(height: 1),
                                        ),
                                        _buildSidebarShortcut(
                                          context: context,
                                          isExtended: isExtended,
                                          icon: Icons.search_rounded,
                                          label: l10n.globalSearch,
                                          onTap: () {
                                            ref
                                                .read(searchProvider.notifier)
                                                .requestOpenGlobalSearch();
                                            context.go('/explorer');
                                          },
                                        ),
                                        const SizedBox(height: 4),
                                        _buildSidebarShortcut(
                                          context: context,
                                          isExtended: isExtended,
                                          icon: Icons.add_circle_outline_rounded,
                                          label: l10n.addCloud,
                                          onTap: () {
                                            Navigator.of(
                                              context,
                                              rootNavigator: true,
                                            ).push<void>(
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    const AddCloudScreen(),
                                              ),
                                            );
                                          },
                                        ),
                                        const SizedBox(height: 4),
                                        _buildSidebarShortcut(
                                          context: context,
                                          isExtended: isExtended,
                                          icon: isDualPane
                                              ? Icons.splitscreen
                                              : Icons.view_sidebar_outlined,
                                          label: l10n.dualPaneMode,
                                          tooltip: isDualPane
                                              ? l10n.disableDualPaneTooltip
                                              : l10n.enableDualPaneTooltip,
                                          isActive: isDualPane,
                                          onTap: () {
                                            ref
                                                .read(
                                                  dualPaneActiveProvider
                                                      .notifier,
                                                )
                                                .toggle();
                                          },
                                        ),
                                        const SizedBox(height: 4),
                                        _buildSidebarShortcut(
                                          context: context,
                                          isExtended: isExtended,
                                          icon: Icons.settings_outlined,
                                          label: l10n.settingsTitle,
                                          onTap: () =>
                                              context.push('/settings'),
                                        ),
                                      ],
                                      const Spacer(),
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          top: 8.0,
                                          bottom: 12.0,
                                        ),
                                        child: _buildSidebarShortcut(
                                          context: context,
                                          isExtended: isExtended,
                                          icon: isExtended
                                              ? Icons.chevron_left_rounded
                                              : Icons.chevron_right_rounded,
                                          label: isExtended
                                              ? l10n.collapseSidebar
                                              : l10n.expandSidebar,
                                          onTap: () {
                                            setState(() {
                                              _isRailExtendedOverride =
                                                  !isExtended;
                                            });
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    destinations: [
                      NavigationRailDestination(
                        icon: const Icon(Icons.home_outlined),
                        selectedIcon: const Icon(Icons.home),
                        label: Text(l10n.home),
                      ),
                      NavigationRailDestination(
                        icon: const Icon(Icons.folder_outlined),
                        selectedIcon: const Icon(Icons.folder),
                        label: Text(l10n.explorer),
                      ),
                      NavigationRailDestination(
                        icon: const Icon(Icons.sync_outlined),
                        selectedIcon: const Icon(Icons.sync),
                        label: Text(l10n.sync),
                      ),
                    ],
                  ),
                  const VerticalDivider(thickness: 1, width: 1),
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(child: widget.navigationShell),
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: TransferFloatingBar(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          // Mobile Layout
          return Scaffold(
            body: Stack(
              children: [
                Positioned.fill(child: widget.navigationShell),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: TransferFloatingBar(),
                ),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: widget.navigationShell.currentIndex,
              onDestinationSelected: _onDestinationSelected,
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: const Icon(Icons.home),
                  label: l10n.home,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.folder_outlined),
                  selectedIcon: const Icon(Icons.folder),
                  label: l10n.explorer,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.sync_outlined),
                  selectedIcon: const Icon(Icons.sync),
                  label: l10n.sync,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
