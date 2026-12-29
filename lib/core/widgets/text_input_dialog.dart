import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';

class TextInputDialog extends StatefulWidget {
  const TextInputDialog({
    super.key,
    required this.title,
    required this.confirmLabel,
    this.hintText,
    this.maxLines = 8,
    this.minLines = 1,
    this.fieldKey,
    this.confirmButtonKey,
  });

  final String title;
  final String confirmLabel;
  final String? hintText;
  final int maxLines;
  final int minLines;
  final Key? fieldKey;
  final Key? confirmButtonKey;

  static Future<String?> show(
    BuildContext context, {
    required String title,
    required String confirmLabel,
    String? hintText,
    int maxLines = 8,
    int minLines = 1,
    Key? fieldKey,
    Key? confirmButtonKey,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => TextInputDialog(
        title: title,
        confirmLabel: confirmLabel,
        hintText: hintText,
        maxLines: maxLines,
        minLines: minLines,
        fieldKey: fieldKey,
        confirmButtonKey: confirmButtonKey,
      ),
    );
  }

  @override
  State<TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<TextInputDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: widget.fieldKey,
        controller: _controller,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        decoration: InputDecoration(
          hintText: widget.hintText,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(
          key: widget.confirmButtonKey,
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
