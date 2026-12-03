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

  static const double _collapsedContentWidth = 56.0;
  static const double _extendedContentWidth = 232.0;

  Widget _buildSidebarShortcut({
    required BuildContext context,
    required double animationValue,
    required IconData icon,
    required String label,
    String? tooltip,
    bool isActive = false,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    final fgColor = isActive ? cs.onSecondaryContainer : cs.onSurfaceVariant;
    final textOpacity = ((animationValue - 0.25) / 0.75).clamp(0.0, 1.0);

    return Tooltip(
      message: tooltip ?? label,
      child: Material(
        color: isActive ? cs.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            height: 40,
            child: Row(
              children: [
                SizedBox(
                  width: _collapsedContentWidth,
                  height: 40,
                  child: Center(
                    child: Icon(icon, size: 20, color: fgColor),
                  ),
                ),
                if (animationValue > 0.01)
                  Expanded(
                    child: ClipRect(
                      child: Opacity(
                        opacity: textOpacity,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(end: 12),
                            child: Text(
                              label,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.clip,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isActive
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isActive
                                    ? cs.onSecondaryContainer
                                    : cs.onSurface,
                              ),
                            ),
                          ),
                        ),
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
                    leading: Builder(
                      builder: (railContext) {
                        final animation =
                            NavigationRail.extendedAnimation(railContext);
                        return AnimatedBuilder(
                          animation: animation,
                          builder: (context, child) {
                            final width = _collapsedContentWidth +
                                (_extendedContentWidth -
                                        _collapsedContentWidth) *
                                    animation.value;
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 20.0),
                              child: SizedBox(
                                width: width,
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: SizedBox(
                                    width: _collapsedContentWidth,
                                    child: child,
                                  ),
                                ),
                              ),
                            );
                          },
                          child: const Center(child: UnifyCloudLogo(size: 32)),
                        );
                      },
                    ),
                    trailing: Expanded(
                      child: Builder(
                        builder: (railContext) {
                          final animation =
                              NavigationRail.extendedAnimation(railContext);
                          return AnimatedBuilder(
                            animation: animation,
                            builder: (context, _) {
                              final t = animation.value;
                              final width = _collapsedContentWidth +
                                  (_extendedContentWidth -
                                          _collapsedContentWidth) *
                                      t;
                              return LayoutBuilder(
                                builder: (context, railConstraints) {
                                  return SingleChildScrollView(
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: railConstraints.maxHeight,
                                      ),
                                      child: IntrinsicHeight(
                                        child: SizedBox(
                                          width: width,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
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
                                                  animationValue: t,
                                                  icon: Icons.search_rounded,
                                                  label: l10n.globalSearch,
                                                  onTap: () {
                                                    ref
                                                        .read(
                                                          searchProvider
                                                              .notifier,
                                                        )
                                                        .requestOpenGlobalSearch();
                                                    context.go('/explorer');
                                                  },
                                                ),
                                                const SizedBox(height: 4),
                                                _buildSidebarShortcut(
                                                  context: context,
                                                  animationValue: t,
                                                  icon: Icons
                                                      .add_circle_outline_rounded,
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
                                                  animationValue: t,
                                                  icon: isDualPane
                                                      ? Icons.splitscreen
                                                      : Icons
                                                          .view_sidebar_outlined,
                                                  label: l10n.dualPaneMode,
                                                  tooltip: isDualPane
                                                      ? l10n
                                                          .disableDualPaneTooltip
                                                      : l10n
                                                          .enableDualPaneTooltip,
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
                                                  animationValue: t,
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
                                                  animationValue: t,
                                                  icon: isExtended
                                                      ? Icons
                                                          .chevron_left_rounded
                                                      : Icons
                                                          .chevron_right_rounded,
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
                              );
                            },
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
