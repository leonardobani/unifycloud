import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';

/// Compact tinted pill badge representing a Cloud Provider, Device Mount,
/// Crypt E2E Vault, or Shared remote source.
class CloudSourceBadge extends StatelessWidget {
  const CloudSourceBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.iconColor,
    this.bordered = false,
    this.fontSize = 11,
    this.iconSize = 12,
    this.borderRadius = 6,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    this.fontWeight = FontWeight.w600,
    this.backgroundAlpha = 0.14,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final Color? iconColor;
  final bool bordered;
  final double fontSize;
  final double iconSize;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final FontWeight fontWeight;
  final double backgroundAlpha;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color.withValues(alpha: backgroundAlpha),
        borderRadius: BorderRadius.circular(borderRadius),
        border: bordered
            ? Border.all(color: color.withValues(alpha: 0.4))
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: iconSize, color: iconColor ?? color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: fontWeight,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact permission badge (`Editor` / `Viewer`) displayed on Shared with Me
/// items across Explorer, Resolved Link Sheet, and QuickPeek Info.
class SharedRoleBadge extends StatelessWidget {
  const SharedRoleBadge({
    super.key,
    required this.canWrite,
    this.tinted = true,
    this.fontSize = 10,
    this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
  });

  final bool canWrite;
  final bool tinted;
  final double fontSize;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final fgColor = tinted && canWrite
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant;
    final bgColor = tinted
        ? fgColor.withValues(alpha: 0.12)
        : colorScheme.surfaceContainerHighest;

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        canWrite ? l10n.sharedEditorBadge : l10n.sharedViewerBadge,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: tinted ? FontWeight.w600 : FontWeight.w500,
          color: fgColor,
        ),
      ),
    );
  }
}
