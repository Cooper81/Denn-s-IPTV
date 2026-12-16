import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/device.dart';
import '../theme/app_theme.dart';

/// Eingabefeld, das auch mit der Fernbedienung bedienbar ist.
///
/// Hoch/Runter wechseln das Feld statt die Textmarke zu bewegen. Auf dem
/// Fernseher wird das Feld zuerst nur angewählt, die Bildschirmtastatur öffnet
/// sich erst mit OK. Sonst würde sie beim Durchlaufen jedes Feldes aufgehen.
class AppTextField extends ConsumerStatefulWidget {
  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.autofocus = false,
    this.icon,
    this.obscure = false,
    this.enabled = true,
    this.keyboardType,
    this.textInputAction = TextInputAction.next,
    this.validator,
    this.onSubmitted,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool autofocus;
  final IconData? icon;
  final bool obscure;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final FormFieldValidator<String>? validator;

  /// Ersetzt den Sprung zum nächsten Feld.
  final VoidCallback? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  ConsumerState<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends ConsumerState<AppTextField> {
  final _outer = FocusNode(debugLabel: 'AppTextField');
  final _inner = FocusNode(debugLabel: 'AppTextField input');

  @override
  void initState() {
    super.initState();
    // Die Tastatur von Fire OS bleibt stehen, wenn das Feld nur den Fokus
    // verliert.
    _inner.addListener(() {
      if (!_inner.hasFocus && mounted && ref.read(isTvProvider)) {
        _hideKeyboard();
      }
    });
  }

  @override
  void dispose() {
    _outer.dispose();
    _inner.dispose();
    super.dispose();
  }

  void _openKeyboard() {
    if (_inner.hasFocus) {
      // Feld ist noch aktiv, die Tastatur wurde nur mit "Zurück" geschlossen.
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    } else {
      _inner.requestFocus();
    }
  }

  void _hideKeyboard() =>
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');

  /// Schließt die Bildschirmtastatur und wählt das Feld nur noch an.
  void _closeKeyboard() {
    _hideKeyboard();
    _outer.requestFocus();
  }

  void _submit() {
    if (widget.onSubmitted case final onSubmitted?) {
      onSubmitted();
    } else {
      _inner.focusInDirection(TraversalDirection.down);
    }
    if (!ref.read(isTvProvider)) return;
    // Am Fernseher endet mit jeder Taste der Tastatur das Tippen, auch mit
    // ihrem „Zurück“ und auch ohne Treffer. Sie bliebe sonst stehen.
    _hideKeyboard();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _inner.hasFocus) _outer.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isTv = ref.watch(isTvProvider);
    _inner.skipTraversal = isTv;
    final field = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _inner.focusInDirection(TraversalDirection.down),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _inner.focusInDirection(TraversalDirection.up),
      },
      child: ListenableBuilder(
        listenable: _outer,
        builder: (context, _) => TextFormField(
          controller: widget.controller,
          focusNode: _inner,
          autofocus: widget.autofocus && !isTv,
          enabled: widget.enabled,
          obscureText: widget.obscure,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: widget.keyboardType,
          textInputAction: widget.textInputAction,
          validator: widget.validator,
          onChanged: widget.onChanged,
          // Eigene Behandlung, damit der Fokus nicht vorher verloren geht.
          onEditingComplete: _submit,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            prefixIcon: widget.icon == null
                ? null
                : Icon(widget.icon, size: 22),
            enabledBorder: _outer.hasPrimaryFocus
                ? const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide(color: AppColors.cyan, width: 3),
                  )
                : null,
          ),
        ),
      ),
    );
    if (!isTv) return field;

    final detector = FocusableActionDetector(
      focusNode: _outer,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _openKeyboard();
            return null;
          },
        ),
      },
      onFocusChange: (focused) {
        if (focused) Scrollable.ensureVisible(context, alignment: 0.5);
      },
      child: field,
    );
    // Kommt „Zurück“ bei der App an, während getippt wird, endet nur das
    // Tippen, nicht die Seite.
    return ListenableBuilder(
      listenable: _inner,
      builder: (context, child) => PopScope(
        canPop: !_inner.hasFocus,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _closeKeyboard();
        },
        child: child!,
      ),
      child: detector,
    );
  }
}
