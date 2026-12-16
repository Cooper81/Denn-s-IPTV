import '../../core/l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../favorites/folder_dialogs.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/xtream/xtream_models.dart';
import '../catalog/catalog_providers.dart';
import 'poster_card.dart';
import 'vod_providers.dart';

/// "1 Std. 52 Min."
String durationText(Duration duration) {
  final minutes = duration.inMinutes.remainder(60);
  if (duration.inHours == 0) return tr('{0} Min.', [minutes]);
  return minutes == 0
      ? tr('{0} Std.', [duration.inHours])
      : tr('{0} Std. {1} Min.', [duration.inHours, minutes]);
}

/// "1:12:03" oder "12:03"
String positionText(Duration position) {
  String two(int value) => value.toString().padLeft(2, '0');
  final seconds = two(position.inSeconds.remainder(60));
  final minutes = position.inMinutes.remainder(60);
  return position.inHours > 0
      ? '${position.inHours}:${two(minutes)}:$seconds'
      : '$minutes:$seconds';
}

/// Jahr, Laufzeit, Genre und Bewertung in einer Zeile.
class VodFacts extends StatelessWidget {
  const VodFacts({super.key, required this.item, this.info, this.duration});

  final VodItem item;
  final XtreamInfo? info;
  final Duration? duration;

  @override
  Widget build(BuildContext context) {
    final rating = info?.rating ?? item.rating;
    final year = RegExp(r'\b(19|20)\d{2}\b')
        .firstMatch(info?.releaseDate ?? '')?[0];
    final facts = [
      ?year,
      if (duration case final duration?) durationText(duration),
      ?info?.genre,
      if (rating != null && rating > 0) '${ratingText(rating)}/10',
    ];
    return Text(
      facts.join('  ·  '),
      style: const TextStyle(color: AppColors.textMuted, fontSize: 15),
    );
  }
}

/// Gekürzte Beschreibung, der ganze Text öffnet sich auf Wunsch. So bleibt er
/// auch mit der Fernbedienung lesbar.
class VodPlot extends StatelessWidget {
  const VodPlot({super.key, required this.title, required this.info});

  final String title;
  final XtreamInfo info;

  String get _credits => [
    if (info.director case final director?) tr('Regie: {0}', [director]),
    if (info.cast case final cast?) tr('Besetzung: {0}', [cast]),
  ].join('\n');

  @override
  Widget build(BuildContext context) {
    final plot = info.plot;
    final credits = _credits;
    if (plot == null && credits.isEmpty) return const SizedBox();
    return FocusCard(
      color: Colors.transparent,
      focusedScale: 1.01,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      onTap: () => _showAll(context),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (plot != null)
              Text(
                plot,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, height: 1.4),
              ),
            if (plot != null && credits.isNotEmpty) const SizedBox(height: 8),
            if (credits.isNotEmpty)
              Text(
                credits,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textMuted),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAll(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          child: Text(
            [?info.plot, if (_credits.isNotEmpty) _credits].join('\n\n'),
            style: const TextStyle(height: 1.4),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.all(20),
      actions: [
        AppButton(
          label: tr('Schließen'),
          autofocus: true,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    ),
  );
}

class FavoriteButton extends ConsumerWidget {
  const FavoriteButton(this.item, {super.key});

  final VodItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorite =
        ref.watch(favoriteIdsProvider(item.kind)).value?.contains(item.id) ??
        false;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        AppButton(
          label: favorite ? tr('Favorit entfernen') : tr('Zu Favoriten'),
          icon: favorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          onPressed: () => ref.toggleFavorite(item.kind, item.id),
        ),
        AppButton(
          label: tr('Zu Ordner'),
          icon: Icons.folder_special_rounded,
          onPressed: () => pickFolders(context, item.kind, item.id),
        ),
      ],
    );
  }
}
