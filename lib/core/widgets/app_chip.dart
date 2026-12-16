import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'focus_card.dart';

/// Runder Auswahlknopf, zum Beispiel für Reiter. Die Farben entsprechen den
/// Knöpfen der Dialoge: ausgewählt mit Verlauf.
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.selected = false,
    this.big = false,
    this.autofocus = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool selected;

  /// Größer, für die oberste Reihe.
  final bool big;

  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return FocusCard(
      onTap: onPressed,
      autofocus: autofocus,
      focusedScale: 1.05,
      borderRadius: const BorderRadius.all(Radius.circular(30)),
      color: AppColors.surfaceHigh,
      gradient: selected ? AppGradients.button : null,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: big ? 24 : 16,
          vertical: big ? 14 : 9,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: big ? 22 : 18, color: AppColors.text),
              SizedBox(width: big ? 10 : 8),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: big ? 17 : 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
