import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/device_mount.dart';
import '../../models/sync_rule_model.dart';
import '../../models/transfer_models.dart';
import '../../providers/device_mounts_provider.dart';
import '../../providers/sync_provider.dart';
import '../theme/app_theme.dart';
import 'sync_rule_form_screen.dart';

/// Screen allowing users to configure and manage automated and on-demand folder sync rules.
class SyncRulesScreen extends ConsumerWidget {
  const SyncRulesScreen({super.key});

  void _openAddRuleScreen(BuildContext context) {
    Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        builder: (_) => const SyncRuleFormScreen(),
      ),
    );
  }

  void _openEditRuleScreen(BuildContext context, SyncRule rule) {
    Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        builder: (_) => SyncRuleFormScreen(existingRule: rule),
      ),
    );
  }

  void _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    SyncRule rule,
    AppLocalizations l10n,
  ) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteRuleTitle),
        content: Text(l10n.deleteRulePrompt(rule.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () {
              ref.read(syncProvider.notifier).deleteRule(rule.id);
              Navigator.of(context).pop();
            },
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final rules = ref.watch(syncProvider);
    final deviceMountsState = ref.watch(deviceMountsProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final anyInProgress = rules.any((r) => r.lastStatus == SyncStatus.inProgress);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Icon(Icons.sync, color: colorScheme.primary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                l10n.syncAndBackup,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (rules.isNotEmpty)
            TextButton.icon(
              icon: anyInProgress
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync),
              label: Text(l10n.syncAll),
              onPressed: anyInProgress
                  ? null
                  : () {
                      ref.read(syncProvider.notifier).syncAllRules();
                    },
            ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: l10n.newRuleTooltip,
            onPressed: () => _openAddRuleScreen(context),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(l10n.newRule),
        onPressed: () => _openAddRuleScreen(context),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // Rules List or Empty State
          if (rules.isEmpty) ...[
            const SizedBox(height: 56),
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.cloud_sync_outlined,
                      size: 56,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.noRulesConfigured,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Text(
                      l10n.noSyncRulesEmptyDesc,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(
                        avatar: const Icon(Icons.cloud_upload_outlined, size: 15),
                        label: Text(
                          l10n.syncDirLocalToRemote,
                          style: const TextStyle(fontSize: 12),
                        ),
                        backgroundColor: colorScheme.surfaceContainerHighest,
                        visualDensity: VisualDensity.compact,
                        side: BorderSide.none,
                      ),
                      Chip(
                        avatar: const Icon(Icons.cloud_download_outlined, size: 15),
                        label: Text(
                          l10n.syncDirRemoteToLocal,
                          style: const TextStyle(fontSize: 12),
                        ),
                        backgroundColor: colorScheme.surfaceContainerHighest,
                        visualDensity: VisualDensity.compact,
                        side: BorderSide.none,
                      ),
                      Chip(
                        avatar: const Icon(Icons.sync_alt, size: 15),
                        label: Text(
                          l10n.syncDirBidirectional,
                          style: const TextStyle(fontSize: 12),
                        ),
                        backgroundColor: colorScheme.surfaceContainerHighest,
                        visualDensity: VisualDensity.compact,
                        side: BorderSide.none,
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: Text(l10n.createNewRule),
                    onPressed: () => _openAddRuleScreen(context),
                  ),
                ],
              ),
            ),
          ] else ...[
            Text(
              l10n.syncRulesCount(rules.length),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            ...rules.map(
              (rule) => _buildRuleCard(
                context,
                ref,
                rule,
                l10n,
                deviceMount: DeviceMount.isDeviceMountRemoteName(rule.remote)
                    ? deviceMountsState.findByRemoteName(rule.remote)
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRuleCard(
    BuildContext context,
    WidgetRef ref,
    SyncRule rule,
    AppLocalizations l10n, {
    DeviceMount? deviceMount,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isInProgress = rule.lastStatus == SyncStatus.inProgress;
    final direction = rule.effectiveDirection;
    final isDeviceMountDest = DeviceMount.isDeviceMountRemoteName(rule.remote);
    final destIcon = isDeviceMountDest
        ? (deviceMount != null
            ? AppTheme.getMountIcon(deviceMount.kind, context: context)
            : Icons.storage_outlined)
        : Icons.cloud_outlined;
    final remotePathDisplay = rule.remotePath.trim();
    final destLabel = isDeviceMountDest
        ? '${deviceMount?.label ?? l10n.syncDeviceDiskOffline}:$remotePathDisplay'
        : '${rule.remote}:$remotePathDisplay';
    final headerIcon = switch (direction) {
      SyncDirection.bidirectional => Icons.sync_alt,
      SyncDirection.remoteToLocal => Icons.cloud_download_outlined,
      SyncDirection.localToRemote =>
        rule.mode == SyncMode.sync ? Icons.sync : Icons.backup_outlined,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isInProgress
              ? colorScheme.primary
              : colorScheme.outlineVariant.withValues(alpha: 0.6),
          width: isInProgress ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Title + Status Switch + Popup Menu
            Row(
              children: [
                Icon(
                  headerIcon,
                  color: rule.isEnabled
                      ? colorScheme.primary
                      : Colors.grey,
                  size: 24,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    rule.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      decoration: rule.isEnabled
                          ? null
                          : TextDecoration.lineThrough,
                      color: rule.isEnabled ? null : Colors.grey,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Switch(
                  value: rule.isEnabled,
                  onChanged: isInProgress
                      ? null
                      : (v) {
                          ref.read(syncProvider.notifier).toggleRuleEnabled(rule.id);
                        },
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  tooltip: l10n.ruleOptionsTooltip,
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          const Icon(Icons.edit, size: 18),
                          const SizedBox(width: 8),
                          Text(l10n.edit),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          const Icon(Icons.delete, color: Colors.red, size: 18),
                          const SizedBox(width: 8),
                          Text(l10n.delete, style: const TextStyle(color: Colors.red)),
                        ],
                      ),
                    ),
                  ],
                  onSelected: (action) {
                    if (action == 'edit') {
                      _openEditRuleScreen(context, rule);
                    } else if (action == 'delete') {
                      _confirmDelete(context, ref, rule, l10n);
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Path mapping: direction-aware Local <-> Cloud/Device Disk
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: direction == SyncDirection.remoteToLocal
                    ? [
                        Icon(
                          destIcon,
                          size: 18,
                          color: deviceMount != null
                              ? AppTheme.getMountColor(deviceMount.kind)
                              : null,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            destLabel,
                            style: const TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8.0),
                          child: Icon(
                            Icons.arrow_forward,
                            size: 16,
                            color: Colors.grey,
                          ),
                        ),
                        const Icon(Icons.folder_outlined, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            rule.localPath,
                            style: const TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ]
                    : [
                        const Icon(Icons.folder_outlined, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            rule.localPath,
                            style: const TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8.0),
                          child: Icon(
                            direction == SyncDirection.bidirectional
                                ? Icons.sync_alt
                                : Icons.arrow_forward,
                            size: 16,
                            color: direction == SyncDirection.bidirectional
                                ? colorScheme.primary
                                : Colors.grey,
                          ),
                        ),
                        Icon(
                          destIcon,
                          size: 18,
                          color: deviceMount != null
                              ? AppTheme.getMountColor(deviceMount.kind)
                              : null,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            destLabel,
                            style: const TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
              ),
            ),
            const SizedBox(height: 12),

            // Badges: Direction, Frequency, Mode, Last Status
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                // Direction Badge (shown for reverse and bidirectional, or always clear)
                if (direction != SyncDirection.localToRemote)
                  Chip(
                    avatar: Icon(
                      direction == SyncDirection.bidirectional
                          ? Icons.sync_alt
                          : Icons.cloud_download_outlined,
                      size: 14,
                    ),
                    label: Text(
                      direction.localizedLabel(l10n),
                      style: const TextStyle(fontSize: 11),
                    ),
                    backgroundColor: colorScheme.secondaryContainer,
                    visualDensity: VisualDensity.compact,
                    side: BorderSide.none,
                  ),
                // Frequency Badge
                Chip(
                  avatar: Icon(
                    rule.frequency == SyncFrequency.dailyAt
                        ? Icons.access_time
                        : Icons.schedule,
                    size: 14,
                  ),
                  label: Text(
                    rule.localizedFrequencyLabel(l10n),
                    style: const TextStyle(fontSize: 11),
                  ),
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  visualDensity: VisualDensity.compact,
                  side: BorderSide.none,
                ),
                // Mode Badge (for one-way rules; bidirectional already shows Two-Way Mirror)
                if (direction != SyncDirection.bidirectional)
                  Chip(
                    avatar: Icon(
                      rule.mode == SyncMode.sync ? Icons.sync : Icons.backup,
                      size: 14,
                    ),
                    label: Text(
                      rule.mode.localizedLabel(l10n),
                      style: const TextStyle(fontSize: 11),
                    ),
                    backgroundColor: colorScheme.surfaceContainerHighest,
                    visualDensity: VisualDensity.compact,
                    side: BorderSide.none,
                  ),
                // Status Badge
                _buildStatusChip(rule, colorScheme, l10n),
              ],
            ),
            const SizedBox(height: 12),

            // Live progress bar + transfer metrics for active syncs (scoped per card)
            if (isInProgress) ...[
              Consumer(
                builder: (context, cardRef, _) {
                  final liveJob = cardRef.watch(
                    syncProgressProvider.select((map) => map[rule.id]),
                  );
                  return _buildLiveProgressSection(
                    liveJob,
                    colorScheme,
                    isDark,
                    l10n,
                  );
                },
              ),
              const SizedBox(height: 12),
            ],

            // Last Sync info & Errors
            if (rule.lastError != null && rule.lastError!.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline,
                        size: 16, color: colorScheme.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        rule.lastError!,
                        style: TextStyle(
                          color: colorScheme.onErrorContainer,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],

            // Action row: Last execution timestamp + "Sync now" button
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatLastSyncTime(rule.lastSyncTime, l10n),
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                ),
                if (isInProgress)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.cancel, size: 16, color: Colors.red),
                    label: Text(l10n.cancel, style: const TextStyle(color: Colors.red)),
                    onPressed: () {
                      ref.read(syncProvider.notifier).cancelSync(rule.id);
                    },
                  )
                else
                  FilledButton.icon(
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: Text(l10n.syncNow),
                    onPressed: () {
                      ref.read(syncProvider.notifier).executeSync(rule.id);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveProgressSection(
    TransferJob? liveJob,
    ColorScheme colorScheme,
    bool isDark,
    AppLocalizations l10n,
  ) {
    final hasByteProgress = liveJob != null && liveJob.totalBytes > 0;
    final progressValue =
        hasByteProgress ? (liveJob.percentage.clamp(0, 100) / 100.0) : null;
    final metrics = <String>[
      if (hasByteProgress) '${liveJob.percentage.clamp(0, 100)}%',
      if (liveJob != null && (liveJob.bytes > 0 || liveJob.totalBytes > 0))
        liveJob.formattedProgress
      else
        l10n.syncScanningFiles,
      if (liveJob != null && liveJob.totalFiles > 0)
        l10n.syncFilesProgress(liveJob.filesTransferred, liveJob.totalFiles),
      if (liveJob != null && liveJob.speed > 0) liveJob.formattedSpeed,
      if (liveJob != null && liveJob.eta > 0) 'ETA ${liveJob.formattedEta}',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progressValue,
              minHeight: 6,
              backgroundColor: colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation(colorScheme.primary),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            metrics.join(' • '),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.grey[300] : Colors.grey[800],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip(
    SyncRule rule,
    ColorScheme colorScheme,
    AppLocalizations l10n,
  ) {
    switch (rule.lastStatus) {
      case SyncStatus.inProgress:
        return Chip(
          avatar: const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          label: Text(l10n.statusInProgress, style: const TextStyle(fontSize: 11)),
          backgroundColor: colorScheme.primaryContainer,
          visualDensity: VisualDensity.compact,
          side: BorderSide.none,
        );
      case SyncStatus.completed:
        return Chip(
          avatar: const Icon(Icons.check_circle, size: 14, color: Colors.green),
          label: Text(
            l10n.statusCompleted,
            style: const TextStyle(fontSize: 11, color: Colors.green),
          ),
          backgroundColor: const Color(0x1A4CAF50),
          visualDensity: VisualDensity.compact,
          side: BorderSide.none,
        );
      case SyncStatus.failed:
        return Chip(
          avatar: Icon(Icons.error, size: 14, color: colorScheme.error),
          label: Text(
            l10n.statusFailed,
            style: TextStyle(fontSize: 11, color: colorScheme.error),
          ),
          backgroundColor: colorScheme.errorContainer,
          visualDensity: VisualDensity.compact,
          side: BorderSide.none,
        );
      case SyncStatus.idle:
        return Chip(
          avatar: const Icon(Icons.pause, size: 14, color: Colors.grey),
          label: Text(
            l10n.statusWaiting,
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
          backgroundColor: const Color(0x1A9E9E9E),
          visualDensity: VisualDensity.compact,
          side: BorderSide.none,
        );
    }
  }

  String _formatLastSyncTime(DateTime? time, AppLocalizations l10n) {
    if (time == null) {
      return l10n.neverSynced;
    }
    final now = DateTime.now();
    final diff = now.difference(time);

    if (diff.inMinutes < 1) {
      return l10n.lastSyncNow;
    } else if (diff.inMinutes < 60) {
      return l10n.lastSyncMinutesAgo(diff.inMinutes);
    } else if (diff.inHours < 24) {
      return l10n.lastSyncHoursAgo(diff.inHours);
    } else {
      final formatted =
          '${time.day.toString().padLeft(2, '0')}/${time.month.toString().padLeft(2, '0')} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
      return l10n.lastSyncDate(formatted);
    }
  }
}
