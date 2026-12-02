import 'package:material_ui/material_ui.dart';

/// Reusable M3E text input dialog that owns its [TextEditingController] in a
/// [StatefulWidget] so it is safely disposed only after the pop animation ends.
class SlateTextPromptDialog extends StatefulWidget {
  const SlateTextPromptDialog({
    super.key,
    required this.title,
    required this.confirmLabel,
    this.subtitle,
    this.labelText,
    this.hintText,
    this.suffixText,
    this.initialValue = '',
    this.selectAllOnOpen = false,
    this.obscureText = false,
  });

  final String title;
  final String confirmLabel;
  final String? subtitle;
  final String? labelText;
  final String? hintText;
  final String? suffixText;
  final String initialValue;
  final bool selectAllOnOpen;
  final bool obscureText;

  static Future<String?> show(
    BuildContext context, {
    required String title,
    required String confirmLabel,
    String? subtitle,
    String? labelText,
    String? hintText,
    String? suffixText,
    String initialValue = '',
    bool selectAllOnOpen = false,
    bool obscureText = false,
  }) {
    return showDialog<String?>(
      context: context,
      builder: (_) => SlateTextPromptDialog(
        title: title,
        confirmLabel: confirmLabel,
        subtitle: subtitle,
        labelText: labelText,
        hintText: hintText,
        suffixText: suffixText,
        initialValue: initialValue,
        selectAllOnOpen: selectAllOnOpen,
        obscureText: obscureText,
      ),
    );
  }

  @override
  State<SlateTextPromptDialog> createState() => _SlateTextPromptDialogState();
}

class _SlateTextPromptDialogState extends State<SlateTextPromptDialog> {
  late final TextEditingController _controller;
  late bool _obscured;

  @override
  void initState() {
    super.initState();
    _obscured = widget.obscureText;
    _controller = TextEditingController(text: widget.initialValue);
    if (widget.selectAllOnOpen && widget.initialValue.isNotEmpty) {
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.initialValue.length,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (widget.subtitle != null) ...<Widget>[
            Text(
              widget.subtitle!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _controller,
            autofocus: true,
            obscureText: _obscured,
            decoration: InputDecoration(
              labelText: widget.labelText,
              hintText: widget.hintText,
              suffixText: widget.suffixText,
              suffixIcon: widget.obscureText
                  ? IconButton(
                      icon: Icon(
                        _obscured
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                      ),
                      onPressed: () => setState(() => _obscured = !_obscured),
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
