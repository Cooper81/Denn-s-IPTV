import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../data/database/app_database.dart';
import '../../data/download/download_manager.dart';
import 'download_providers.dart';
import 'downloads_screen.dart' show sizeText;

/// Lädt einen Film oder eine Folge herunter und zeigt den Stand.
class DownloadButton extends ConsumerWidget {
  const DownloadButton({
    super.key,
    required this.kind,
    required this.itemId,
    required this.title,
    required this.extension,
    this.subtitle,
    this.image,
    this.thumb,
    this.seriesId,
    this.season,
    this.episode,
    this.label,
    this.compact = false,
  });

  final MediaKind kind;
  final int itemId;
  final String title;
  final String? subtitle;
  final String extension;
  final String? image;
  final String? thumb;
  final int? seriesId;
  final int? season;
  final int? episode;
  final String? label;

  /// Nur das Symbol, zum Beispiel in der Folgenliste.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = this.label ?? tr('Herunterladen');
    final manager = ref.watch(downloadManagerProvider);
    if (manager == null) return const SizedBox();
    return ValueListenableBuilder(
      valueListenable: manager.entries,
      builder: (context, _, _) {
        final entry = manager.find(kind, itemId);
        final done = entry?.isDone ?? false;
        // Die Größe nur vor dem Laden, danach zeigt der Knopf den Stand.
        final size = entry == null
            ? ref
                  .watch(
                    downloadSizeProvider((
                      kind: kind,
                      itemId: itemId,
                      extension: extension,
                    )),
                  )
                  .value
            : null;
        final sizeLabel = size == null || size <= 0 ? null : sizeText(size);
        final text = switch (entry?.state) {
          null => sizeLabel == null ? label : '$label · $sizeLabel',
          DownloadState.done => tr('Heruntergeladen · abspielen'),
          DownloadState.running => tr('Lädt … anhalten'),
          DownloadState.failed => tr('Fehlgeschlagen · wiederholen'),
          _ => tr('Download fortsetzen'),
        };
        final icon = switch (entry?.state) {
          null => Icons.download_rounded,
          DownloadState.done => Icons.download_done_rounded,
          DownloadState.running => Icons.downloading_rounded,
          DownloadState.failed => Icons.error_outline_rounded,
          _ => Icons.download_rounded,
        };
        void onPressed() {
          if (entry == null) {
            unawaited(
              manager.enqueue(
                DownloadManager.newEntry(
                  kind: kind,
                  itemId: itemId,
                  title: title,
                  subtitle: subtitle,
                  extension: extension,
                  seriesId: seriesId,
                  season: season,
                  episode: episode,
                  image: image,
                  thumb: thumb,
                ),
              ),
            );
          } else if (done) {
            unawaited(ref.playDownload(context, entry));
          } else if (entry.state == DownloadState.running) {
            unawaited(manager.pause(entry.key));
          } else {
            unawaited(manager.resume(entry.key));
          }
        }

        return compact
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (sizeLabel != null)
                    Text(
                      sizeLabel,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13,
                      ),
                    ),
                  AppIconButton(
                    icon: icon,
                    label: '$title $subtitle: $text',
                    color: done ? AppColors.cyan : null,
                    onPressed: onPressed,
                  ),
                ],
              )
            : AppButton(label: text, icon: icon, onPressed: onPressed);
      },
    );
  }
}
