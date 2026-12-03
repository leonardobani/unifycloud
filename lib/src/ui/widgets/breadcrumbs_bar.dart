import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
    final (currentRemote, currentPath, breadcrumbs) = ref.watch(
      _provider.select((s) => (s.currentRemote, s.currentPath, s.breadcrumbs)),
    );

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
