import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/cloud_models.dart';
import '../../models/shared_models.dart';
import '../../providers/cloud_accounts_provider.dart';
import '../../providers/transfer_provider.dart';

/// Modal dialog allowing the user to copy a shared file into any of their own
/// connected cloud accounts and an optional destination subfolder.
class SharedCopyToCloudDialog extends StatefulWidget {
  const SharedCopyToCloudDialog({
    super.key,
    required this.item,
    required this.remotes,
  });

  final SharedItem item;
  final List<CloudRemote> remotes;

  /// Shows the dialog and, if confirmed, starts the shared copy transfer via [TransferNotifier].
  static Future<bool> show(
    BuildContext context,
    WidgetRef ref, {
    required SharedItem item,
  }) async {
    final l10n = context.l10n;
    final remotes = ref
        .read(cloudAccountsProvider)
        .remotes
        .where((r) => !SharedRemoteKey.isSharedRemote(r.name))
        .toList();

    if (remotes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.noDestinationCloudAvailable)),
      );
      return false;
    }

    final selection = await showDialog<({String remote, String folder})>(
      context: context,
      builder: (ctx) => SharedCopyToCloudDialog(
        item: item,
        remotes: remotes,
      ),
    );
    if (selection == null || !context.mounted) return false;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(transferProvider.notifier).copySharedItemToCloud(
            item: item,
            dstRemote: selection.remote,
            dstPath: selection.folder,
          );
      if (context.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              l10n.copyToMyCloudStarted(
                item.effectiveDownloadName,
                selection.remote,
              ),
            ),
          ),
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.errorTransferring(e.toString()))),
        );
      }
      return false;
    }
  }

  @override
  State<SharedCopyToCloudDialog> createState() =>
      _SharedCopyToCloudDialogState();
}

class _SharedCopyToCloudDialogState extends State<SharedCopyToCloudDialog> {
  late String _selectedRemote;
  final _folderController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final preferred = widget.remotes
        .where((r) => r.name == widget.item.remote)
        .firstOrNull;
    _selectedRemote = (preferred ?? widget.remotes.first).name;
  }

  @override
  void dispose() {
    _folderController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.cloud_upload_outlined),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l10n.copyToMyCloud,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.item.effectiveDownloadName,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: const ValueKey('shared_copy_dst_remote_dropdown'),
            initialValue: _selectedRemote,
            decoration: InputDecoration(
              labelText: l10n.copyToMyCloudDestinationLabel,
              border: const OutlineInputBorder(),
            ),
            items: widget.remotes.map((r) {
              return DropdownMenuItem<String>(
                value: r.name,
                child: Text(r.name, overflow: TextOverflow.ellipsis),
              );
            }).toList(),
            onChanged: (val) {
              if (val != null) {
                setState(() => _selectedRemote = val);
              }
            },
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('shared_copy_dst_folder_field'),
            controller: _folderController,
            decoration: InputDecoration(
              labelText: l10n.copyToMyCloudFolderHint,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('shared_copy_confirm_button'),
          onPressed: () {
            Navigator.of(context).pop((
              remote: _selectedRemote,
              folder: _folderController.text.trim(),
            ));
          },
          child: Text(l10n.copyAction),
        ),
      ],
    );
  }
}
