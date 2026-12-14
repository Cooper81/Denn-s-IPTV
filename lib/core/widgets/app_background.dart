import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/player/player_settings.dart';
import '../theme/app_theme.dart';

/// Dunkler Verlauf mit einem feinen Liniennetz.
///
/// Steht bewusst still: Eine Animation würde auf schwachen Sticks jedes Bild
/// neu zeichnen. So entsteht der Hintergrund nur einmal.
class AppBackground extends ConsumerWidget {
  const AppBackground({super.key});

  /// Faktor für Schimmer und Punkte je Stufe der Einstellung.
  static const _levels = [0.35, 0.7, 1.0, 1.45, 1.9];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level = ref.watch(
      playerSettingsProvider.select((s) => s.value?.backdropBrightness ?? 2),
    );
    return RepaintBoundary(
      child: CustomPaint(
        painter: _BackgroundPainter(_levels[level]),
        isComplex: true,
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _BackgroundPainter extends CustomPainter {
  const _BackgroundPainter(this.level);

  final double level;

  static const _count = 38;

  /// Lage von 0 bis 1 und Größe der Punkte. Der feste Startwert sorgt auf
  /// jeder Seite für dasselbe Muster.
  static final List<(double x, double y, double size)> _points = () {
    final random = math.Random(11);
    return [
      for (var i = 0; i < _count; i++)
        (random.nextDouble(), random.nextDouble(), random.nextDouble()),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    void glow(Alignment center, double radius, Color color) =>
        canvas.drawRect(
          area,
          Paint()
            ..shader = RadialGradient(
              center: center,
              radius: radius,
              colors: [
                color.withValues(alpha: (color.a * level).clamp(0, 1)),
                color.withValues(alpha: 0),
              ],
            ).createShader(area),
        );

    canvas.drawRect(area, Paint()..color = AppColors.background);
    glow(Alignment.bottomLeft, 1.1, const Color(0xFF0B2E36));
    glow(Alignment.topRight, 1.1, const Color(0xFF261B4B));
    glow(const Alignment(0.4, 1.1), 0.6, const Color(0x991F0A22));

    final positions = [
      for (final (x, y, _) in _points) Offset(x * size.width, y * size.height),
    ];
    final reach = math.min(size.longestSide * 0.16, 260.0);
    for (var i = 0; i < positions.length; i++) {
      for (var j = i + 1; j < positions.length; j++) {
        final distance = (positions[i] - positions[j]).distance;
        if (distance > reach) continue;
        canvas.drawLine(
          positions[i],
          positions[j],
          Paint()
            ..color = AppColors.cyan.withValues(
              alpha: (0.16 * level * (1 - distance / reach)).clamp(0, 1),
            ),
        );
      }
    }
    for (final (i, position) in positions.indexed) {
      final radius = 1.2 + _points[i].$3 * 2.2;
      canvas
        ..drawCircle(
          position,
          radius * 3,
          Paint()
            ..color = AppColors.cyan.withValues(
              alpha: (0.12 * level).clamp(0, 1),
            ),
        )
        ..drawCircle(
          position,
          radius,
          Paint()
            ..color = const Color(0xFFA5E8F2).withValues(
              alpha: (0.45 * level).clamp(0, 1),
            ),
        );
    }
  }

  @override
  bool shouldRepaint(_BackgroundPainter oldDelegate) =>
      oldDelegate.level != level;
}
