import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/cloud_error.dart';
import 'expandable_error_box.dart';

/// Centered loading view used across Regular, Shared, and Trash explorer panes.
class ExplorerLoadingView extends StatelessWidget {
  const ExplorerLoadingView({
    super.key,
    required this.title,
    this.subtitle,
  });

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: colorScheme.onSurface,
            ),
            textAlign: TextAlign.center,
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

/// Standardized error view classifying [error] via [CloudErrorType], showing a
/// collapsible technical trace box and a Retry button.
class CloudErrorRetryView extends StatelessWidget {
  const CloudErrorRetryView({
    super.key,
    required this.error,
    required this.onRetry,
    this.padding = const EdgeInsets.all(24.0),
  });

  final Object error;
  final VoidCallback onRetry;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final errorType = CloudErrorType.fromError(error);
    final isAuth = errorType == CloudErrorType.authExpired;
    final accentColor = isAuth ? Colors.orange : Colors.red;

    return Center(
      child: SingleChildScrollView(
        padding: padding,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(errorType.icon, size: 32, color: accentColor),
            ),
            const SizedBox(height: 16),
            Text(
              errorType.localizedMessage(l10n),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            ExpandableErrorBox(
              error: error.toString(),
              accentColor: accentColor,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centered empty-state placeholder with muted icon, title, optional subtitle,
/// and optional call-to-action widget.
class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
    this.iconSize = 56,
    this.boldTitle = false,
    this.padding = const EdgeInsets.all(24),
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  final double iconSize;
  final bool boldTitle;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: iconSize,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: boldTitle
                  ? const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)
                  : TextStyle(
                      fontSize: 15,
                      color: colorScheme.onSurfaceVariant,
                    ),
              textAlign: TextAlign.center,
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                subtitle!,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
