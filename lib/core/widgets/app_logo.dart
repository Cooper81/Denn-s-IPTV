import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../constants/app_info.dart';
import '../theme/app_theme.dart';
import 'glass.dart';

/// Sechseck mit drei Streifen.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: const _LogoPainter(),
    isComplex: true,
  );
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = size.center(Offset.zero);
    final hexagon = Path()
      ..addPolygon([
        for (var i = 0; i < 6; i++)
          center +
              Offset.fromDirection(math.pi / 3 * i - math.pi / 2, s * 0.44),
      ], true);
    final stripes = Path();
    for (final x in const [-0.14, 0.0, 0.14]) {
      stripes
        ..moveTo(center.dx + s * (x + 0.06), center.dy - s * 0.19)
        ..lineTo(center.dx + s * (x - 0.06), center.dy + s * 0.19);
    }
    final shader = AppGradients.brand.createShader(Offset.zero & size);
    Paint stroke(double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = s * width
      ..shader = shader;
    canvas
      ..drawPath(
        hexagon,
        Paint()
          ..color = AppColors.violet.withValues(alpha: 0.4)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.08),
      )
      ..drawPath(hexagon, Paint()..color = AppColors.background)
      ..drawPath(hexagon, stroke(0.05))
      ..drawPath(stripes, stroke(0.065));
  }

  @override
  bool shouldRepaint(_LogoPainter oldDelegate) => false;
}

/// Name der App als Schriftzug.
class AppWordmark extends StatelessWidget {
  const AppWordmark({super.key, this.size = 22});

  final double size;

  @override
  Widget build(BuildContext context) {
    final split = AppInfo.name.lastIndexOf(' ');
    TextStyle style(FontWeight weight) => TextStyle(
      color: Colors.white,
      fontSize: size,
      height: 1.2,
      letterSpacing: size * 0.09,
      fontWeight: weight,
    );
    return Semantics(
      label: AppInfo.name,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              AppInfo.name.substring(0, split).toUpperCase(),
              style: style(FontWeight.w900),
            ),
            SizedBox(width: size * 0.25),
            GradientMask(
              child: Text(
                AppInfo.name.substring(split + 1),
                style: style(FontWeight.w300),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
