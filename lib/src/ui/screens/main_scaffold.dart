import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../widgets/transfer_panel.dart';
import '../widgets/unify_cloud_logo.dart';

/// Root scaffold providing an adaptive responsive layout:
/// - Desktop (> 768px): NavigationRail (side rail)
/// - Mobile (<= 768px): NavigationBar (bottom bar)
class MainScaffold extends StatelessWidget {

  const MainScaffold({
    super.key,
    required this.navigationShell,
  });
  final StatefulNavigationShell navigationShell;

  void _onDestinationSelected(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (navigationShell.currentIndex == 2) {
          // Pressing Back on Sync navigates back to Home instead of exiting.
          navigationShell.goBranch(0);
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth > 768;

          if (isDesktop) {
            return Scaffold(
              body: Row(
                children: [
                  NavigationRail(
                    selectedIndex: navigationShell.currentIndex,
                    onDestinationSelected: _onDestinationSelected,
                    extended: constraints.maxWidth > 1000,
                    leading: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20.0),
                      child: UnifyCloudLogo(size: 32),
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
                        Positioned.fill(child: navigationShell),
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
                Positioned.fill(child: navigationShell),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: TransferFloatingBar(),
                ),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: navigationShell.currentIndex,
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
