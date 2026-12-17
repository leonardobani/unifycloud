import 'package:material_ui/material_ui.dart';

/// Reusable quota progress bar showing a primary/trailing text header and a
/// rounded [LinearProgressIndicator] that switches to warning orange above 90%.
class StorageQuotaProgressBar extends StatelessWidget {
  const StorageQuotaProgressBar({
    super.key,
    required this.leadingText,
    required this.trailingText,
    required this.progress,
    required this.barColor,
    this.leadingStyle,
    this.trailingStyle,
    this.minHeight = 6,
    this.borderRadius = 4,
    this.warningThreshold = 0.9,
  });

  final String leadingText;
  final String trailingText;
  final double progress;
  final Color barColor;
  final TextStyle? leadingStyle;
  final TextStyle? trailingStyle;
  final double minHeight;
  final double borderRadius;
  final double warningThreshold;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final clamped = progress.clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                leadingText,
                style: leadingStyle ??
                    TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              trailingText,
              style: trailingStyle ??
                  TextStyle(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: LinearProgressIndicator(
            value: clamped,
            minHeight: minHeight,
            backgroundColor: colorScheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation(
              clamped > warningThreshold ? Colors.orange : barColor,
            ),
          ),
        ),
      ],
    );
  }
}
