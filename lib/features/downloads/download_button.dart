import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/app_button.dart';
import '../../data/database/app_database.dart';
import '../../data/download/download_manager.dart';
import 'download_providers.dart';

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
    this.seriesId,
    this.season,
    this.episode,
    this.label = 'Herunterladen',
  });

  final MediaKind kind;
  final int itemId;
  final String title;
  final String? subtitle;
  final String extension;
  final String? image;
  final int? seriesId;
  final int? season;
  final int? episode;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(downloadManagerProvider);
    if (manager == null) return const SizedBox();
    return ValueListenableBuilder(
      valueListenable: manager.entries,
      builder: (context, _, _) {
        final entry = manager.find(kind, itemId);
        final done = entry?.isDone ?? false;
        return AppButton(
          label: switch (entry?.state) {
            null => label,
            DownloadState.done => 'Heruntergeladen · abspielen',
            DownloadState.running => 'Lädt … anhalten',
            DownloadState.failed => 'Fehlgeschlagen · wiederholen',
            _ => 'Download fortsetzen',
          },
          icon: done
              ? Icons.download_done_rounded
              : Icons.download_rounded,
          onPressed: () {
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
          },
        );
      },
    );
  }
}
