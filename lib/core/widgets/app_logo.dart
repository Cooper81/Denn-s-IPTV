import 'package:material_ui/material_ui.dart';

import '../constants/app_info.dart';
import 'glass.dart';

/// Das Logo der App, erzeugt von tool/make_branding_test.dart.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/branding/logo.png',
    width: size,
    height: size,
    // In voller Auflösung laden: Beim Verkleinern schon während des Ladens
    // werden feine Kanten sichtbar pixelig.
    filterQuality: FilterQuality.medium,
    semanticLabel: AppInfo.name,
  );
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
