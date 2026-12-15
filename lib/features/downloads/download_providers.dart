import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database/app_database.dart';
import '../../data/download/download_manager.dart';
import '../../data/providers.dart';
import '../../data/repositories/user_data_repository.dart';
import '../catalog/catalog_providers.dart';
import '../player/playback.dart';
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
      uri = await read(
        nasProxyProvider,
      ).urlFor(entry.nasServerId!, entry.nasPath!);
    } else {
      uri = Uri.file((await manager.fileOf(entry)).path);
    }
    if (!context.mounted) return;
    final item = entry.kind == MediaKind.movie
        ? WatchedItem.movie(
            itemId: entry.itemId,
            title: entry.title,
            extension: entry.extension,
            image: entry.image,
          )
        : entry.seriesId == null || entry.season == null || entry.episode == null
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
    await read(playbackLauncherProvider)(
      context,
      PlaybackRequest(
        uri: uri,
        title: entry.title,
        subtitle: entry.subtitle,
        isLive: false,
        watched: item,
      ),
    );
  }
}
