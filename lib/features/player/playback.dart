import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/user_data_repository.dart';
import '../../data/xtream/xtream_credentials.dart';
import '../catalog/catalog_providers.dart';
import '../live/live_providers.dart';
import '../nas/watch_sync.dart';
import 'player_engine.dart';
import 'player_screen.dart';
import 'player_settings.dart';

/// Was der Player abspielen soll.
class PlaybackRequest {
  const PlaybackRequest({
    required this.uri,
    required this.title,
    required this.isLive,
    this.subtitle,
    this.startAt = Duration.zero,
    this.watched,
    this.next,
    this.channel,
    this.zap,
    this.adopted,
    this.onProgress,
    this.onStart,
    this.release,
  });

  PlaybackRequest.live(
    XtreamCredentials credentials,
    Channel channel, {
    EpgProgram? program,
    List<Channel> lineup = const [],
    PlayerEngine? adopted,
    String extension = 'ts',
    EngineRelease? release,
  }) : this(
         adopted: adopted,
         release: release,
         uri: credentials.liveUri(channel.streamId, extension: extension),
         title: channel.name,
         subtitle: program?.title,
         isLive: true,
         channel: channel,
         zap: (step) {
           final index = lineup.indexWhere(
             (other) => other.streamId == channel.streamId,
           );
           if (index < 0 || lineup.length < 2) return null;
           return PlaybackRequest.live(
             credentials,
             lineup[(index + step) % lineup.length],
             lineup: lineup,
             extension: extension,
           );
         },
       );

  /// Die Sendung muss eine Serverzeit haben, siehe `ProgramAccess.hasCatchUp`.
  PlaybackRequest.catchUp(
    XtreamCredentials credentials,
    Channel channel,
    EpgProgram program,
  ) : this(
        uri: credentials.catchUpUri(
          channel.streamId,
          serverStart: program.serverStart!,
          duration: program.stop.difference(program.start),
        ),
        title: program.title,
        subtitle: channel.name,
        isLive: false,
      );

  PlaybackRequest.movie(
    XtreamCredentials credentials,
    WatchedItem item, {
    Duration startAt = Duration.zero,
  }) : this(
         uri: credentials.movieUri(item.itemId, item.extension),
         title: item.title,
         isLive: false,
         startAt: startAt,
         watched: item,
       );

  /// [next] liefert die folgende Folge, erst wenn sie gebraucht wird.
  PlaybackRequest.episode(
    XtreamCredentials credentials,
    WatchedItem item, {
    Duration startAt = Duration.zero,
    PlaybackRequest? Function()? next,
  }) : this(
         uri: credentials.episodeUri(item.itemId, item.extension),
         title: item.title,
         subtitle: item.label,
         isLive: false,
         startAt: startAt,
         watched: item,
         next: next,
       );

  /// Nimmt für Titel aus [sources] (Schlüssel wie "movie:5") deren Adresse,
  /// auch für die folgenden.
  PlaybackRequest withSources(Map<String, Uri> sources) {
    final item = watched;
    final following = next;
    return PlaybackRequest(
      uri:
          (item == null ? null : sources['${item.kind.name}:${item.itemId}']) ??
          uri,
      title: title,
      subtitle: subtitle,
      isLive: isLive,
      startAt: startAt,
      watched: watched,
      next: following == null ? null : () => following()?.withSources(sources),
      channel: channel,
      zap: zap,
      onProgress: onProgress,
    );
  }

  /// Derselbe Titel von vorn.
  PlaybackRequest restarted() => PlaybackRequest(
    uri: uri,
    title: title,
    subtitle: subtitle,
    isLive: isLive,
    watched: watched,
    next: next,
    channel: channel,
    zap: zap,
    onProgress: onProgress,
  );

  /// Enthält die Zugangsdaten und darf nirgends angezeigt werden.
  final Uri uri;
  final String title;
  final String? subtitle;

  /// Live-Streams lassen sich nicht anhalten oder spulen.
  final bool isLive;
  final Duration startAt;

  /// Wofür die Abspielposition gespeichert wird, `null` bei Live und Catch-up.
  final WatchedItem? watched;
  final PlaybackRequest? Function()? next;

  /// Nur bei Live.
  final Channel? channel;

  /// Eine Vorschau, die schon läuft. Der Player übernimmt sie samt Verbindung
  /// und gibt sie am Ende frei.
  final PlayerEngine? adopted;

  /// Liefert den Sender, der in der Liste so viele Plätze weiter steht.
  final PlaybackRequest? Function(int step)? zap;

  /// Bekommt die Abspielposition, für Titel außerhalb des Anbieterkatalogs.
  final void Function(Duration position, Duration duration)? onProgress;

  /// Der Player beginnt mit diesem Titel, etwa nach dem Umschalten.
  final void Function()? onStart;

  /// Beim Verlassen des Players: Wer die laufende Wiedergabe weiterführen
  /// will, etwa die Vorschau der Senderliste, bekommt sie hier samt
  /// Verbindung. `true`, wenn sie übernommen wurde.
  final EngineRelease? release;
}

typedef EngineRelease = bool Function(PlayerEngine engine);

typedef PlaybackLauncher = Future<void> Function(
  BuildContext context,
  PlaybackRequest request,
);

/// Öffnet den Player. Als Provider, damit Tests ohne libmpv auskommen.
final playbackLauncherProvider = Provider<PlaybackLauncher>(
  (ref) => (context, request) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => PlayerScreen(request)),
    );
    // Was gerade gesehen wurde, sehen auch die anderen Geräte.
    unawaited(ref.read(watchSyncProvider).run(force: true));
  },
);

extension PlayChannel on WidgetRef {
  /// Umgeschaltet wird in der Liste, aus der gestartet wurde.
  List<Channel> _lineup() {
    final filter = read(catalogFilterProvider(MediaKind.live)).value;
    if (filter == null) return const [];
    return read(channelsProvider(filter)).value ?? const [];
  }

  Future<void> playLive(
    BuildContext context,
    Channel channel, {
    EpgProgram? program,
    List<Channel>? lineup,
    PlayerEngine? adopted,
    ValueChanged<Channel>? onZap,
    EngineRelease? release,
  }) async {
    final session = read(sessionProvider).value;
    if (session == null) return;
    await read(playbackLauncherProvider)(
      context,
      _reportZaps(
        PlaybackRequest.live(
          session.credentials,
          channel,
          program: program,
          lineup: lineup ?? _lineup(),
          adopted: adopted,
          release: release,
          extension:
              (read(playerSettingsProvider).value ?? const PlayerSettings())
                  .liveFormat
                  .extension,
        ),
        onZap,
      ),
    );
  }

  Future<void> playCatchUp(
    BuildContext context,
    Channel channel,
    EpgProgram program,
  ) async {
    final session = read(sessionProvider).value;
    if (session == null) return;
    await read(playbackLauncherProvider)(
      context,
      PlaybackRequest.catchUp(session.credentials, channel, program),
    );
  }
}

/// Meldet jeden Sender, auf den im Player umgeschaltet wird. Gemeldet wird erst
/// beim Start: Der Player fragt [PlaybackRequest.zap] auch nur zur Probe.
PlaybackRequest _reportZaps(
  PlaybackRequest request,
  ValueChanged<Channel>? onZap,
) {
  final zap = request.zap;
  if (onZap == null || zap == null) return request;
  final channel = request.channel;
  return PlaybackRequest(
    uri: request.uri,
    title: request.title,
    subtitle: request.subtitle,
    isLive: request.isLive,
    startAt: request.startAt,
    watched: request.watched,
    next: request.next,
    channel: channel,
    adopted: request.adopted,
    release: request.release,
    onProgress: request.onProgress,
    onStart: channel == null ? null : () => onZap(channel),
    zap: (step) {
      final other = zap(step);
      return other == null ? null : _reportZaps(other, onZap);
    },
  );
}
