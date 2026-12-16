import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../core/widgets/network_picture.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/user_data_repository.dart';
import '../catalog/catalog_providers.dart';
import '../vod/poster_card.dart';
import '../vod/vod_info.dart';
import '../vod/vod_playback.dart';
import '../vod/vod_providers.dart';
import '../vod/vod_screen.dart';

Future<void> openContinueWatching(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const ContinueScreen()),
);

enum _Choice { resume, restart, details, remove }

/// Angefangene Filme und Serien, zuletzt Gesehenes zuerst.
class ContinueScreen extends ConsumerWidget {
  const ContinueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(continueWatchingProvider);
    final items = entries.value;
    return AppPage(
      title: tr('Weitersehen'),
      child: entries.hasError
          ? MessageView(
              tr('Die Liste konnte nicht geladen werden.'),
              icon: Icons.error_outline_rounded,
            )
          : items == null
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
          ? MessageView(
              tr('Hier erscheinen Filme und Serien, die du angefangen hast.'),
              icon: Icons.play_circle_outline_rounded,
            )
          : GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 420,
                mainAxisExtent: 124,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final entry = items[index];
                return _EntryCard(
                  entry,
                  key: ValueKey((entry.kind, entry.itemId)),
                  autofocus: index == 0,
                  onTap: () => _open(context, ref, entry),
                );
              },
            ),
    );
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    WatchEntry entry,
  ) async {
    final choice = await showDialog<_Choice>(
      context: context,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (WatchedItem.fromEntry(entry).label case final label?)
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.textMuted),
                  ),
                const SizedBox(height: 2),
                AppButton(
                  label: entry.isStarted
                      ? tr('Fortsetzen ab {0}', [positionText(entry.position)])
                      : tr('Abspielen'),
                  icon: Icons.play_arrow_rounded,
                  primary: true,
                  autofocus: true,
                  onPressed: () => Navigator.pop(context, _Choice.resume),
                ),
                if (entry.isStarted)
                  AppButton(
                    label: tr('Von Anfang'),
                    icon: Icons.replay_rounded,
                    onPressed: () => Navigator.pop(context, _Choice.restart),
                  ),
                AppButton(
                  label: entry.seriesId == null
                      ? tr('Zum Film')
                      : tr('Zur Serie'),
                  icon: Icons.info_outline_rounded,
                  onPressed: () => Navigator.pop(context, _Choice.details),
                ),
                AppButton(
                  label: tr('Aus Liste entfernen'),
                  icon: Icons.delete_outline_rounded,
                  onPressed: () => Navigator.pop(context, _Choice.remove),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case _Choice.resume:
        unawaited(ref.resume(context, entry));
      case _Choice.restart:
        unawaited(ref.resume(context, entry, fromStart: true));
      case _Choice.details:
        await _openDetails(context, ref, entry);
      case _Choice.remove:
        await ref
            .read(currentSessionProvider)
            ?.userData
            .removeFromContinue(entry);
    }
  }

  Future<void> _openDetails(
    BuildContext context,
    WidgetRef ref,
    WatchEntry entry,
  ) async {
    final catalog = ref.read(currentSessionProvider)?.catalog;
    if (catalog == null) return;
    final seriesId = entry.seriesId;
    final item = seriesId == null
        ? (await catalog.movies(ids: [entry.itemId]))
              .map(VodItem.movie)
              .firstOrNull
        : (await catalog.series(ids: [seriesId]))
              .map(VodItem.series)
              .firstOrNull;
    if (!context.mounted) return;
    if (item == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('„{0}“ gibt es beim Anbieter nicht mehr.', [entry.title]),
          ),
        ),
      );
      return;
    }
    await openVodItem(context, item);
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard(
    this.entry, {
    super.key,
    required this.autofocus,
    required this.onTap,
  });

  final WatchEntry entry;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = WatchedItem.fromEntry(entry).label;
    final left = Duration(milliseconds: entry.durationMs) - entry.position;
    const muted = TextStyle(fontSize: 13, color: AppColors.textMuted);
    return FocusCard(
      autofocus: autofocus,
      focusedScale: 1.02,
      onTap: onTap,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(16),
            ),
            child: NetworkPicture(
              entry.image,
              width: 84,
              height: 124,
              fallback: const PosterFallback(),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: label == null ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (label != null)
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  const SizedBox(height: 10),
                  if (entry.isStarted) ...[
                    LinearProgressIndicator(
                      value: entry.progress,
                      color: AppColors.accentBright,
                      backgroundColor: AppColors.outline,
                    ),
                    const SizedBox(height: 6),
                    Text(tr('Noch {0}', [durationText(left)]), style: muted),
                  ] else
                    Text(tr('Nächste Folge'), style: muted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
