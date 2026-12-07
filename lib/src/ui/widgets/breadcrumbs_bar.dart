import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../providers/file_explorer_provider.dart';

/// An interactive horizontal breadcrumb bar allowing one-tap navigation to any parent directory.
class BreadcrumbsBar extends ConsumerStatefulWidget {
  const BreadcrumbsBar({
    super.key,
    this.provider,
  });

  final NotifierProvider<FileExplorerNotifier, FileExplorerState>? provider;

  @override
  ConsumerState<BreadcrumbsBar> createState() => _BreadcrumbsBarState();
}

class _BreadcrumbsBarState extends ConsumerState<BreadcrumbsBar> {
  final ScrollController _scrollController = ScrollController();
  String? _lastRemote;
  String? _lastPath;

  NotifierProvider<FileExplorerNotifier, FileExplorerState> get _provider =>
      widget.provider ?? fileExplorerProvider;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleAutoScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (
      currentRemote,
      currentPath,
      breadcrumbs,
      isSharedMode,
      sharedBaseRemote,
      sharedBreadcrumbs,
    ) = ref.watch(
      _provider.select(
        (s) => (
          s.currentRemote,
          s.currentPath,
          s.breadcrumbs,
          s.isSharedMode,
          s.sharedBaseRemote,
          s.sharedBreadcrumbs,
        ),
      ),
    );

    if (isSharedMode) {
      if (currentRemote != _lastRemote || currentPath != _lastPath) {
        _lastRemote = currentRemote;
        _lastPath = currentPath;
        _scheduleAutoScroll();
      }
      final theme = Theme.of(context);
      final colorScheme = theme.colorScheme;
      final totalSegments = 2 + sharedBreadcrumbs.length;

      return Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: theme.cardTheme.color ?? colorScheme.surface,
          border: Border(
            bottom: BorderSide(
              color: theme.dividerColor.withValues(alpha: 0.1),
            ),
          ),
        ),
        child: ListView.separated(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          itemCount: totalSegments,
          separatorBuilder: (context, index) => Icon(
            Icons.chevron_right,
            size: 18,
            color: colorScheme.outlineVariant,
          ),
          itemBuilder: (context, index) {
            final isLast = index == totalSegments - 1;
            final isHome = index == 0;
            final isSharedRoot = index == 1;
            final label = isHome
                ? l10n.home
                : isSharedRoot
                    ? l10n.sharedRemoteTitle(sharedBaseRemote ?? '')
                    : sharedBreadcrumbs[index - 2].label;

            return Center(
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () {
                  if (isHome) {
                    context.go('/');
                  } else if (!isLast) {
                    ref
                        .read(_provider.notifier)
                        .navigateSharedBreadcrumb(index - 2);
                  }
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isHome) ...[
                        Icon(
                          Icons.home_outlined,
                          size: 18,
                          color: isLast
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                      ] else if (isSharedRoot) ...[
                        Icon(
                          Icons.people_outline,
                          size: 16,
                          color: isLast
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              isLast ? FontWeight.w600 : FontWeight.normal,
                          color: isLast
                              ? colorScheme.primary
                              : colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    if (breadcrumbs.isEmpty) {
      return const SizedBox.shrink();
    }

    if (currentRemote != _lastRemote || currentPath != _lastPath) {
      _lastRemote = currentRemote;
      _lastPath = currentPath;
      _scheduleAutoScroll();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: theme.dividerColor.withValues(alpha: 0.1),
          ),
        ),
      ),
      child: ListView.separated(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        itemCount: breadcrumbs.length,
        separatorBuilder: (context, index) => Icon(
          Icons.chevron_right,
          size: 18,
          color: colorScheme.outlineVariant,
        ),
        itemBuilder: (context, index) {
          final item = breadcrumbs[index];
          final isLast = index == breadcrumbs.length - 1;

          return Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () {
                if (item.isRoot) {
                  context.go('/');
                } else if (!isLast) {
                  ref.read(_provider.notifier).navigateTo(item.path);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.isRoot) ...[
                      Icon(
                        Icons.home_outlined,
                        size: 18,
                        color: isLast
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isLast ? FontWeight.w600 : FontWeight.normal,
                        color: isLast
                            ? colorScheme.primary
                            : colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
