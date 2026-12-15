import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../models/settings_models.dart';
import '../../providers/app_lock_provider.dart';
import '../../providers/file_explorer_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/quick_guide_service.dart';
import '../widgets/quick_guide_dialog.dart';
import '../widgets/transfer_panel.dart';
import '../widgets/unify_cloud_logo.dart';
import 'add_cloud_screen.dart';

/// Root scaffold providing an adaptive responsive layout:
/// - Desktop (> 768px): Unified collapsible side rail with quick shortcuts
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

class _MainScaffoldState extends ConsumerState<MainScaffold>
    with SingleTickerProviderStateMixin {
  static const double _collapsedRailWidth = 80.0;
  static const double _extendedRailWidth = 256.0;
  static const double _horizontalPadding = 12.0;
  static const double _iconSlotWidth =
      _collapsedRailWidth - (_horizontalPadding * 2); // 56.0

  bool? _isRailExtendedOverride;
  late final AnimationController _railController;
  late final Animation<double> _railAnimation;
  bool _hasInitializedRailState = false;
  bool _quickGuideScheduled = false;

  void _scheduleFirstLaunchQuickGuide() {
    if (_quickGuideScheduled) return;
    _quickGuideScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _quickGuideScheduled = false;
      if (!mounted) return;
      if (ref.read(appLockProvider).isLocked) return;
      if (!ref.read(quickGuidePendingProvider.notifier).consume()) return;

      final action = await QuickGuideDialog.show(
        context,
        showConnectCloudAction: true,
      );
      unawaited(
        QuickGuideService.markSeen(ref.read(settingsStorageProvider)),
      );
      if (action == QuickGuideAction.connectCloud && mounted) {
        await Navigator.of(context, rootNavigator: true).push<void>(
          MaterialPageRoute(builder: (_) => const AddCloudScreen()),
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _railController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _railAnimation = CurvedAnimation(
      parent: _railController,
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _railController.dispose();
    super.dispose();
  }

  void _syncRailAnimation(bool isExtended) {
    final target = isExtended ? 1.0 : 0.0;
    if (!_hasInitializedRailState) {
      _hasInitializedRailState = true;
      _railController.value = target;
      return;
    }
    if ((_railController.value - target).abs() > 0.001 &&
        (_railController.status !=
            (isExtended
                ? AnimationStatus.forward
                : AnimationStatus.reverse))) {
      if (isExtended) {
        _railController.forward();
      } else {
        _railController.reverse();
      }
    }
  }

  void _onDestinationSelected(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  Widget _buildSidebarItem({
    required BuildContext context,
    required double animationValue,
    required IconData icon,
    required String label,
    String? tooltip,
    bool isActive = false,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final railTheme = theme.navigationRailTheme;
    final activeBg = railTheme.indicatorColor ?? cs.secondaryContainer;
    final activeFg =
        railTheme.selectedIconTheme?.color ?? cs.onSecondaryContainer;
    final inactiveIconFg =
        railTheme.unselectedIconTheme?.color ?? cs.onSurfaceVariant;
    final textOpacity = ((animationValue - 0.25) / 0.75).clamp(0.0, 1.0);

    return Tooltip(
      message: tooltip ?? label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            height: 44,
            decoration: BoxDecoration(
              color: isActive ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: _iconSlotWidth,
                  height: 44,
                  child: Center(
                    child: Icon(
                      icon,
                      size: 22,
                      color: isActive ? activeFg : inactiveIconFg,
                    ),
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
                                fontSize: 13.5,
                                fontWeight: isActive
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isActive ? activeFg : cs.onSurface,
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

  Widget _buildDesktopSidebar({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool isExtended,
    required bool isDualPane,
    required bool canUseDualPane,
    required Set<SidebarShortcut> sidebarShortcuts,
  }) {
    _syncRailAnimation(isExtended);
    final theme = Theme.of(context);
    final sidebarBg =
        theme.navigationRailTheme.backgroundColor ?? theme.colorScheme.surface;
    final currentIndex = widget.navigationShell.currentIndex;

    return AnimatedBuilder(
      key: const ValueKey('desktop_sidebar'),
      animation: _railAnimation,
      builder: (context, _) {
        final t = _railAnimation.value;
        final width =
            _collapsedRailWidth + (_extendedRailWidth - _collapsedRailWidth) * t;

        return Material(
          color: sidebarBg,
          child: SizedBox(
            width: width,
            child: CustomScrollView(
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: _horizontalPadding,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20.0),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: SizedBox(
                              width: _iconSlotWidth,
                              child: Center(child: UnifyCloudLogo(size: 32)),
                            ),
                          ),
                        ),
                        _buildSidebarItem(
                          context: context,
                          animationValue: t,
                          icon: currentIndex == 0
                              ? Icons.home
                              : Icons.home_outlined,
                          label: l10n.home,
                          isActive: currentIndex == 0,
                          onTap: () => _onDestinationSelected(0),
                        ),
                        const SizedBox(height: 4),
                        _buildSidebarItem(
                          context: context,
                          animationValue: t,
                          icon: currentIndex == 1
                              ? Icons.folder
                              : Icons.folder_outlined,
                          label: l10n.explorer,
                          isActive: currentIndex == 1,
                          onTap: () => _onDestinationSelected(1),
                        ),
                        const SizedBox(height: 4),
                        _buildSidebarItem(
                          context: context,
                          animationValue: t,
                          icon: currentIndex == 2
                              ? Icons.sync
                              : Icons.sync_outlined,
                          label: l10n.sync,
                          isActive: currentIndex == 2,
                          onTap: () => _onDestinationSelected(2),
                        ),
                        if (sidebarShortcuts.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4.0,
                              vertical: 10.0,
                            ),
                            child: Divider(height: 1),
                          ),
                          ..._buildEnabledSidebarShortcuts(
                            context: context,
                            l10n: l10n,
                            animationValue: t,
                            isDualPane: isDualPane,
                            canUseDualPane: canUseDualPane,
                            sidebarShortcuts: sidebarShortcuts,
                          ),
                        ],
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.only(
                            top: 8.0,
                            bottom: 12.0,
                          ),
                          child: _buildSidebarItem(
                            context: context,
                            animationValue: t,
                            icon: isExtended
                                ? Icons.chevron_left_rounded
                                : Icons.chevron_right_rounded,
                            label: isExtended
                                ? l10n.collapseSidebar
                                : l10n.expandSidebar,
                            onTap: () {
                              setState(() {
                                _isRailExtendedOverride = !isExtended;
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildEnabledSidebarShortcuts({
    required BuildContext context,
    required AppLocalizations l10n,
    required double animationValue,
    required bool isDualPane,
    required bool canUseDualPane,
    required Set<SidebarShortcut> sidebarShortcuts,
  }) {
    final items = <Widget>[];

    void addItem(Widget item) {
      if (items.isNotEmpty) {
        items.add(const SizedBox(height: 4));
      }
      items.add(item);
    }

    if (sidebarShortcuts.contains(SidebarShortcut.globalSearch)) {
      addItem(
        _buildSidebarItem(
          context: context,
          animationValue: animationValue,
          icon: Icons.search_rounded,
          label: l10n.globalSearch,
          onTap: () {
            ref.read(searchProvider.notifier).requestOpenGlobalSearch();
            context.go('/explorer');
          },
        ),
      );
    }

    if (sidebarShortcuts.contains(SidebarShortcut.addCloud)) {
      addItem(
        _buildSidebarItem(
          context: context,
          animationValue: animationValue,
          icon: Icons.add_circle_outline_rounded,
          label: l10n.addCloud,
          onTap: () {
            Navigator.of(context, rootNavigator: true).push<void>(
              MaterialPageRoute(
                builder: (_) => const AddCloudScreen(),
              ),
            );
          },
        ),
      );
    }

    if (canUseDualPane &&
        sidebarShortcuts.contains(SidebarShortcut.dualPaneMode)) {
      addItem(
        _buildSidebarItem(
          context: context,
          animationValue: animationValue,
          icon: isDualPane ? Icons.splitscreen : Icons.view_sidebar_outlined,
          label: l10n.dualPaneMode,
          tooltip: isDualPane
              ? l10n.disableDualPaneTooltip
              : l10n.enableDualPaneTooltip,
          isActive: isDualPane,
          onTap: () {
            ref
                .read(dualPaneActiveProvider.notifier)
                .toggle(currentEffective: isDualPane);
          },
        ),
      );
    }

    if (sidebarShortcuts.contains(SidebarShortcut.settings)) {
      addItem(
        _buildSidebarItem(
          context: context,
          animationValue: animationValue,
          icon: Icons.settings_outlined,
          label: l10n.settingsTitle,
          onTap: () => context.push('/settings'),
        ),
      );
    }

    return items;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final quickGuidePending = ref.watch(quickGuidePendingProvider);
    final isLocked = ref.watch(appLockProvider.select((s) => s.isLocked));
    if (quickGuidePending && !isLocked) {
      _scheduleFirstLaunchQuickGuide();
    }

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
            final railWidth =
                isExtended ? _extendedRailWidth : _collapsedRailWidth;
            final explorerWidth = constraints.maxWidth - railWidth - 1;
            final canUseDualPane = explorerWidth >= kMinDualPaneWidth;
            final isLandscape = explorerWidth > constraints.maxHeight;
            final dualPaneMode = ref.watch(
              settingsProvider.select((s) => s.dualPaneMode),
            );
            final dualPaneOverride = ref.watch(dualPaneOverrideProvider);
            final isDualPane = resolveDualPaneActive(
              mode: dualPaneMode,
              isLandscape: isLandscape,
              viewportWidth: explorerWidth,
              sessionOverride: dualPaneOverride,
            );
            final sidebarShortcuts = ref.watch(
              settingsProvider.select((s) => s.sidebarShortcuts),
            );

            return Scaffold(
              body: Row(
                children: [
                  _buildDesktopSidebar(
                    context: context,
                    l10n: l10n,
                    isExtended: isExtended,
                    isDualPane: isDualPane,
                    canUseDualPane: canUseDualPane,
                    sidebarShortcuts: sidebarShortcuts,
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
