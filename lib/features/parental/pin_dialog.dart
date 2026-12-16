import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/providers.dart';
import '../../data/repositories/pin_repository.dart';
import '../catalog/catalog_providers.dart';

/// Ob eine PIN eingerichtet ist.
final hasPinProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(pinRepositoryProvider).isSet,
);

/// Fragt die PIN ab. Ohne eingerichtete PIN gilt der Zugang als erlaubt.
Future<bool> askPin(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await container.read(pinRepositoryProvider).isSet) return true;
  if (!context.mounted) return false;
  return await showDialog<bool>(
        context: context,
        builder: (_) => const _PinDialog(create: false),
      ) ??
      false;
}

/// Legt eine neue PIN fest. Liefert `false` bei Abbruch.
Future<bool> createPin(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final done =
      await showDialog<bool>(
        context: context,
        builder: (_) => const _PinDialog(create: true),
      ) ??
      false;
  container.invalidate(hasPinProvider);
  return done;
}

/// Bremst das Durchprobieren, auch wenn der Dialog neu geöffnet wird.
class PinAttempts {
  static const _limit = 5;
  static const _pause = Duration(seconds: 30);

  int _failed = 0;
  DateTime? _blockedUntil;

  bool get isBlocked => _blockedUntil?.isAfter(DateTime.now()) ?? false;

  void fail() {
    if (++_failed < _limit) return;
    _failed = 0;
    _blockedUntil = DateTime.now().add(_pause);
  }

  void succeed() => _failed = 0;
}

final pinAttemptsProvider = Provider((ref) => PinAttempts());

const _blockedText = 'Zu viele Versuche. Warte 30 Sekunden.';

class _PinDialog extends ConsumerStatefulWidget {
  const _PinDialog({required this.create});

  final bool create;

  @override
  ConsumerState<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends ConsumerState<_PinDialog> {
  String _pin = '';

  /// Erste Eingabe beim Festlegen, danach folgt die Wiederholung.
  String? _first;
  String? _error;
  bool _busy = false;

  String get _title => !widget.create
      ? tr('PIN eingeben')
      : _first == null
      ? tr('Neue PIN festlegen')
      : tr('PIN wiederholen');

  void _add(int digit) {
    if (_busy || _pin.length >= PinRepository.length) return;
    setState(() {
      _pin += '$digit';
      _error = null;
    });
    if (_pin.length == PinRepository.length) unawaited(_submit(_pin));
  }

  void _removeLast() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  void _restart(String? error) => setState(() {
    _pin = '';
    _busy = false;
    _error = error;
  });

  Future<void> _submit(String pin) async {
    final repository = ref.read(pinRepositoryProvider);
    if (widget.create) {
      if (_first == null) {
        _first = pin;
        _restart(null);
      } else if (_first != pin) {
        _first = null;
        _restart(tr('Die Eingaben sind nicht gleich.'));
      } else {
        _busy = true;
        await repository.set(pin);
        if (mounted) Navigator.pop(context, true);
      }
      return;
    }
    final attempts = ref.read(pinAttemptsProvider);
    if (attempts.isBlocked) {
      _restart(tr(_blockedText));
      return;
    }
    _busy = true;
    final correct = await repository.verify(pin);
    if (!mounted) return;
    if (correct) {
      attempts.succeed();
      Navigator.pop(context, true);
    } else {
      attempts.fail();
      _restart(tr('Falsche PIN'));
    }
  }

  /// Wer das Passwort des Zugangs kennt, darf die PIN neu festlegen.
  Future<void> _forgotten() async {
    final allowed = await showDialog<bool>(
      context: context,
      builder: (_) => const _PasswordDialog(),
    );
    if (allowed != true || !mounted) return;
    if (await createPin(context) && mounted) Navigator.pop(context, true);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _removeLast();
      return KeyEventResult.handled;
    }
    final digit = int.tryParse(
      event.logicalKey.keyLabel.replaceFirst('Numpad ', ''),
    );
    if (digit == null || digit > 9) return KeyEventResult.ignored;
    _add(digit);
    return KeyEventResult.handled;
  }

  Widget _key(Widget child, VoidCallback onTap, {bool autofocus = false}) =>
      Expanded(
        child: FocusCard(
          autofocus: autofocus,
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          color: AppColors.surfaceHigh,
          child: SizedBox(height: 44, child: Center(child: child)),
        ),
      );

  Widget _digit(int value) => _key(
    Text(
      '$value',
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
    ),
    () => _add(value),
    autofocus: value == 5,
  );

  @override
  Widget build(BuildContext context) => Dialog(
    child: Focus(
      onKeyEvent: _onKey,
      canRequestFocus: false,
      skipTraversal: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text(
                _title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Semantics(
                label: tr('{0} von {1} Ziffern', [
                  _pin.length,
                  PinRepository.length,
                ]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 14,
                    children: [
                      for (var i = 0; i < PinRepository.length; i++)
                        Icon(
                          i < _pin.length
                              ? Icons.circle
                              : Icons.circle_outlined,
                          size: 16,
                          color: AppColors.accentBright,
                        ),
                    ],
                  ),
                ),
              ),
              // Feste Höhe, damit die Tasten nicht springen.
              SizedBox(
                height: 20,
                child: Text(
                  _error ?? '',
                  maxLines: 1,
                  style: const TextStyle(color: AppColors.error, fontSize: 13),
                ),
              ),
              for (final row in const [
                [1, 2, 3],
                [4, 5, 6],
                [7, 8, 9],
              ])
                Row(
                  spacing: 8,
                  children: [for (final value in row) _digit(value)],
                ),
              Row(
                spacing: 8,
                children: [
                  _key(
                    Icon(Icons.close_rounded, semanticLabel: tr('Abbrechen')),
                    () => Navigator.pop(context, false),
                  ),
                  _digit(0),
                  _key(
                    Icon(
                      Icons.backspace_outlined,
                      size: 20,
                      semanticLabel: tr('Ziffer löschen'),
                    ),
                    _removeLast,
                  ),
                ],
              ),
              if (!widget.create)
                AppButton(label: tr('PIN vergessen?'), onPressed: _forgotten),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PasswordDialog extends ConsumerStatefulWidget {
  const _PasswordDialog();

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _check() {
    final attempts = ref.read(pinAttemptsProvider);
    final expected = ref.read(currentSessionProvider)?.credentials.password;
    if (attempts.isBlocked) {
      setState(() => _error = tr(_blockedText));
    } else if (_password.text == expected) {
      attempts.succeed();
      Navigator.pop(context, true);
    } else {
      attempts.fail();
      setState(() => _error = tr('Das Passwort stimmt nicht.'));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('PIN vergessen')),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(
              tr(
                'Gib das Passwort deines IPTV-Zugangs ein. Danach kannst du eine neue PIN festlegen.',
              ),
            ),
            AppTextField(
              controller: _password,
              label: tr('Passwort'),
              obscure: true,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: _check,
            ),
            if (_error case final error?)
              Text(error, style: const TextStyle(color: AppColors.error)),
          ],
        ),
      ),
    ),
    actionsPadding: const EdgeInsets.all(20),
    actionsOverflowButtonSpacing: 12,
    actions: [
      AppButton(
        label: tr('Abbrechen'),
        onPressed: () => Navigator.pop(context, false),
      ),
      AppButton(label: tr('Weiter'), primary: true, onPressed: _check),
    ],
  );
}
