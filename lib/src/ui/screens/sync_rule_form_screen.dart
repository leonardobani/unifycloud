import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/device_mount.dart';
import '../../models/sync_rule_model.dart';
import '../../providers/cloud_accounts_provider.dart';
import '../../providers/device_mounts_provider.dart';
import '../../providers/sync_provider.dart';
import '../../services/storage_permission_service.dart';
import '../theme/app_theme.dart';

/// Full-screen form allowing users to create or edit a sync/backup rule
/// (Local -> Remote, Remote -> Local reverse, or Two-Way Bidirectional Mirror).
class SyncRuleFormScreen extends ConsumerStatefulWidget {
  const SyncRuleFormScreen({
    super.key,
    this.existingRule,
  });

  final SyncRule? existingRule;

  @override
  ConsumerState<SyncRuleFormScreen> createState() => _SyncRuleFormScreenState();
}

class _SyncRuleFormScreenState extends ConsumerState<SyncRuleFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _localPathController;
  late final TextEditingController _remotePathController;

  String? _selectedRemote;
  SyncDirection _selectedDirection = SyncDirection.localToRemote;
  SyncMode _selectedMode = SyncMode.copy;
  SyncFrequency _selectedFrequency = SyncFrequency.hourly;
  TimeOfDay _scheduledTime = const TimeOfDay(hour: 22, minute: 0);
  bool _isEnabled = true;

  @override
  void initState() {
    super.initState();
    final rule = widget.existingRule;
    _nameController = TextEditingController(text: rule?.name ?? '');
    _localPathController = TextEditingController(text: rule?.localPath ?? '');
    _remotePathController =
        TextEditingController(text: rule?.remotePath ?? 'Backup');

    if (rule != null) {
      _selectedRemote = rule.remote;
      _selectedDirection = rule.effectiveDirection;
      _selectedMode = rule.mode;
      _selectedFrequency = rule.frequency;
      if (rule.scheduledHour != null) {
        _scheduledTime = TimeOfDay(
          hour: rule.scheduledHour!.clamp(0, 23),
          minute: (rule.scheduledMinute ?? 0).clamp(0, 59),
        );
      }
      _isEnabled = rule.isEnabled;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _localPathController.dispose();
    _remotePathController.dispose();
    super.dispose();
  }

  void _onDirectionSelected(SyncDirection dir) {
    setState(() {
      _selectedDirection = dir;
      if (dir == SyncDirection.bidirectional) {
        _selectedMode = SyncMode.bisync;
      } else if (_selectedMode == SyncMode.bisync) {
        _selectedMode =
            dir == SyncDirection.remoteToLocal ? SyncMode.sync : SyncMode.copy;
      }
    });
  }

  Future<void> _pickLocalDirectory(AppLocalizations l10n) async {
    // Directory() and rclone require a filesystem path rather than an Android SAF content:// URI.
    // ignore: deprecated_member_use
    final selected = await FilePicker.getDirectoryPath();
    if (!mounted) return;
    if (selected != null && selected.isNotEmpty) {
      setState(() {
        _localPathController.text = selected;
        if (_nameController.text.trim().isEmpty) {
          final dirName = selected.split(Platform.pathSeparator).lastWhere(
                (p) => p.isNotEmpty,
                orElse: () => l10n.folderFallbackName,
              );
          _nameController.text = l10n.defaultBackupRuleName(dirName);
          if (_selectedDirection == SyncDirection.localToRemote &&
              _remotePathController.text.trim() == 'Backup') {
            _remotePathController.text = 'Backup/$dirName';
          }
        }
      });
    }
  }

  Future<void> _pickScheduledTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _scheduledTime,
    );
    if (picked != null && mounted) {
      setState(() => _scheduledTime = picked);
    }
  }

  String _formatTime24(TimeOfDay time) {
    final h = time.hour.toString().padLeft(2, '0');
    final m = time.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (!_formKey.currentState!.validate()) return;

    final dirFallback = _localPathController.text
        .trim()
        .split(Platform.pathSeparator)
        .lastWhere((s) => s.isNotEmpty, orElse: () => l10n.folderFallbackName);
    final name = _nameController.text.trim().isEmpty
        ? l10n.defaultSyncRuleName(dirFallback)
        : _nameController.text.trim();

    final effectiveMode = _selectedDirection == SyncDirection.bidirectional
        ? SyncMode.bisync
        : (_selectedMode == SyncMode.bisync ? SyncMode.sync : _selectedMode);

    final isDailyAt = _selectedFrequency == SyncFrequency.dailyAt;
    final rule = SyncRule(
      id: widget.existingRule?.id ??
          'rule_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      localPath: _localPathController.text.trim(),
      remote: _selectedRemote!,
      remotePath: _remotePathController.text.trim(),
      mode: effectiveMode,
      direction: _selectedDirection,
      frequency: _selectedFrequency,
      scheduledHour: isDailyAt ? _scheduledTime.hour : null,
      scheduledMinute: isDailyAt ? _scheduledTime.minute : null,
      isEnabled: _isEnabled,
      lastSyncTime: widget.existingRule?.lastSyncTime,
      lastStatus: widget.existingRule?.lastStatus ?? SyncStatus.idle,
      lastError: widget.existingRule?.lastError,
      activeJobId: widget.existingRule?.activeJobId,
    );

    if (widget.existingRule != null) {
      await ref.read(syncProvider.notifier).updateRule(rule);
    } else {
      await ref.read(syncProvider.notifier).addRule(rule);
    }

    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  Widget _buildDirectionCard({
    required SyncDirection direction,
    required IconData icon,
    required String title,
    required String subtitle,
    required ColorScheme colorScheme,
    required bool isDark,
  }) {
    final selected = _selectedDirection == direction;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _onDirectionSelected(direction),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primaryContainer.withValues(alpha: 0.45)
              : colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? colorScheme.primary : colorScheme.outlineVariant,
            width: selected ? 1.8 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: selected
                    ? colorScheme.primary
                    : colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 20,
                color: selected
                    ? colorScheme.onPrimary
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: selected ? colorScheme.primary : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey[400] : Colors.grey[700],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? colorScheme.primary : colorScheme.outline,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cloudState = ref.watch(cloudAccountsProvider);
    final deviceMountsState = ref.watch(deviceMountsProvider);
    final allowReadOnlyDisks = _selectedDirection == SyncDirection.remoteToLocal;
    final eligibleMounts = allowReadOnlyDisks
        ? deviceMountsState.mounts
        : deviceMountsState.mounts.where((m) => !m.isReadOnly).toList();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isEditing = widget.existingRule != null;
    final hasStorageAccess = ref.watch(storageAccessProvider);

    final availableRemoteNames = <String>{
      ...cloudState.remotes.map((r) => r.name),
      ...eligibleMounts.map((m) => m.remoteName),
    };

    if (_selectedRemote == null ||
        (!isEditing &&
            !availableRemoteNames.contains(_selectedRemote) &&
            availableRemoteNames.isNotEmpty)) {
      if (cloudState.remotes.isNotEmpty) {
        _selectedRemote = cloudState.remotes.first.name;
      } else if (eligibleMounts.isNotEmpty) {
        _selectedRemote = eligibleMounts.first.remoteName;
      }
    }

    final hasDisconnectedExisting = _selectedRemote != null &&
        _selectedRemote!.isNotEmpty &&
        !availableRemoteNames.contains(_selectedRemote);
    final hasAnyDestination = cloudState.remotes.isNotEmpty ||
        eligibleMounts.isNotEmpty ||
        hasDisconnectedExisting;

    final destinationItems = <DropdownMenuItem<String>>[
      ...cloudState.remotes.map((remote) {
        return DropdownMenuItem<String>(
          value: remote.name,
          child: Row(
            children: [
              Icon(
                AppTheme.getProviderIcon(remote.type, context: context),
                size: 20,
                color: AppTheme.getProviderColor(remote.type),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  remote.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '(${remote.type})',
                style: TextStyle(
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                  fontSize: 12,
                ),
              ),
            ],
          ),
        );
      }),
      ...eligibleMounts.map((mount) {
        return DropdownMenuItem<String>(
          value: mount.remoteName,
          child: Row(
            children: [
              Icon(
                AppTheme.getMountIcon(mount.kind, context: context),
                size: 20,
                color: AppTheme.getMountColor(mount.kind),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  mount.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '(${mount.mountPath})',
                  style: TextStyle(
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                    fontSize: 12,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
      }),
      if (hasDisconnectedExisting)
        DropdownMenuItem<String>(
          value: _selectedRemote,
          child: Row(
            children: [
              const Icon(Icons.portable_wifi_off, size: 20, color: Colors.grey),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  DeviceMount.isDeviceMountRemoteName(_selectedRemote)
                      ? '${l10n.syncDeviceDiskOffline} ($_selectedRemote)'
                      : _selectedRemote!,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
    ];

    final isBidirectional = _selectedDirection == SyncDirection.bidirectional;
    final isReverse = _selectedDirection == SyncDirection.remoteToLocal;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: l10n.close,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Row(
          children: [
            Icon(
              isEditing ? Icons.edit_calendar : Icons.sync_alt,
              color: colorScheme.primary,
              size: 22,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                isEditing ? l10n.editRuleTitle : l10n.newRuleTitle,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                Text(
                  l10n.ruleDialogSubtitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                ),
                const SizedBox(height: 16),

                if (!hasStorageAccess) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.amber.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.folder_off_outlined,
                              color: Colors.amber,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                l10n.androidStoragePermissionTitle,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.androidStoragePermissionDesc,
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: () => ref
                              .read(storageAccessProvider.notifier)
                              .requestAccess(),
                          child: Text(l10n.grantPermission),
                        ),
                      ],
                    ),
                  ),
                ],

                // 1. Sync Direction
                Text(
                  l10n.syncDirection,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                _buildDirectionCard(
                  direction: SyncDirection.localToRemote,
                  icon: Icons.cloud_upload_outlined,
                  title: l10n.syncDirLocalToRemote,
                  subtitle: l10n.syncDirLocalToRemoteDesc,
                  colorScheme: colorScheme,
                  isDark: isDark,
                ),
                const SizedBox(height: 8),
                _buildDirectionCard(
                  direction: SyncDirection.remoteToLocal,
                  icon: Icons.cloud_download_outlined,
                  title: l10n.syncDirRemoteToLocal,
                  subtitle: l10n.syncDirRemoteToLocalDesc,
                  colorScheme: colorScheme,
                  isDark: isDark,
                ),
                const SizedBox(height: 8),
                _buildDirectionCard(
                  direction: SyncDirection.bidirectional,
                  icon: Icons.sync_alt,
                  title: l10n.syncDirBidirectional,
                  subtitle: l10n.syncDirBidirectionalDesc,
                  colorScheme: colorScheme,
                  isDark: isDark,
                ),
                const SizedBox(height: 20),

                // 2. Mode (for one-way) or Bidirectional info banner
                if (!isBidirectional) ...[
                  Text(
                    l10n.syncMode,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<SyncMode>(
                    segments: [
                      ButtonSegment<SyncMode>(
                        value: SyncMode.copy,
                        label: Text(l10n.syncModeCopy),
                        icon: const Icon(Icons.backup_outlined),
                      ),
                      ButtonSegment<SyncMode>(
                        value: SyncMode.sync,
                        label: Text(l10n.syncModeSync),
                        icon: const Icon(Icons.sync),
                      ),
                    ],
                    selected: {
                      _selectedMode == SyncMode.copy
                          ? SyncMode.copy
                          : SyncMode.sync,
                    },
                    onSelectionChanged: (set) {
                      setState(() => _selectedMode = set.first);
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _selectedMode.localizedDescription(
                      l10n,
                      direction: _selectedDirection,
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.secondaryContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colorScheme.secondary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 20,
                          color: colorScheme.secondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.bidirectionalConflictHint,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                l10n.syncModeBisyncDesc,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? Colors.grey[300]
                                      : Colors.grey[800],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),

                // 3. Rule Name
                TextFormField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: l10n.ruleNameOptional,
                    hintText: l10n.ruleNameHint,
                    prefixIcon: const Icon(Icons.bookmark_border),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),

                // 4. Local Folder
                TextFormField(
                  controller: _localPathController,
                  decoration: InputDecoration(
                    labelText: isReverse
                        ? l10n.localFolderLabel
                        : l10n.sourceLocalFolder,
                    hintText: l10n.sourceLocalFolderHint,
                    prefixIcon: const Icon(Icons.folder),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.folder_open),
                      tooltip: l10n.browseFolders,
                      onPressed: () => _pickLocalDirectory(l10n),
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return l10n.selectLocalFolderError;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),

                // 5. Cloud / Device Disk
                if (!hasAnyDestination)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.warning_amber, color: colorScheme.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.noCloudsConfiguredSync,
                            style: TextStyle(
                              color: colorScheme.onErrorContainer,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: _selectedRemote,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.remoteLocationLabel,
                      prefixIcon: const Icon(Icons.cloud_queue),
                      border: const OutlineInputBorder(),
                    ),
                    items: destinationItems,
                    onChanged: (val) {
                      setState(() => _selectedRemote = val);
                    },
                    validator: (v) {
                      if (v == null || v.isEmpty) {
                        return l10n.selectDestinationCloudError;
                      }
                      return null;
                    },
                  ),
                const SizedBox(height: 16),

                // 6. Remote Folder Path
                TextFormField(
                  controller: _remotePathController,
                  decoration: InputDecoration(
                    labelText: isReverse
                        ? l10n.remoteFolderPathLabel
                        : l10n.remoteDestinationPath,
                    hintText: isReverse
                        ? l10n.remoteFolderPathHintReverse
                        : l10n.remoteDestinationPathHint,
                    prefixIcon: Icon(
                      isReverse
                          ? Icons.cloud_download_outlined
                          : Icons.cloud_upload_outlined,
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    if (!isReverse && (v == null || v.trim().isEmpty)) {
                      return l10n.enterDestinationPathError;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 18),

                // 7. Frequency
                DropdownButtonFormField<SyncFrequency>(
                  initialValue: _selectedFrequency,
                  decoration: InputDecoration(
                    labelText: l10n.syncFrequency,
                    prefixIcon: const Icon(Icons.schedule),
                    border: const OutlineInputBorder(),
                  ),
                  items: SyncFrequency.values.map((freq) {
                    return DropdownMenuItem<SyncFrequency>(
                      value: freq,
                      child: Text(freq.localizedLabel(l10n)),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _selectedFrequency = val);
                    }
                  },
                ),
                if (_selectedFrequency == SyncFrequency.dailyAt) ...[
                  const SizedBox(height: 12),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _pickScheduledTime,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer
                            .withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colorScheme.primary.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.access_time, color: colorScheme.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.syncScheduledTimeLabel,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  l10n.syncScheduledTimeHint,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? Colors.grey[400]
                                        : Colors.grey[700],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              _formatTime24(_scheduledTime),
                              style: TextStyle(
                                color: colorScheme.onPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // 8. Enable Switch
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.activateRuleImmediately),
                  subtitle: Text(
                    l10n.activateRuleManualOnlyDesc,
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: _isEnabled,
                  onChanged: (v) => setState(() => _isEnabled = v),
                ),
                const SizedBox(height: 24),

                // 9. Save / Update Action
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check),
                    label: Text(isEditing ? l10n.updateRule : l10n.saveRule),
                    onPressed: !hasAnyDestination ? null : () => _save(l10n),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }
}
