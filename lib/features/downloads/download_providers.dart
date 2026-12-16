import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/cover/cover_lookup.dart';
import '../../data/database/app_database.dart';
import '../../data/download/download_manager.dart';
import '../../data/download/size_lookup.dart';
import '../../data/providers.dart';
import '../../data/repositories/user_data_repository.dart';
import '../catalog/catalog_providers.dart';
import '../player/playback.dart';
import '../player/resume_dialog.dart';
import '../nas/nas_providers.dart';
import 'download_folder.dart';

/// Speicherort der Downloads: der gewählte Ordner oder der Standard.
/// Austauschbar für Tests.
final downloadDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) => () async {
    final custom = await ref.read(customDownloadFolderProvider.future);
    return custom == null ? defaultDownloadDirectory() : Directory(custom);
  },
);

/// Fragt Dateigrößen ab. Austauschbar für Tests.
final sizeLookupProvider = Provider((ref) => SizeLookup());

/// Größe der Datei eines Films oder einer Folge in Bytes oder `null`.
final downloadSizeProvider = FutureProvider.autoDispose
    .family<int?, ({MediaKind kind, int itemId, String extension})>((
      ref,
      item,
    ) async {
      final session = ref.watch(currentSessionProvider);
      if (session == null) return null;
      // Nicht nebenher fragen, während etwas lädt: Viele Anbieter erlauben
      // nur eine Verbindung. Der Knopf zeigt dann keine Größe.
      final manager = ref.read(downloadManagerProvider);
      if (manager != null &&
          manager.entries.value.any((e) => e.state == DownloadState.running)) {
        return null;
      }
      final uri = item.kind == MediaKind.movie
          ? session.credentials.movieUri(item.itemId, item.extension)
          : session.credentials.episodeUri(item.itemId, item.extension);
      return ref
          .watch(sizeLookupProvider)
          .sizeOf('${item.kind.name}:${item.itemId}', uri);
    });

/// Sucht Cover im Internet, wenn der Anbieter keines liefert.
final coverLookupProvider = Provider(
  (ref) => CoverLookup(ref.watch(settingsRepositoryProvider)),
);

/// Das Cover zu einem Titel aus dem Internet oder `null`.
final coverProvider =
    FutureProvider.family<String?, ({String title, bool series})>(
      (ref, query) => ref
          .watch(coverLookupProvider)
          .find(query.title, series: query.series),
    );

/// Der Download-Verwalter des aktiven Profils.
final downloadManagerProvider = Provider<DownloadManager?>((ref) {
  final session = ref.watch(currentSessionProvider);
  if (session == null) return null;
  final manager = DownloadManager(
    settings: ref.watch(settingsRepositoryProvider),
    profileId: session.profileId,
    directory: ref.watch(downloadDirectoryProvider),
    nasTarget: () => ref.read(nasDownloadTargetProvider.future),
    nasClient: (id) => ref.read(nasConnectionsProvider).clientFor(id),
    resolveUri: (entry) => entry.kind == MediaKind.movie
        ? session.credentials.movieUri(entry.itemId, entry.extension)
        : session.credentials.episodeUri(entry.itemId, entry.extension),
  );
  unawaited(manager.load());
  ref.onDispose(manager.dispose);
  return manager;
});

extension DownloadActions on WidgetRef {
  /// Spielt die fertige Datei ab.
  Future<void> playDownload(BuildContext context, DownloadEntry entry) async {
    final manager = read(downloadManagerProvider);
    if (manager == null || !entry.isDone) return;
    final Uri uri;
    if (entry.isOnNas) {
      // Vom NAS über den lokalen Proxy, damit Spulen funktioniert.
      uri = await read(nasProxyProvider)
          .urlFor(entry.nasServerId!, entry.nasPath!);
    } else {
      uri = Uri.file((await manager.fileOf(entry)).path);
    }
    final item = entry.kind == MediaKind.movie
        ? WatchedItem.movie(
            itemId: entry.itemId,
            title: entry.title,
            extension: entry.extension,
            image: entry.image,
          )
        : entry.seriesId == null ||
              entry.season == null ||
              entry.episode == null
        ? null
        : WatchedItem.episode(
            itemId: entry.itemId,
            seriesId: entry.seriesId!,
            season: entry.season!,
            episode: entry.episode!,
            title: entry.title,
            subtitle: entry.subtitle,
            extension: entry.extension,
            image: entry.image,
          );
    final progress = item == null
        ? null
        : await read(currentSessionProvider)?.userData
              .progressOf(item.kind, item.itemId);
    if (!context.mounted) return;
    final startAt = await askResume(
      context,
      progress != null && progress.isStarted
          ? progress.position
          : Duration.zero,
    );
    if (startAt == null || !context.mounted) return;
    await read(playbackLauncherProvider)(
      context,
      PlaybackRequest(
        uri: uri,
        startAt: startAt,
        title: entry.title,
        subtitle: entry.subtitle,
        isLive: false,
        watched: item,
      ),
    );
  }
}
