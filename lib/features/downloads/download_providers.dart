import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/cover/cover_lookup.dart';
import '../../data/database/app_database.dart';
import '../../data/download/download_manager.dart';
import '../../data/xtream/xtream_models.dart';
import '../../data/xtream/xtream_credentials.dart';
import '../../data/xtream/xtream_client.dart';
import '../../data/download/nfo.dart';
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

/// Verbindungen je NAS-Download, 1 bis 4.
final downloadConnectionsProvider =
    AsyncNotifierProvider<DownloadConnections, int>(DownloadConnections.new);

class DownloadConnections extends AsyncNotifier<int> {
  static const _key = 'download.connections';

  @override
  Future<int> build() async {
    final saved = (await ref.watch(settingsRepositoryProvider).readAll())[_key];
    return (int.tryParse(saved ?? '') ?? 3).clamp(1, 4);
  }

  Future<void> set(int value) async {
    state = AsyncData(value);
    await ref.read(settingsRepositoryProvider).write(_key, '$value');
  }
}

/// Der Download-Verwalter des aktiven Profils.
/// Holt die Beschreibungen beim Anbieter, je Serie nur einmal.
Future<({String? video, String? show})> Function(DownloadEntry) _describer(
  XtreamCredentials credentials,
) {
  final series = <int, Future<XtreamSeriesDetails>>{};
  Future<T> ask<T>(Future<T> Function(XtreamClient client) request) async {
    final client = XtreamClient(credentials);
    try {
      return await request(client);
    } finally {
      client.close();
    }
  }

  Nfo about(XtreamInfo info, String title) => Nfo(
    title: title,
    plot: info.plot,
    genre: info.genre,
    released: info.releaseDate,
    rating: info.rating,
    cast: info.cast,
    director: info.director,
  );

  return (entry) async {
    if (entry.kind == MediaKind.movie && entry.seriesId == null) {
      final json = await ask((c) => c.movieInfo(entry.itemId));
      final nfo = about(XtreamMovieDetails.fromJson(json).info, entry.title);
      return (video: nfo.isEmpty ? null : nfo.toXml('movie'), show: null);
    }
    final id = entry.seriesId;
    if (id == null) return (video: null, show: null);
    final XtreamSeriesDetails details;
    try {
      details = await series.putIfAbsent(
        id,
        () async =>
            XtreamSeriesDetails.fromJson(await ask((c) => c.seriesInfo(id))),
      );
    } on Object {
      series.remove(id);
      rethrow;
    }
    final show = about(details.info, entry.title);
    final episode = details.seasons
        .expand((s) => s.episodes)
        .where((e) => e.id == entry.itemId)
        .firstOrNull;
    final plot = episode?.plot;
    return (
      video: episode == null || plot == null
          ? null
          : Nfo(
              title: episode.title,
              plot: plot,
              season: episode.season,
              episode: episode.number,
            ).toXml('episodedetails'),
      show: show.isEmpty ? null : show.toXml('tvshow'),
    );
  };
}

final downloadManagerProvider = Provider<DownloadManager?>((ref) {
  final session = ref.watch(currentSessionProvider);
  if (session == null) return null;
  final manager = DownloadManager(
    settings: ref.watch(settingsRepositoryProvider),
    profileId: session.profileId,
    directory: ref.watch(downloadDirectoryProvider),
    nasTarget: () => ref.read(nasDownloadTargetProvider.future),
    nasClient: (id) => ref.read(nasConnectionsProvider).clientFor(id),
    connections: () => ref.read(downloadConnectionsProvider.future),
    forgetNas: (id) => ref.read(nasConnectionsProvider).forget(id),
    resolveUri: (entry) => entry.kind == MediaKind.movie
        ? session.credentials.movieUri(entry.itemId, entry.extension)
        : session.credentials.episodeUri(entry.itemId, entry.extension),
    describe: _describer(session.credentials),
  );
  unawaited(manager.load().then((_) => manager.pruneMissing()));
  ref.onDispose(manager.dispose);
  return manager;
});

extension DownloadActions on WidgetRef {
  /// Spielt statt des Streams die heruntergeladene Datei, wenn es eine gibt,
  /// auch bei den folgenden Folgen einer Serie.
  Future<PlaybackRequest> preferDownloads(
    PlaybackRequest request, {
    int? seriesId,
  }) async {
    final manager = read(downloadManagerProvider);
    final watched = request.watched;
    if (manager == null || watched == null) return request;
    final local = <String, Uri>{};
    for (final entry in manager.entries.value) {
      final wanted =
          entry.isDone &&
          (entry.key == '${watched.kind.name}:${watched.itemId}' ||
              (seriesId != null && entry.seriesId == seriesId));
      if (!wanted) continue;
      try {
        if (entry.isOnNas) {
          final client = await read(nasConnectionsProvider)
              .clientFor(entry.nasServerId!)
              .timeout(const Duration(seconds: 4));
          final size = await client
              .sizeOrNull(entry.nasPath!)
              .timeout(const Duration(seconds: 4));
          if (size == null) continue;
          local[entry.key] = await read(nasProxyProvider)
              .urlFor(entry.nasServerId!, entry.nasPath!);
        } else {
          final file = await manager.fileOf(entry);
          if (await file.exists()) local[entry.key] = Uri.file(file.path);
        }
      } on Object {
        // Nicht erreichbar: dann eben der Stream.
      }
    }
    return local.isEmpty ? request : request.withSources(local);
  }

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
