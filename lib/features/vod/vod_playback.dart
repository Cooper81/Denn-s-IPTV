import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database/app_database.dart';
import '../../data/repositories/user_data_repository.dart';
import '../../data/xtream/xtream_credentials.dart';
import '../../data/xtream/xtream_exception.dart';
import '../../data/xtream/xtream_models.dart';
import '../catalog/catalog_providers.dart';
import '../downloads/download_providers.dart';
import '../player/playback.dart';
import 'episode_title.dart';
import 'vod_providers.dart';

/// Welche Folge als Nächstes dran ist.
class UpNext {
  const UpNext(
    this.episode, {
    this.startAt = Duration.zero,
    this.isFirst = false,
  });

  final XtreamEpisode episode;
  final Duration startAt;

  /// Die Serie wurde noch nicht begonnen oder ist komplett gesehen.
  final bool isFirst;
}

/// Knüpft an die zuletzt gesehene Folge an, `null` ohne Folgen.
UpNext? upNextEpisode(
  XtreamSeriesDetails details,
  Map<int, WatchEntry> progress,
) {
  final episodes = details.seasons.expand((s) => s.episodes).toList();
  if (episodes.isEmpty) return null;
  WatchEntry? latest;
  XtreamEpisode? episode;
  for (final candidate in episodes) {
    final entry = progress[candidate.id];
    if (entry == null) continue;
    if (latest == null || !entry.watchedAt.isBefore(latest.watchedAt)) {
      latest = entry;
      episode = candidate;
    }
  }
  if (latest == null || episode == null) {
    return UpNext(episodes.first, isFirst: true);
  }
  if (!latest.completed) return UpNext(episode, startAt: latest.position);
  final next = details.episodeAfter(episode.id);
  return next == null ? UpNext(episodes.first, isFirst: true) : UpNext(next);
}

WatchedItem _watchedEpisode(
  XtreamEpisode episode, {
  required int seriesId,
  required String seriesTitle,
  required String? image,
}) => WatchedItem.episode(
  itemId: episode.id,
  seriesId: seriesId,
  season: episode.season,
  episode: episode.number,
  title: seriesTitle,
  subtitle: episodeTitle(episode.title, number: episode.number),
  extension: episode.extension,
  image: image,
);

/// Wiedergabe einer Folge, danach folgen alle weiteren der Serie.
PlaybackRequest episodeRequest(
  XtreamCredentials credentials,
  XtreamSeriesDetails details,
  XtreamEpisode episode, {
  required int seriesId,
  required String seriesTitle,
  required String? image,
  Duration startAt = Duration.zero,
}) => PlaybackRequest.episode(
  credentials,
  _watchedEpisode(
    episode,
    seriesId: seriesId,
    seriesTitle: seriesTitle,
    image: image,
  ),
  startAt: startAt,
  next: () {
    final next = details.episodeAfter(episode.id);
    return next == null
        ? null
        : episodeRequest(
            credentials,
            details,
            next,
            seriesId: seriesId,
            seriesTitle: seriesTitle,
            image: image,
          );
  },
);

extension PlayVod on WidgetRef {
  Future<void> playMovie(
    BuildContext context,
    VodItem movie, {
    String? extension,
    Duration startAt = Duration.zero,
  }) async {
    final session = read(currentSessionProvider);
    if (session == null) return;
    final request = await preferDownloads(
      PlaybackRequest.movie(
        session.credentials,
        WatchedItem.movie(
          itemId: movie.id,
          title: movie.title,
          extension: extension ?? movie.extension ?? 'mp4',
          image: movie.image,
        ),
        startAt: startAt,
      ),
    );
    if (!context.mounted) return;
    await read(playbackLauncherProvider)(context, request);
  }

  Future<void> playEpisode(
    BuildContext context,
    VodItem series,
    XtreamSeriesDetails details,
    XtreamEpisode episode, {
    Duration startAt = Duration.zero,
  }) async {
    final session = read(currentSessionProvider);
    if (session == null) return;
    final request = await preferDownloads(
      episodeRequest(
        session.credentials,
        details,
        episode,
        seriesId: series.id,
        seriesTitle: series.title,
        image: series.image,
        startAt: startAt,
      ),
      seriesId: series.id,
    );
    if (!context.mounted) return;
    await read(playbackLauncherProvider)(context, request);
  }

  /// Setzt einen Eintrag aus "Weitersehen" fort.
  Future<void> resume(
    BuildContext context,
    WatchEntry entry, {
    bool fromStart = false,
  }) async {
    final session = read(currentSessionProvider);
    if (session == null) return;
    final item = WatchedItem.fromEntry(entry);
    final position = fromStart ? Duration.zero : entry.position;
    final seriesId = entry.seriesId;
    PlaybackRequest? request;
    if (seriesId == null) {
      request = PlaybackRequest.movie(
        session.credentials,
        item,
        startAt: position,
      );
    } else {
      // Die Folgenliste braucht nur die automatische nächste Folge. Ist sie
      // nicht erreichbar, läuft wenigstens die gespeicherte Folge.
      try {
        final details = await session.catalog.seriesDetails(seriesId);
        final episode = details.seasons
            .expand((season) => season.episodes)
            .where((episode) => episode.id == entry.itemId)
            .firstOrNull;
        if (episode != null) {
          request = episodeRequest(
            session.credentials,
            details,
            episode,
            seriesId: seriesId,
            seriesTitle: entry.title,
            image: entry.image,
            startAt: position,
          );
        }
      } on XtreamException {
        request = null;
      }
      request ??= PlaybackRequest.episode(
        session.credentials,
        item,
        startAt: position,
      );
    }
    final local = await preferDownloads(request, seriesId: seriesId);
    if (!context.mounted) return;
    await read(playbackLauncherProvider)(context, local);
  }
}
