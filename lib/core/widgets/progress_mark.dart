import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../theme/app_theme.dart';

/// Häkchen für Gesehenes, sonst der Fortschritt in Prozent. Sitzt in der Ecke
/// eines Covers.
class ProgressMark extends StatelessWidget {
  const ProgressMark({super.key, this.percent});

  /// 1 bis 99, `null` heißt gesehen.
  final int? percent;

  /// Für ein Video: gesehen, Prozent oder `null`, wenn noch nichts gesehen ist.
  static Widget? of({required bool watched, int? percent}) {
    if (watched) return const ProgressMark();
    return percent == null ? null : ProgressMark(percent: percent);
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: percent == null
          ? Icon(
              Icons.check_circle_rounded,
              size: 18,
              color: AppColors.success,
              semanticLabel: tr('Gesehen'),
            )
          : Text(
              '$percent %',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
    ),
  );
}
