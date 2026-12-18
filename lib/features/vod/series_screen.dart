import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/focus_column.dart';
import '../../core/widgets/message_view.dart';
import '../../core/widgets/network_picture.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/user_data_repository.dart';
import '../../data/xtream/xtream_exception.dart';
import '../../data/xtream/xtream_models.dart';
import '../../data/download/download_manager.dart';
import '../../data/download/size_lookup.dart';
import '../downloads/download_button.dart';
import '../downloads/download_providers.dart';
import '../downloads/downloads_screen.dart' show sizeText;
import '../player/resume_dialog.dart';
import 'episode_title.dart';
import 'poster_card.dart';
import 'vod_info.dart';
import 'vod_playback.dart';
import 'vod_providers.dart';

/// Staffeln und Folgen einer Serie.
class SeriesScreen extends ConsumerStatefulWidget {
  const SeriesScreen(this.series, {super.key});

  final VodItem series;

  @override
  ConsumerState<SeriesScreen> createState() => _SeriesScreenState();
}

class _SeriesScreenState extends ConsumerState<SeriesScreen> {
  final _info = FocusColumnController();
  final _episodes = FocusColumnController();

  /// Vom Nutzer gewählte Staffel, sonst zählt die zuletzt gesehene.
  int? _season;

  @override
  void dispose() {
    _info.dispose();
    _episodes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = seriesDetailsProvider(widget.series.id);
    final state = ref.watch(provider);
    final progress = ref.watch(seriesProgressProvider(widget.series.id));
    final details = state.value;
    return AppPage(
      title: widget.series.title,
      backdrop: details?.info.backdrop,
      child: switch (state) {
        AsyncValue(:final error?) => MessageView(
          error is XtreamException
              ? tr(error.message)
              : tr('Die Serie konnte nicht geladen werden.'),
          icon: Icons.error_outline_rounded,
          onRetry: () => ref.invalidate(provider),
        ),
        // Erst mit dem Fortschritt steht fest, welche Folge dran ist.
        _ when details == null || progress.isLoading && !progress.hasValue =>
          const Center(child: CircularProgressIndicator()),
        _ => _buildContent(details, progress.value ?? const {}),
      },
    );
  }

  /// " · ca. 18 GB": Nur die erste Folge wird beim Server erfragt, der Rest
  /// wird nach Laufzeit hochgerechnet, sonst nach Anzahl.
  String _seasonSize(XtreamSeason season) {
    final first = season.episodes.first;
    final bytes = ref
        .watch(
          downloadSizeProvider((
            kind: MediaKind.episode,
            itemId: first.id,
            extension: first.extension,
          )),
        )
        .value;
    if (bytes == null || bytes <= 0) return '';
    return tr(' · ca. {0}', [
      sizeText(
        estimateSeasonBytes(bytes, [
          for (final e in season.episodes) e.duration,
        ]),
      ),
    ]);
  }

  /// Reiht alle Folgen der Staffel ein. Vorhandene bleiben unverändert.
  Future<void> _downloadSeason(XtreamSeason season, VodItem series) async {
    final manager = ref.read(downloadManagerProvider);
    if (manager == null) return;
    for (final episode in season.episodes) {
      await manager.enqueue(
        DownloadManager.newEntry(
          kind: MediaKind.episode,
          itemId: episode.id,
          title: series.title,
          subtitle:
              '${episodeCode(episode.season, episode.number)} '
              '${episodeTitle(episode.title, number: episode.number)}',
          extension: episode.extension,
          image: series.image,
          thumb: episode.image,
          seriesId: series.id,
          season: episode.season,
          episode: episode.number,
        ),
      );
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            tr(
              '{0} Folgen in der Warteschlange. Du findest sie unter „Downloads“.',
              [season.episodes.length],
            ),
          ),
        ),
      );
  }

  Widget _buildContent(
    XtreamSeriesDetails details,
    Map<int, WatchEntry> progress,
  ) {
    final upNext = upNextEpisode(details, progress);
    final number = _season ?? upNext?.episode.season;
    final season =
        details.seasons.where((s) => s.number == number).firstOrNull ??
        details.seasons.firstOrNull;

    Future<void> play(XtreamEpisode episode, Duration position) async {
      final startAt = await askResume(context, position);
      if (startAt == null || !mounted) return;
      await ref.playEpisode(
        context,
        widget.series,
        details,
        episode,
        startAt: startAt,
      );
    }

    final buttons = [
      if (upNext != null)
        AppButton(
          label:
              '${episodeCode(upNext.episode.season, upNext.episode.number)} '
              '${upNext.isFirst ? 'abspielen' : 'weitersehen'}',
          icon: Icons.play_arrow_rounded,
          primary: true,
          autofocus: true,
          onPressed: () => play(upNext.episode, upNext.startAt),
        ),
      FavoriteButton(widget.series),
      if (season != null && season.episodes.length > 1)
        AppButton(
          label: tr('Staffel {0} herunterladen{1}', [
            season.number,
            _seasonSize(season),
          ]),
          icon: Icons.download_for_offline_rounded,
          onPressed: () => unawaited(_downloadSeason(season, widget.series)),
        ),
      if (upNext != null)
        DownloadButton(
          kind: MediaKind.episode,
          itemId: upNext.episode.id,
          title: widget.series.title,
          subtitle:
              '${episodeCode(upNext.episode.season, upNext.episode.number)} '
              '${episodeTitle(upNext.episode.title, number: upNext.episode.number)}',
          extension: upNext.episode.extension,
          image: widget.series.image,
          thumb: upNext.episode.image,
          seriesId: widget.series.id,
          season: upNext.episode.season,
          episode: upNext.episode.number,
          label: tr('{0} herunterladen', [
            episodeCode(upNext.episode.season, upNext.episode.number),
          ]),
        ),
    ];
    final info = [
      VodFacts(item: widget.series, info: details.info),
      const SizedBox(height: 14),
      ...buttons.expand((button) => [button, const SizedBox(height: 10)]),
      VodPlot(title: widget.series.title, info: details.info),
    ];

    final seasons = season == null
        ? const SizedBox()
        : _Seasons(
            details.seasons,
            selected: season.number,
            onSelected: (number) => setState(() => _season = number),
          );
    Widget episode(XtreamEpisode episode) {
      final entry = progress[episode.id];
      return _EpisodeTile(
        episode,
        entry: entry,
        fallbackImage: season?.cover ?? widget.series.image,
        trailing: DownloadButton(
          compact: true,
          kind: MediaKind.episode,
          itemId: episode.id,
          title: widget.series.title,
          subtitle:
              '${episodeCode(episode.season, episode.number)} '
              '${episodeTitle(episode.title, number: episode.number)}',
          extension: episode.extension,
          image: widget.series.image,
          thumb: episode.image,
          seriesId: widget.series.id,
          season: episode.season,
          episode: episode.number,
        ),
        onTap: () => play(
          episode,
          entry != null && entry.isStarted ? entry.position : Duration.zero,
        ),
      );
    }

    final noEpisodes = MessageView(
      tr('Für diese Serie liefert dein Anbieter noch keine Folgen.'),
      icon: Icons.movie_filter_rounded,
    );

    if (MediaQuery.sizeOf(context).width < 600) {
      return CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(8),
            sliver: SliverList.list(
              children: [
                Center(
                  child: ClipRRect(
                    borderRadius: AppTheme.radius,
                    child: NetworkPicture(
                      details.info.image ?? widget.series.image,
                      width: 140,
                      height: 210,
                      fallback: const PosterFallback(),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ...info,
                seasons,
              ],
            ),
          ),
          if (season == null)
            SliverToBoxAdapter(child: noEpisodes)
          else
            SliverFixedExtentList.builder(
              itemExtent: _EpisodeTile.height,
              itemCount: season.episodes.length,
              itemBuilder: (_, index) => episode(season.episodes[index]),
            ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 290,
          child: FocusColumn(
            controller: _info,
            right: _episodes,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: info,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: season == null
              ? noEpisodes
              : FocusColumn(
                  controller: _episodes,
                  left: _info,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      seasons,
                      const SizedBox(height: 4),
                      Expanded(
                        child: _EpisodeList(
                          key: ValueKey(season.number),
                          episodes: season.episodes,
                          start: season.episodes.indexWhere(
                            (e) => e.id == upNext?.episode.id,
                          ),
                          builder: episode,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// Staffelauswahl als waagerechte Leiste.
class _Seasons extends StatelessWidget {
  const _Seasons(
    this.seasons, {
    required this.selected,
    required this.onSelected,
  });

  final List<XtreamSeason> seasons;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 54,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(5),
      child: Row(
        spacing: 8,
        children: [
          for (final season in seasons)
            FocusCard(
              focusedScale: 1.02,
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              color: season.number == selected
                  ? AppColors.accent
                  : AppColors.surfaceHigh,
              onTap: () => onSelected(season.number),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: Text(
                    season.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _EpisodeList extends StatefulWidget {
  const _EpisodeList({
    super.key,
    required this.episodes,
    required this.start,
    required this.builder,
  });

  final List<XtreamEpisode> episodes;

  /// Diese Folge ist beim Öffnen sichtbar, -1 für den Anfang.
  final int start;
  final Widget Function(XtreamEpisode) builder;

  @override
  State<_EpisodeList> createState() => _EpisodeListState();
}

class _EpisodeListState extends State<_EpisodeList> {
  late final _scroll = ScrollController(
    initialScrollOffset: widget.start > 1
        ? (widget.start - 1) * _EpisodeTile.height
        : 0,
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: _scroll,
    itemExtent: _EpisodeTile.height,
    itemCount: widget.episodes.length,
    itemBuilder: (_, index) => ColumnEntry(
      isEntry: index == widget.start,
      child: widget.builder(widget.episodes[index]),
    ),
  );
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile(
    this.episode, {
    required this.entry,
    required this.fallbackImage,
    required this.onTap,
    this.trailing,
  });

  static const height = 92.0;

  /// Zum Beispiel der Download-Knopf neben der Folge.
  final Widget? trailing;

  final XtreamEpisode episode;
  final WatchEntry? entry;
  final String? fallbackImage;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final entry = this.entry;
    final muted = [
      if (episode.duration case final duration?) durationText(duration),
      ?episode.plot?.replaceAll('\n', ' '),
    ].join(' · ');
    final card = FocusCard(
      focusedScale: 1.015,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(8)),
              child: NetworkPicture(
                episode.image ?? fallbackImage,
                width: 116,
                height: 68,
                fallback: const PosterFallback(),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${episode.number}. ${episodeTitle(episode.title, number: episode.number)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (muted.isNotEmpty)
                    Text(
                      muted,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  if (entry != null && entry.isStarted) ...[
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: entry.progress,
                      minHeight: 3,
                      color: AppColors.accentBright,
                      backgroundColor: AppColors.outline,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing case final trailing?) ...[
              const SizedBox(width: 8),
              // Der Fokus soll die Folge betreten, nicht ihren Knopf.
              ColumnEntry(isEntry: false, child: trailing),
            ],
            if (entry?.completed ?? false) ...[
              const SizedBox(width: 12),
              Icon(
                Icons.check_circle_rounded,
                color: AppColors.success,
                semanticLabel: tr('Gesehen'),
              ),
            ],
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: card,
    );
  }
}
