import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n.dart';
import '../../core/widgets/choice_dialog.dart';
import '../vod/vod_info.dart' show positionText;

/// Fragt bei einem angefangenen Titel, wo es losgehen soll. Liefert die
/// Stelle, bei [position] null direkt den Anfang, und `null` bei Abbruch.
Future<Duration?> askResume(BuildContext context, Duration position) async {
  if (position <= Duration.zero) return Duration.zero;
  final resume = await choose<bool>(
    context,
    title: tr('Wo möchtest du weitermachen?'),
    selected: true,
    options: {
      true: tr('Fortsetzen ab {0}', [positionText(position)]),
      false: tr('Von Anfang'),
    },
  );
  return resume == null ? null : (resume ? position : Duration.zero);
}
