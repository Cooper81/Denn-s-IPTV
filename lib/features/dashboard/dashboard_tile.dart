import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/glass.dart';

class DashboardTile extends StatelessWidget {
  const DashboardTile({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle,
    this.colors,
    this.large = false,
    this.autofocus = false,
    this.loading = false,
  });

  final String title;
  final String? subtitle;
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

  @override
  Widget build(BuildContext context) => FocusCard(
    onTap: onTap,
    autofocus: autofocus,
    focusedScale: large ? 1.025 : 1.04,
    borderRadius: const BorderRadius.all(Radius.circular(22)),
    fillOnFocus: !large,
    child: large ? _buildLarge() : _buildSmall(),
  );

  Widget _buildLarge() => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(0, -0.35),
        radius: 0.9,
        colors: [
          (colors?.first ?? AppColors.cyan).withValues(alpha: 0.22),
          Colors.transparent,
        ],
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: GradientMask(
                      gradient: _gradient,
                      child: Icon(icon, size: 72, color: Colors.white),
                    ),
                  ),
                  if (loading)
                    const Positioned(
                      top: 0,
                      right: 0,
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(fit: BoxFit.scaleDown, child: _title(24)),
          if (subtitle case final subtitle?)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                subtitle,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 14,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 90,
              height: 3,
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.all(Radius.circular(2)),
                gradient: _gradient,
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
      ),
    ),
  );

  Widget _buildSmall() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
    child: Row(
      children: [
        GradientMask(
          gradient: _gradient,
          child: Icon(icon, size: 28, color: Colors.white),
        ),
        const SizedBox(width: 14),
        Expanded(child: _title(17)),
      ],
    ),
  );

  Widget _title(double size) => Text(
    title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: Colors.white,
      fontSize: size,
      fontWeight: FontWeight.w800,
      letterSpacing: size > 20 ? 2 : 0.3,
    ),
  );
}
