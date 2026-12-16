import '../l10n/l10n.dart';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'focus_card.dart';
import 'glass.dart';

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.danger = false,
    this.busy = false,
    this.autofocus = false,
    this.focusNode,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool danger;

  /// Zeigt einen Ladekreis. Der Knopf behält dabei den Fokus, reagiert aber
  /// nicht, sonst verlöre die Fernbedienung ihre Position.
  final bool busy;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppColors.error : AppColors.text;
    return FocusCard(
      onTap: busy ? () {} : onPressed,
      autofocus: autofocus,
      focusNode: focusNode,
      borderRadius: const BorderRadius.all(Radius.circular(26)),
      color: AppColors.surfaceHigh,
      gradient: primary ? AppGradients.button : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy)
              const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            else if (icon != null)
              Icon(icon, size: 20, color: color),
            if (busy || icon != null) const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Runder Symbolknopf, [label] dient als Tooltip und für Screenreader.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
    this.bordered = false,
    this.gradient,
    this.accent,
    this.focusNode,
    this.onHighlight,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  /// Mit Fläche und Kante, zum Beispiel in Kopfzeilen und im Player.
  final bool bordered;
  final Gradient? gradient;

  /// Farbpaar wie bei den Kacheln der Startseite: Kante und Symbol leuchten
  /// darin.
  final List<Color>? accent;
  final FocusNode? focusNode;
  final VoidCallback? onHighlight;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: FocusCard(
      onTap: onPressed,
      semanticLabel: label,
      focusNode: focusNode,
      onHighlight: onHighlight,
      gradient: gradient,
      borderRadius: const BorderRadius.all(Radius.circular(32)),
      color: bordered ? const Color(0x99181A2B) : Colors.transparent,
      focusedScale: 1.1,
      outline: accent == null
          ? null
          : LinearGradient(
              colors: [for (final c in accent!) c.withValues(alpha: 0.7)],
            ),
      child: Padding(
        padding: EdgeInsets.all(gradient == null ? 9 : 13),
        child: accent == null
            ? Icon(icon, size: 24, color: color)
            : GradientMask(
                gradient: LinearGradient(colors: accent!),
                child: Icon(icon, size: 24, color: Colors.white),
              ),
      ),
    ),
  );
}

/// Sicherheitsabfrage. "Abbrechen" ist vorausgewählt.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actionsPadding: const EdgeInsets.all(20),
      actions: [
        AppButton(
          label: tr('Abbrechen'),
          autofocus: true,
          onPressed: () => Navigator.pop(context, false),
        ),
        AppButton(
          label: action,
          danger: true,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    ),
  );
  return result ?? false;
}
