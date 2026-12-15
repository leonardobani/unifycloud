import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/drive_section.dart';
import '../../providers/file_explorer_provider.dart';
import 'drive_section_switcher.dart';

/// An interactive horizontal breadcrumb bar allowing one-tap navigation to any
/// parent directory, optionally hosting an inline [DriveSectionSwitcher] on
/// desktop and Dual-Pane Commander layouts.
class BreadcrumbsBar extends ConsumerStatefulWidget {
  const BreadcrumbsBar({
    super.key,
    this.provider,
    this.availableSections = const [],
    this.showInlineSectionSwitcher = false,
    this.inlineDensity = DriveSectionInlineDensity.full,
  });

  final NotifierProvider<FileExplorerNotifier, FileExplorerState>? provider;
  final List<DriveSection> availableSections;
  final bool showInlineSectionSwitcher;
  final DriveSectionInlineDensity inlineDensity;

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

  Widget _wrapWithBar({
    required BuildContext context,
    required DriveSection activeSection,
    required Widget trail,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final showInline =
        widget.showInlineSectionSwitcher && widget.availableSections.length > 1;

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
      child: Row(
        children: [
          if (showInline) ...[
            DriveSectionSwitcher(
              sections: widget.availableSections,
              activeSection: activeSection,
              style: DriveSectionSwitcherStyle.inline,
              inlineDensity: widget.inlineDensity,
              onSelected: (section) {
                unawaited(
                  ref.read(_provider.notifier).switchSection(section),
                );
              },
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 20,
              child: VerticalDivider(
                width: 1,
                thickness: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(child: trail),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (
      currentRemote,
      currentPath,
      breadcrumbs,
      isSharedMode,
      isTrashMode,
      activeSection,
      sharedBreadcrumbs,
    ) = ref.watch(
      _provider.select(
        (s) => (
          s.currentRemote,
          s.currentPath,
          s.breadcrumbs,
          s.isSharedMode,
          s.isTrashMode,
          s.activeSection,
          s.sharedBreadcrumbs,
        ),
      ),
    );

    final colorScheme = Theme.of(context).colorScheme;

    if (isTrashMode) {
      if (currentRemote != _lastRemote || currentPath != _lastPath) {
        _lastRemote = currentRemote;
        _lastPath = currentPath;
        _scheduleAutoScroll();
      }
      return _wrapWithBar(
        context: context,
        activeSection: activeSection,
        trail: ListView.separated(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          itemCount: 2,
          separatorBuilder: (context, index) => Icon(
            Icons.chevron_right,
            size: 18,
            color: colorScheme.outlineVariant,
          ),
          itemBuilder: (context, index) {
            final isHome = index == 0;
            final isLast = index == 1;
            return Center(
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: isHome ? () => context.go('/') : null,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isHome
                            ? Icons.home_outlined
                            : Icons.delete_outline_rounded,
                        size: isHome ? 18 : 16,
                        color: isLast
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isHome ? l10n.home : l10n.driveSectionTrash,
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

    if (isSharedMode) {
      if (currentRemote != _lastRemote || currentPath != _lastPath) {
        _lastRemote = currentRemote;
        _lastPath = currentPath;
        _scheduleAutoScroll();
      }
      final totalSegments = 2 + sharedBreadcrumbs.length;

      return _wrapWithBar(
        context: context,
        activeSection: activeSection,
        trail: ListView.separated(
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
                    ? l10n.driveSectionShared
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

    return _wrapWithBar(
      context: context,
      activeSection: activeSection,
      trail: ListView.separated(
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
