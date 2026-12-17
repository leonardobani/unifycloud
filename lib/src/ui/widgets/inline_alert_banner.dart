import 'package:material_ui/material_ui.dart';

/// Semantic severity tone for [InlineAlertBanner].
enum AlertBannerTone {
  info,
  warning,
  error,
  success,
}

/// Compact inline callout card for non-blocking warnings, errors, hints, or
/// confirmation banners across dialogs and wizards.
class InlineAlertBanner extends StatelessWidget {
  const InlineAlertBanner({
    super.key,
    required this.message,
    this.tone = AlertBannerTone.info,
    this.icon,
    this.actions,
    this.borderRadius = 10,
    this.padding = const EdgeInsets.all(12),
  });

  final String message;
  final AlertBannerTone tone;
  final IconData? icon;
  final List<Widget>? actions;
  final double borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    final (Color bg, Color border, Color fg, Color iconColor, IconData defaultIcon) =
        switch (tone) {
      AlertBannerTone.info => (
          cs.primaryContainer.withValues(alpha: 0.45),
          cs.primary.withValues(alpha: 0.25),
          cs.onSurface,
          cs.primary,
          Icons.info_outline_rounded,
        ),
      AlertBannerTone.warning => (
          Colors.amber.withValues(alpha: 0.14),
          Colors.amber.withValues(alpha: 0.35),
          cs.onSurface,
          Colors.amber,
          Icons.warning_amber_rounded,
        ),
      AlertBannerTone.error => (
          cs.errorContainer.withValues(alpha: 0.55),
          cs.error.withValues(alpha: 0.35),
          cs.onErrorContainer,
          cs.error,
          Icons.info_outline_rounded,
        ),
      AlertBannerTone.success => (
          Colors.green.withValues(alpha: 0.10),
          Colors.green.withValues(alpha: 0.30),
          cs.onSurface,
          Colors.green,
          Icons.check_circle_outline_rounded,
        ),
    };

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon ?? defaultIcon, size: 18, color: iconColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
          if (actions != null && actions!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: actions!,
            ),
          ],
        ],
      ),
    );
  }
}

/// Full-width slim dismissible warning strip pinned below breadcrumbs in
/// Explorer Shared and Trash views.
class DismissibleWarningBanner extends StatelessWidget {
  const DismissibleWarningBanner({
    super.key,
    required this.message,
    required this.dismissTooltip,
    required this.onDismiss,
    this.icon = Icons.info_outline,
    this.accentColor = Colors.amber,
  });

  final String message;
  final String dismissTooltip;
  final VoidCallback onDismiss;
  final IconData icon;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.14),
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).dividerColor.withValues(alpha: 0.12),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: accentColor, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 12),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: dismissTooltip,
            icon: const Icon(Icons.close, size: 16),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            padding: EdgeInsets.zero,
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}
