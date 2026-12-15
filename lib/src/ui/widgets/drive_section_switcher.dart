import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/drive_section.dart';

/// Visual presentation style of [DriveSectionSwitcher].
enum DriveSectionSwitcherStyle {
  /// Material 3 floating pill anchored at the bottom center of a mobile pane.
  floatingPill,

  /// Compact segmented pill embedded inline inside [BreadcrumbsBar] on desktop
  /// and Dual-Pane Commander layouts.
  inline,
}

/// Responsive label density used for [DriveSectionSwitcherStyle.inline].
enum DriveSectionInlineDensity {
  /// Show icon and label on every section.
  full,

  /// Show icon and label on the active section, icons + tooltips on inactive ones.
  activeLabelOnly,

  /// Show compact icons + tooltips only (for ultra-narrow portrait dual panes).
  iconsOnly,
}

/// Responsive per-pane segmented switcher for a drive's sections
/// (Private / Shared / future Trash).
///
/// Automatically renders nothing when [sections] has 0 or 1 items (for example
/// SFTP remotes, E2E crypt vaults, or local device disks).
class DriveSectionSwitcher extends StatelessWidget {
  const DriveSectionSwitcher({
    super.key,
    required this.sections,
    required this.activeSection,
    required this.onSelected,
    required this.style,
    this.inlineDensity = DriveSectionInlineDensity.full,
  });

  final List<DriveSection> sections;
  final DriveSection activeSection;
  final ValueChanged<DriveSection> onSelected;
  final DriveSectionSwitcherStyle style;
  final DriveSectionInlineDensity inlineDensity;

  bool _shouldShowLabel(DriveSection section, bool isSelected) {
    if (style == DriveSectionSwitcherStyle.floatingPill) return true;
    return switch (inlineDensity) {
      DriveSectionInlineDensity.full => true,
      DriveSectionInlineDensity.activeLabelOnly => isSelected,
      DriveSectionInlineDensity.iconsOnly => false,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (sections.length <= 1) {
      return const SizedBox.shrink();
    }

    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final isFloating = style == DriveSectionSwitcherStyle.floatingPill;

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) SizedBox(width: isFloating ? 4 : 2),
          _buildSegment(
            context: context,
            section: sections[i],
            label: sections[i].localizedLabel(l10n),
            isSelected: sections[i] == activeSection,
            isFloating: isFloating,
            cs: cs,
          ),
        ],
      ],
    );

    if (isFloating) {
      return Material(
        key: const ValueKey('drive_section_switcher_floating'),
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(28),
        color: cs.surfaceContainerHigh,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.55),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: row,
          ),
        ),
      );
    }

    return Container(
      key: const ValueKey('drive_section_switcher_inline'),
      height: 32,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: row,
    );
  }

  Widget _buildSegment({
    required BuildContext context,
    required DriveSection section,
    required String label,
    required bool isSelected,
    required bool isFloating,
    required ColorScheme cs,
  }) {
    final showLabel = _shouldShowLabel(section, isSelected);
    final borderRadius = BorderRadius.circular(isFloating ? 24 : 14);
    final fgColor = isSelected ? cs.onSecondaryContainer : cs.onSurfaceVariant;
    final bgColor = isSelected ? cs.secondaryContainer : Colors.transparent;

    final segment = Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('drive_section_${section.name}'),
          borderRadius: borderRadius,
          onTap: () => onSelected(section),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            curve: Curves.easeOutCubic,
            height: isFloating ? 36 : 26,
            padding: EdgeInsets.symmetric(
              horizontal: isFloating ? 14 : (showLabel ? 9 : 7),
            ),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: borderRadius,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isSelected ? section.selectedIcon : section.icon,
                  size: isFloating ? 18 : 15,
                  color: fgColor,
                ),
                if (showLabel) ...[
                  SizedBox(width: isFloating ? 6 : 5),
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: isFloating ? 13 : 12,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: fgColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (!showLabel) {
      return Tooltip(message: label, child: segment);
    }
    return segment;
  }
}
