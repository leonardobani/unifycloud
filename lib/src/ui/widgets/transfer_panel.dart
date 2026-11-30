import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/transfer_models.dart';
import '../../providers/transfer_provider.dart';
import '../../services/bug_report_service.dart';
import 'file_type_icon.dart';

/// Floating banner shown when transfers are active.
class TransferFloatingBar extends ConsumerWidget {
  const TransferFloatingBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final transferState = ref.watch(transferProvider);
    final activeCount = transferState.activeCount;
    final colorScheme = Theme.of(context).colorScheme;

    if (activeCount == 0) {
      return const SizedBox.shrink();
    }

    final speedText = transferState.formattedTotalSpeed;
    final avgProgress = transferState.averageProgress;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(16),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (ctx) => const TransferSheet(),
            );
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colorScheme.primary.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation(colorScheme.primary),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            l10n.activeTransfersCount(activeCount),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            speedText,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: avgProgress > 0 ? avgProgress : null,
                          minHeight: 4,
                          backgroundColor: colorScheme.surfaceContainerHighest,
                          valueColor: AlwaysStoppedAnimation(colorScheme.primary),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(
                  Icons.expand_less,
                  size: 22,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-height / modal bottom sheet displaying all transfers and progress.
class TransferSheet extends ConsumerWidget {
  const TransferSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(transferProvider);
    final transfers = state.transfers;
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.swap_vert_rounded,
                    color: colorScheme.primary, size: 24),
                const SizedBox(width: 10),
                Text(
                  l10n.transfersQueueCount(transfers.length),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                if (transfers.any((t) => !t.isActive))
                  TextButton.icon(
                    onPressed: () {
                      ref.read(transferProvider.notifier).clearCompleted();
                    },
                    icon: const Icon(Icons.clear_all, size: 18),
                    label: Text(l10n.clear),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Transfer list
          Expanded(
            child: transfers.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_done_outlined,
                          size: 64,
                          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          l10n.noRecentTransfers,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.recentTransfersSubtitle,
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: transfers.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final job = transfers[index];
                      return _TransferCard(job: job);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _TransferCard extends ConsumerWidget {

  const _TransferCard({required this.job});
  final TransferJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FileTypeIcon(fileName: job.fileName, isDir: false, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        job.fileName,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      _buildRouteBadges(context, l10n),
                    ],
                  ),
                ),
                _buildStatusWidget(context, ref, l10n),
              ],
            ),

            if (job.isActive) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: job.percentage > 0 ? job.percentage / 100 : null,
                  minHeight: 6,
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation(
                      Theme.of(context).colorScheme.primary),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${job.percentage}% • ${job.formattedProgress}',
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '${job.formattedSpeed} • ETA ${job.formattedEta}',
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ] else if (job.status == TransferStatus.completed) ...[
              const SizedBox(height: 6),
              Text(
                l10n.completedWithProgress(job.formattedProgress),
                style: const TextStyle(fontSize: 11, color: Colors.green),
              ),
            ] else if (job.status == TransferStatus.failed) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      job.localizedErrorMessage(l10n) ??
                          l10n.transferFailedError(
                            job.error ?? l10n.transferFailedFallback,
                          ),
                      style: const TextStyle(fontSize: 11, color: Colors.red),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (job.canRetry)
                    TextButton.icon(
                      onPressed: () {
                        ref.read(transferProvider.notifier).retryTransfer(job.id);
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 14),
                      label: Text(l10n.retry, style: const TextStyle(fontSize: 11)),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
                  if (BugReportService.isBigError(job.error))
                    IconButton(
                      tooltip: l10n.reportIssue,
                      icon: const Icon(Icons.bug_report_outlined, size: 16),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        final report = BugReportPayload(
                          id: 'transfer_${job.id}',
                          title: l10n.transferFailedNotificationTitle(job.fileName),
                          details: job.error ?? l10n.transferFailedFallback,
                          source: job.isUpload
                              ? 'Upload'
                              : (job.isDownload ? 'Download' : 'CloudTransfer'),
                          timestamp: DateTime.now(),
                        );
                        BugReportService.showGitLabIssueDialog(context, report);
                      },
                    ),
                ],
              ),
            ] else if (job.status == TransferStatus.cancelled) ...[
              const SizedBox(height: 6),
              Text(
                l10n.cancelledByUser,
                style: const TextStyle(fontSize: 11, color: Colors.orange),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRouteBadges(BuildContext context, AppLocalizations l10n) {
    final colorScheme = Theme.of(context).colorScheme;
    final src = job.srcRemote.isEmpty ? l10n.localLocation : job.srcRemote;
    final dst = job.dstRemote.isEmpty ? l10n.localLocation : job.dstRemote;
    final action = job.isMove ? l10n.moveToBadge : l10n.copyToBadge;

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            src,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4.0),
          child: Text(
            action,
            style: TextStyle(
              fontSize: 10,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: colorScheme.primary.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            dst,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: colorScheme.primary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusWidget(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) {
    if (job.isActive) {
      return IconButton(
        icon: const Icon(Icons.cancel_outlined, color: Colors.red, size: 22),
        tooltip: l10n.cancelTransfer,
        onPressed: () {
          ref.read(transferProvider.notifier).cancelTransfer(job.id);
        },
      );
    }

    switch (job.status) {
      case TransferStatus.completed:
        return const Icon(Icons.check_circle_rounded,
            color: Colors.green, size: 22);
      case TransferStatus.failed:
        return const Icon(Icons.error_outline_rounded,
            color: Colors.red, size: 22);
      case TransferStatus.cancelled:
        return const Icon(Icons.cancel_rounded, color: Colors.orange, size: 22);
      default:
        return const SizedBox.shrink();
    }
  }
}
