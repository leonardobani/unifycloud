import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n_extension.dart';

/// Reusable single-line text-input dialog that owns and cleanly disposes its
/// [TextEditingController].
class TextPromptDialog extends StatefulWidget {
  const TextPromptDialog({
    super.key,
    required this.title,
    required this.labelText,
    required this.confirmLabel,
    this.initialText = '',
  });

  final String title;
  final String labelText;
  final String confirmLabel;
  final String initialText;

  static Future<String?> show(
    BuildContext context, {
    required String title,
    required String labelText,
    required String confirmLabel,
    String initialText = '',
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => TextPromptDialog(
        title: title,
        labelText: labelText,
        confirmLabel: confirmLabel,
        initialText: initialText,
      ),
    );
  }

  @override
  State<TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<TextPromptDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: widget.labelText,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Reusable destructive confirmation dialog (Delete, Empty Trash, Disconnect,
/// Clear Credentials) with standardized Cancel / red Confirm actions.
class DestructiveConfirmDialog extends StatelessWidget {
  const DestructiveConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.cancelLabel,
    this.confirmButtonKey,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String? cancelLabel;
  final Key? confirmButtonKey;

  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    String? cancelLabel,
    Key? confirmButtonKey,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => DestructiveConfirmDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        confirmButtonKey: confirmButtonKey,
      ),
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel ?? l10n.cancel),
        ),
        FilledButton(
          key: confirmButtonKey,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.red,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}
