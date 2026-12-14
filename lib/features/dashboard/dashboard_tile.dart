import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/focus_card.dart';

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
  final List<Color>? colors;

  /// Symbol oben, Text unten. Sonst beides in einer Zeile.
  final bool large;
  final bool autofocus;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return FocusCard(
      onTap: onTap,
      autofocus: autofocus,
      focusedScale: large ? 1.025 : 1.04,
      gradient: colors == null
          ? null
          : LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors!,
            ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 20, vertical: large ? 16 : 8),
        child: large ? _buildLarge() : _buildSmall(),
      ),
    );
  }

  Widget _buildLarge() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: FittedBox(
                alignment: Alignment.topLeft,
                fit: BoxFit.scaleDown,
                child: Icon(icon, size: 56, color: Colors.white),
              ),
            ),
            if (loading)
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      _title(24),
      if (subtitle case final subtitle?)
        Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.9),
            fontSize: 14,
          ),
        ),
    ],
  );

  Widget _buildSmall() => Row(
    children: [
      Icon(icon, size: 28, color: AppColors.accentBright),
      const SizedBox(width: 14),
      Expanded(child: _title(17)),
    ],
  );

  Widget _title(double size) => Text(
    title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: Colors.white,
      fontSize: size,
      fontWeight: FontWeight.w700,
    ),
  );
}
