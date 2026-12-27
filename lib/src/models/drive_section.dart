import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import 'cloud_models.dart';

/// Top-level browsing sections available inside a cloud drive in File Explorer.
///
/// Phase 1 surfaces [private] and [shared] (when [CloudRemote.supportsShared]
/// is `true`). [trash] is modeled end-to-end so Phase 2 can activate Trash
/// support per provider without changing Explorer navigation plumbing.
enum DriveSection {
  private,
  shared,
  trash;

  /// Outline icon shown when this section is inactive.
  IconData get icon => switch (this) {
        DriveSection.private => Icons.folder_outlined,
        DriveSection.shared => Icons.people_outline,
        DriveSection.trash => Icons.delete_outline_rounded,
      };

  /// Filled/active icon shown when this section is selected.
  IconData get selectedIcon => switch (this) {
        DriveSection.private => Icons.folder_rounded,
        DriveSection.shared => Icons.people_rounded,
        DriveSection.trash => Icons.delete_rounded,
      };

  /// Short localized label used in floating pills and inline section switchers.
  String localizedLabel(AppLocalizations l10n) => switch (this) {
        DriveSection.private => l10n.driveSectionPrivate,
        DriveSection.shared => l10n.driveSectionShared,
        DriveSection.trash => l10n.driveSectionTrash,
      };

  /// Returns the ordered sections supported by [remote].
  ///
  /// Device mounts (`remote == null`) and simple remotes return only
  /// `[DriveSection.private]`, causing the section switcher UI to stay hidden.
  /// Crypt vaults never support Shared with Me, but can show Trash when
  /// managed trash is enabled (`remote.supportsTrash`).
  static List<DriveSection> availableForRemote(CloudRemote? remote) {
    if (remote == null) {
      return const [DriveSection.private];
    }
    return [
      DriveSection.private,
      if (!remote.isCrypt && remote.supportsShared) DriveSection.shared,
      if (remote.supportsTrash) DriveSection.trash,
    ];
  }
}
