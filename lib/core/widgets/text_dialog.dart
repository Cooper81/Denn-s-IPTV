import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import 'app_button.dart';
import 'app_text_field.dart';

/// Fragt nach einem Text. `null` heißt abgebrochen.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  required IconData icon,
  required String action,
  String initial = '',
  String? hint,
}) => showDialog<String>(
  context: context,
  builder: (context) => _TextDialog(
    title: title,
    label: label,
    icon: icon,
    action: action,
    initial: initial,
    hint: hint,
  ),
);

/// Besitzt den Controller: Er darf erst verschwinden, wenn der Dialog ganz
/// ausgeblendet ist, nicht schon beim Schließen.
class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.label,
    required this.icon,
    required this.action,
    required this.initial,
    this.hint,
  });

  final String title;
  final String label;
  final IconData icon;
  final String action;
  final String initial;
  final String? hint;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: AppTextField(
        controller: _controller,
        label: widget.label,
        hint: widget.hint,
        icon: widget.icon,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: _done,
      ),
    ),
    actionsPadding: const EdgeInsets.all(20),
    actions: [
      AppButton(
        label: tr('Abbrechen'),
        onPressed: () => Navigator.pop(context),
      ),
      AppButton(label: widget.action, primary: true, onPressed: _done),
    ],
  );
}
