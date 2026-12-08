import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';
import '../../models/cloud_link_models.dart';
import '../../models/cloud_models.dart';
import '../../providers/cloud_accounts_provider.dart';
import '../../providers/file_explorer_provider.dart';
import '../../services/rclone_service.dart';
import '../../utils/url_utils.dart';
import '../screens/add_cloud_screen.dart';
import '../theme/app_theme.dart';
import 'resolved_link_sheet.dart';

/// Dialog allowing users to paste (or automatically resolve incoming OS deep-link)
/// Google Drive, Microsoft OneDrive / SharePoint, Dropbox, and Nextcloud links in-app.
class OpenCloudLinkDialog extends ConsumerStatefulWidget {
  const OpenCloudLinkDialog({
    super.key,
    required this.parentContext,
    required this.parentRef,
    this.initialUrl,
    this.autoResolve = false,
  });

  final BuildContext parentContext;
  final WidgetRef parentRef;
  final String? initialUrl;
  final bool autoResolve;

  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    String? initialUrl,
    bool autoResolve = false,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => OpenCloudLinkDialog(
        parentContext: context,
        parentRef: ref,
        initialUrl: initialUrl,
        autoResolve: autoResolve,
      ),
    );
  }

  @override
  ConsumerState<OpenCloudLinkDialog> createState() =>
      _OpenCloudLinkDialogState();
}

class _OpenCloudLinkDialogState extends ConsumerState<OpenCloudLinkDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialUrl ?? '',
  );

  bool _isResolving = false;
  String _selectedRemote = '';
  CloudLinkResolutionResult? _errorResult;
  String? _localValidationError;

  @override
  void initState() {
    super.initState();
    if (widget.autoResolve && (_controller.text.trim().isNotEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_resolveLink());
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _providerDisplayName(CloudLinkProvider provider) {
    switch (provider) {
      case CloudLinkProvider.drive:
        return 'Google Drive';
      case CloudLinkProvider.onedrive:
        return 'OneDrive / SharePoint';
      case CloudLinkProvider.dropbox:
        return 'Dropbox';
      case CloudLinkProvider.nextcloud:
        return 'Nextcloud / ownCloud';
      case CloudLinkProvider.unknown:
        return 'Cloud';
    }
  }

  String _localizedErrorMessage(
    CloudLinkResolutionResult res,
    AppLocalizations l10n,
  ) {
    switch (res.errorCode) {
      case 'invalid_url':
        return l10n.cloudLinkInvalidUrl;
      case 'unsupported_url':
        return l10n.cloudLinkUnsupportedUrl;
      case 'no_matching_account':
        return l10n.cloudLinkNoAccount(_providerDisplayName(res.provider));
      case 'access_denied':
        return l10n.cloudLinkAccessDenied;
      case 'not_found':
        return l10n.cloudLinkNotFound;
      default:
        return res.errorMessage ?? l10n.cloudLinkUnsupportedUrl;
    }
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (!mounted || text.isEmpty) return;
      final extracted = CloudLinkParser.extractUrl(text) ?? text;
      setState(() {
        _controller.text = extracted;
        _controller.selection = TextSelection.collapsed(
          offset: extracted.length,
        );
        _selectedRemote = '';
        _errorResult = null;
        _localValidationError = null;
      });
    } catch (_) {}
  }

  Future<void> _resolveLink() async {
    if (_isResolving) return;
    final l10n = context.l10n;
    final extracted = CloudLinkParser.extractUrl(_controller.text);
    if (extracted == null) {
      setState(() {
        _errorResult = null;
        _localValidationError = l10n.cloudLinkInvalidUrl;
      });
      return;
    }

    setState(() {
      _isResolving = true;
      _errorResult = null;
      _localValidationError = null;
    });

    try {
      final res = await ref.read(rcloneServiceProvider).resolveCloudLink(
            url: extracted,
            preferredRemote: _selectedRemote,
          );
      if (!mounted) return;

      if (!res.isSuccess) {
        setState(() {
          _isResolving = false;
          _errorResult = res;
        });
        return;
      }

      // Close dialog first, then dispatch directly to Explorer or ResolvedLinkSheet.
      Navigator.of(context).pop();
      if (!widget.parentContext.mounted) return;

      if (res.kind == CloudLinkResolutionKind.nativeFolder &&
          res.remote != null) {
        unawaited(
          widget.parentRef.read(fileExplorerProvider.notifier).openRemote(
                res.remote!,
                path: res.nativePath ?? '',
              ),
        );
        GoRouter.maybeOf(widget.parentContext)?.go('/explorer');
        return;
      }

      final item = res.item;
      if (item == null) return;

      if (item.isDir) {
        unawaited(
          widget.parentRef
              .read(fileExplorerProvider.notifier)
              .openSharedFolderDirect(
                remote: item.remote,
                folderId: item.id,
                remoteDriveId: item.remoteDriveId ?? '',
                folderPath: item.isMounted ? item.path : '',
                label: item.name,
              ),
        );
        GoRouter.maybeOf(widget.parentContext)?.go('/explorer');
      } else {
        await ResolvedLinkSheet.show(
          widget.parentContext,
          widget.parentRef,
          item: item,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isResolving = false;
        _errorResult = CloudLinkResolutionResult(
          provider: CloudLinkProvider.unknown,
          kind: CloudLinkResolutionKind.error,
          errorCode: 'network_error',
          errorMessage: e.toString(),
        );
      });
    }
  }

  Future<void> _openInBrowser(String rawText) async {
    final extracted = CloudLinkParser.extractUrl(rawText);
    if (extracted == null) return;
    final uri = Uri.tryParse(extracted);
    if (uri != null && UrlUtils.isValidWebUrl(uri)) {
      await UrlUtils.openWebUrl(uri);
    }
  }

  Future<void> _connectMatchingCloud(CloudLinkProvider provider) async {
    final providerKey = provider.addCloudProviderKey;
    final parentCtx = widget.parentContext;
    Navigator.of(context).pop();
    if (!parentCtx.mounted) return;
    await Navigator.of(parentCtx, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => AddCloudScreen(initialProvider: providerKey),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final remotes = ref.watch(cloudAccountsProvider).remotes;

    final preview = CloudLinkParser.parse(
      _controller.text,
      connectedRemotes: remotes,
    );
    final matchingRemotes = preview != null && preview.provider.rcloneType != null
        ? remotes
            .where(
              (r) =>
                  r.type.toLowerCase() == preview.provider.rcloneType &&
                  (preview.provider != CloudLinkProvider.nextcloud ||
                      r.supportsShared),
            )
            .toList()
        : const <CloudRemote>[];

    // Keep dropdown selection valid if user edits URL to another provider.
    final effectiveSelectedRemote =
        matchingRemotes.any((r) => r.name == _selectedRemote)
            ? _selectedRemote
            : '';

    final errorMessage = _localValidationError ??
        (_errorResult != null
            ? _localizedErrorMessage(_errorResult!, l10n)
            : null);
    final canOpenInBrowser = preview != null;
    final showConnectCloud = _errorResult?.errorCode == 'no_matching_account' &&
        _errorResult?.provider.addCloudProviderKey != null;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.add_link_rounded, color: colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l10n.openCloudLink,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.openCloudLinkSubtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('open_cloud_link_input'),
                controller: _controller,
                autofocus: widget.initialUrl == null,
                enabled: !_isResolving,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                onChanged: (_) {
                  setState(() {
                    _errorResult = null;
                    _localValidationError = null;
                  });
                },
                onSubmitted: (_) => _resolveLink(),
                decoration: InputDecoration(
                  hintText: l10n.openCloudLinkHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_controller.text.isNotEmpty && !_isResolving)
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          tooltip: l10n.close,
                          onPressed: () {
                            setState(() {
                              _controller.clear();
                              _selectedRemote = '';
                              _errorResult = null;
                              _localValidationError = null;
                            });
                          },
                        ),
                      IconButton(
                        key: const ValueKey('open_cloud_link_paste_button'),
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        tooltip: l10n.pasteFromClipboard,
                        onPressed: _isResolving ? null : _pasteFromClipboard,
                      ),
                    ],
                  ),
                ),
              ),
              if (preview != null && preview.isSupported) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    key: const ValueKey('open_cloud_link_provider_chip'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.getProviderColor(
                        preview.provider.rcloneType ?? '',
                      ).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          AppTheme.getProviderIcon(
                            preview.provider.rcloneType ?? '',
                            context: context,
                          ),
                          size: 14,
                          color: AppTheme.getProviderColor(
                            preview.provider.rcloneType ?? '',
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _providerDisplayName(preview.provider),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.getProviderColor(
                              preview.provider.rcloneType ?? '',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (matchingRemotes.length >= 2) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const ValueKey('open_cloud_link_account_dropdown'),
                  initialValue: effectiveSelectedRemote,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.cloudLinkAccountLabel,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(l10n.cloudLinkAutoDetectAccount),
                    ),
                    for (final r in matchingRemotes)
                      DropdownMenuItem(
                        value: r.name,
                        child: Text(r.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: _isResolving
                      ? null
                      : (val) => setState(() => _selectedRemote = val ?? ''),
                ),
              ],
              if (_isResolving) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        l10n.resolvingCloudLink,
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (errorMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colorScheme.error.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 18,
                            color: colorScheme.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              errorMessage,
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (showConnectCloud || canOpenInBrowser) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (showConnectCloud)
                              FilledButton.tonalIcon(
                                key: const ValueKey(
                                  'open_cloud_link_connect_cloud',
                                ),
                                onPressed: () => _connectMatchingCloud(
                                  _errorResult!.provider,
                                ),
                                icon: const Icon(Icons.add, size: 16),
                                label: Text(l10n.connectCloudAction),
                              ),
                            if (canOpenInBrowser)
                              OutlinedButton.icon(
                                key: const ValueKey(
                                  'open_cloud_link_open_browser',
                                ),
                                onPressed: () =>
                                    _openInBrowser(_controller.text),
                                icon: const Icon(
                                  Icons.open_in_browser_outlined,
                                  size: 16,
                                ),
                                label: Text(l10n.openInBrowser),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('open_cloud_link_submit_button'),
          onPressed: (_isResolving || _controller.text.trim().isEmpty)
              ? null
              : _resolveLink,
          child: Text(l10n.openAction),
        ),
      ],
    );
  }
}
