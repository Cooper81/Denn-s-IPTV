import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'focus_card.dart';

/// Runder Auswahlknopf, zum Beispiel für Reiter und Ziele. Ausgewählt ist er
/// mintgrün gefüllt.
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.selected = false,
    this.big = false,
    this.outlined = false,
    this.autofocus = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool selected;

  /// Größer, für die oberste Reihe.
  final bool big;

  /// Nur Kante, ohne Fläche. Für Einträge, die etwas öffnen.
  final bool outlined;
  final bool autofocus;

  static const _fill = LinearGradient(colors: [AppColors.mint, AppColors.mint]);
  static const _edge = LinearGradient(
    colors: [Color(0x66FFFFFF), Color(0x66FFFFFF)],
  );

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.onMint : AppColors.text;
    return FocusCard(
      onTap: onPressed,
      autofocus: autofocus,
      focusedScale: 1.05,
      borderRadius: const BorderRadius.all(Radius.circular(30)),
      color: outlined ? Colors.transparent : AppColors.surfaceHigh,
      gradient: selected ? _fill : null,
      outline: outlined ? _edge : null,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: big ? 24 : 16,
          vertical: big ? 14 : 9,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: big ? 22 : 18,
                color: selected || !outlined ? color : AppColors.mint,
              ),
              SizedBox(width: big ? 10 : 8),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected || !outlined ? color : AppColors.mint,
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
