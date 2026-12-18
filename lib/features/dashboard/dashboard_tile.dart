import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/marquee_text.dart';

class DashboardTile extends StatelessWidget {
  const DashboardTile({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle,
    this.detail,
    this.colors,
    this.large = false,
    this.autofocus = false,
    this.loading = false,
  });

  final String title;
  final String? subtitle;

  /// Zweite Zeile darunter, zum Beispiel die Anzahl der Einträge.
  final String? detail;
  final IconData icon;
  final VoidCallback onTap;

  /// Farbverlauf eines großen Kachel. Ohne Angabe die Markenfarben.
  final List<Color>? colors;

  /// Symbol oben, Text darunter, zentriert. Sonst beides in einer Zeile.
  final bool large;
  final bool autofocus;
  final bool loading;

  Gradient get _gradient => LinearGradient(
    colors: colors ?? const [AppColors.cyan, AppColors.violet],
  );

  /// Dünne Kante in der Farbe der Kachel, auch im Ruhezustand.
  Gradient get _edge {
    final base = colors ?? const [AppColors.cyan, AppColors.violet];
    return LinearGradient(
      colors: [for (final c in base) c.withValues(alpha: large ? 0.55 : 0.6)],
    );
  }

  @override
  Widget build(BuildContext context) => FocusCard(
    onTap: onTap,
    autofocus: autofocus,
    focusedScale: large ? 1.025 : 1.04,
    borderRadius: const BorderRadius.all(Radius.circular(22)),
    fillOnFocus: false,
    color: AppColors.surface.withValues(alpha: 0.55),
    outline: _edge,
    child: large ? _buildLarge() : _buildSmall(),
  );

  Widget _buildLarge() {
    final accent = colors?.first ?? AppColors.cyan;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.2),
          radius: 0.8,
          colors: [accent.withValues(alpha: 0.16), Colors.transparent],
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: LayoutBuilder(
                builder: (context, box) => FittedBox(
                  fit: BoxFit.scaleDown,
                  // In hohen, breiten Kacheln wächst der Inhalt mit, in allen
                  // gleich stark.
                  child: Transform.scale(
                    scale: math
                        .min(box.maxHeight / 170, box.maxWidth / 230)
                        .clamp(1.0, 1.5),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            // Leuchten hinter dem Symbol.
                            Icon(
                              icon,
                              size: 56,
                              color: accent.withValues(alpha: 0.9),
                              shadows: [
                                Shadow(
                                  color: accent.withValues(alpha: 0.7),
                                  blurRadius: 28,
                                ),
                              ],
                            ),
                            GradientMask(
                              gradient: _gradient,
                              child: Icon(icon, size: 56, color: Colors.white),
                            ),
                            if (loading)
                              const Positioned(
                                top: 0,
                                right: -26,
                                child: SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          title.toUpperCase(),
                          maxLines: 1,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 4,
                          ),
                        ),
                        if (subtitle case final subtitle?)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              subtitle,
                              maxLines: 1,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 13,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        if (detail case final detail?)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              detail,
                              maxLines: 1,
                              style: TextStyle(
                                color: accent,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Farbige Linie am unteren Rand, an den Enden auslaufend.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FractionallySizedBox(
              widthFactor: 0.6,
              child: SizedBox(
                height: 2.5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        for (final c in colors ?? const [AppColors.cyan]) c,
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSmall() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: _gradient,
            borderRadius: const BorderRadius.all(Radius.circular(10)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: Icon(icon, size: 22, color: Colors.white),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: _title(17),
          ),
        ),
      ],
    ),
  );

  Widget _title(double size) => MarqueeText(
    title,
    maxLines: 1,
    style: TextStyle(
      color: Colors.white,
      fontSize: size,
      fontWeight: FontWeight.w800,
      letterSpacing: size > 20 ? 4 : 0.3,
    ),
  );
}
