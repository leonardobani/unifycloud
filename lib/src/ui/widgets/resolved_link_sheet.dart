import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/cloud_models.dart';
import '../../models/quick_peek_models.dart';
import '../../models/settings_models.dart';
import '../../models/shared_models.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/transfer_provider.dart';
import '../../services/file_opener_service.dart';
import '../../utils/url_utils.dart';
import '../screens/pdf_quick_peek_screen.dart';
import '../screens/photo_quick_peek_screen.dart';
import '../theme/app_theme.dart';
import 'file_thumbnail.dart';
import 'shared_copy_to_cloud_dialog.dart';

/// Compact action sheet shown when a pasted or OS-dispatched cloud link resolves
/// to a file, letting the user inspect metadata before choosing how to handle it.
class ResolvedLinkSheet extends ConsumerWidget {
  const ResolvedLinkSheet({
    super.key,
    required this.item,
    required this.parentContext,
    required this.parentRef,
  });

  final SharedItem item;
  final BuildContext parentContext;
  final WidgetRef parentRef;

  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    required SharedItem item,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (_) => ResolvedLinkSheet(
        item: item,
        parentContext: context,
        parentRef: ref,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final providerColor = AppTheme.getProviderColor(item.remoteType);

    ref.watch(favoritesProvider);
    final isPinned = ref.read(favoritesProvider.notifier).isSharedPinned(item);

    final cloudView = item.toCloudItem();
    final webAppEligible = FileOpenerService.isNativeWebAppEligible(
      remoteType: item.remoteType,
      item: cloudView,
    );
    final canDownload = item.supportsDirectDownload;
    final hasWebUrl = (item.webUrl?.trim().isNotEmpty ?? false);
    final quickPeekType = FileOpenerService.classifyQuickPeekSharedMedia(item);
    final isQuickPeekSupported = quickPeekType != null;

    final subtitleParts = <String>[
      if (item.sharedBy != null && item.sharedBy!.trim().isNotEmpty)
        l10n.sharedByUser(item.sharedBy!.trim()),
      if (item.size > 0)
        StorageQuota.formatBytes(item.size)
      else if (item.exportExtension.isNotEmpty)
        item.exportExtension.toUpperCase().replaceFirst('.', ''),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FileThumbnail(
                remote: item.virtualRemote,
                remoteType: item.remoteType,
                item: cloudView,
                compactSize: 52,
                fallbackIconSize: 32,
                borderRadius: 12,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: providerColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: providerColor.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                AppTheme.getProviderIcon(
                                  item.remoteType,
                                  context: context,
                                ),
                                size: 12,
                                color: providerColor,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                item.remote,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: providerColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.canWrite
                                ? l10n.sharedEditorBadge
                                : l10n.sharedViewerBadge,
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (subtitleParts.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitleParts.join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Primary open actions
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (isQuickPeekSupported)
                FilledButton.icon(
                  key: const ValueKey('resolved_link_quick_peek'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    if (!parentContext.mounted) return;
                    final entry = PhotoQuickPeekEntry.fromSharedItem(
                      sharedItem: item,
                      sourceKind: QuickPeekSourceKind.resolvedLink,
                    );
                    unawaited(
                      quickPeekType == QuickPeekMediaType.pdfs
                          ? PdfQuickPeekScreen.open(
                              parentContext,
                              entry: entry,
                            )
                          : PhotoQuickPeekScreen.open(
                              parentContext,
                              entries: [entry],
                            ),
                    );
                  },
                  icon: Icon(
                    switch (quickPeekType) {
                      QuickPeekMediaType.photos => Icons.photo_outlined,
                      QuickPeekMediaType.videos => Icons.play_circle_outline_rounded,
                      QuickPeekMediaType.pdfs => Icons.picture_as_pdf_outlined,
                    },
                    size: 18,
                  ),
                  label: Text(l10n.quickPeekAction),
                ),
              if (canDownload)
                isQuickPeekSupported
                    ? FilledButton.tonalIcon(
                        key: const ValueKey('resolved_link_open_local'),
                        onPressed: () {
                          Navigator.of(context).pop();
                          if (!parentContext.mounted) return;
                          unawaited(
                            FileOpenerService.openSharedItemWithProgressDialog(
                              context: parentContext,
                              opener: parentRef.read(fileOpenerServiceProvider),
                              item: item,
                              forceLocal: true,
                            ),
                          );
                        },
                        icon: const Icon(Icons.file_open_outlined, size: 18),
                        label: Text(l10n.openLocallyAction),
                      )
                    : FilledButton.icon(
                        key: const ValueKey('resolved_link_open_local'),
                        onPressed: () {
                          Navigator.of(context).pop();
                          if (!parentContext.mounted) return;
                          unawaited(
                            FileOpenerService.openSharedItemWithProgressDialog(
                              context: parentContext,
                              opener: parentRef.read(fileOpenerServiceProvider),
                              item: item,
                              forceLocal: true,
                            ),
                          );
                        },
                        icon: const Icon(Icons.file_open_outlined, size: 18),
                        label: Text(l10n.openLocallyAction),
                      ),
              if (webAppEligible || (!canDownload && hasWebUrl))
                FilledButton.tonalIcon(
                  key: const ValueKey('resolved_link_open_web_app'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    if (!parentContext.mounted) return;
                    unawaited(
                      parentRef.read(fileOpenerServiceProvider).openInWebApp(
                            context: parentContext,
                            remote: item.virtualRemote,
                            item: cloudView,
                            directWebUrl: item.webUrl,
                            showErrorSnackbar: true,
                          ),
                    );
                  },
                  icon: const Icon(Icons.open_in_browser_outlined, size: 18),
                  label: Text(
                    webAppEligible ? l10n.openInWebApp : l10n.openInBrowser,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 4),

          if (canDownload) ...[
            ListTile(
              key: const ValueKey('resolved_link_download'),
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const Icon(Icons.download_outlined),
              title: Text(l10n.download),
              onTap: () {
                Navigator.of(context).pop();
                if (!parentContext.mounted) return;
                unawaited(
                  parentRef
                      .read(transferProvider.notifier)
                      .downloadSharedItem(item)
                      .then((job) {
                    if (parentContext.mounted) {
                      ScaffoldMessenger.of(parentContext).showSnackBar(
                        SnackBar(
                          content: Text(l10n.downloadStartedSavedTo(job.dstPath)),
                        ),
                      );
                    }
                  }).catchError((Object e) {
                    if (parentContext.mounted) {
                      ScaffoldMessenger.of(parentContext).showSnackBar(
                        SnackBar(
                          content: Text(l10n.errorStartingDownload(e.toString())),
                        ),
                      );
                    }
                  }),
                );
              },
            ),
            ListTile(
              key: const ValueKey('resolved_link_copy_to_cloud'),
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const Icon(Icons.cloud_upload_outlined),
              title: Text(l10n.copyToMyCloud),
              onTap: () {
                Navigator.of(context).pop();
                if (!parentContext.mounted) return;
                unawaited(
                  SharedCopyToCloudDialog.show(
                    parentContext,
                    parentRef,
                    item: item,
                  ),
                );
              },
            ),
          ],

          ListTile(
            key: const ValueKey('resolved_link_pin'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: Icon(
              isPinned ? Icons.push_pin : Icons.push_pin_outlined,
            ),
            title: Text(isPinned ? l10n.unpinFromHome : l10n.pinToHome),
            onTap: () async {
              final nowPinned = await ref
                  .read(favoritesProvider.notifier)
                  .toggleSharedFavorite(item);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      nowPinned
                          ? l10n.pinnedToHomeFeedback(item.name)
                          : l10n.unpinnedFromHomeFeedback(item.name),
                    ),
                  ),
                );
              }
            },
          ),

          if (hasWebUrl && canDownload && !webAppEligible)
            ListTile(
              key: const ValueKey('resolved_link_open_browser'),
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const Icon(Icons.public_outlined),
              title: Text(l10n.openInBrowser),
              onTap: () {
                Navigator.of(context).pop();
                final uri = Uri.tryParse(item.webUrl!.trim());
                if (uri != null && UrlUtils.isValidWebUrl(uri)) {
                  unawaited(UrlUtils.openWebUrl(uri));
                }
              },
            ),
        ],
      ),
    );
  }
}
