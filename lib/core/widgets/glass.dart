import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Umrandung mit Farbverlauf.
class OutlinePainter extends CustomPainter {
  const OutlinePainter({
    required this.gradient,
    this.borderRadius = AppTheme.radius,
    this.width = 1,
  });

  final Gradient gradient;
  final BorderRadius borderRadius;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRRect(
      borderRadius.toRRect(area).deflate(width / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = gradient.createShader(area),
    );
  }

  @override
  bool shouldRepaint(OutlinePainter oldDelegate) =>
      oldDelegate.gradient != gradient ||
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.width != width;
}

/// Halbdurchsichtige Fläche. Ohne Weichzeichner, der auf Fernsehgeräten zu
/// viel Leistung kostet.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.outline = AppGradients.outline,
    this.borderRadius = AppTheme.radius,
    this.color = AppColors.glass,
  });

  final Widget child;
  final EdgeInsets padding;
  final Gradient outline;
  final BorderRadius borderRadius;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: OutlinePainter(
      gradient: outline,
      borderRadius: borderRadius,
    ),
    child: ClipRRect(
      borderRadius: borderRadius,
      child: ColoredBox(
        color: color,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

/// Symbol oder Text im Markenverlauf.
class GradientMask extends StatelessWidget {
  const GradientMask({
    super.key,
    required this.child,
    this.gradient = AppGradients.brand,
  });

  /// Muss weiß sein.
  final Widget child;
  final Gradient gradient;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.srcIn,
    shaderCallback: gradient.createShader,
    child: child,
  );
}
