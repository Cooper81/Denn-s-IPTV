import '../../core/l10n/l10n.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_chip.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../core/widgets/network_picture.dart';
import '../../core/widgets/progress_mark.dart';
import '../catalog/catalog_providers.dart' show currentSessionProvider;
import '../../data/database/app_database.dart';
import '../../data/download/download_manager.dart';
import '../nas/watch_sync.dart';
import '../recordings/recordings_screen.dart';
import '../vod/poster_card.dart' show PosterFallback;
import 'download_providers.dart';
import '../../core/widgets/highlight.dart';
import '../../core/widgets/marquee_text.dart';

Future<void> openDownloads(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const DownloadsScreen()),
);

String sizeText(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = unit < 2 ? value.round().toString() : value.toStringAsFixed(1);
  return '${appLanguage == 'de' ? text.replaceAll('.', ',') : text} ${units[unit]}';
}

enum _Category { recordings, movies, series }

/// Was von den Filmen und Folgen schon gesehen wurde, mit Art und Nummer als
/// Schlüssel. Das Abspielen von Downloads speichert den Stand dort.
final _watchedProvider = StreamProvider.autoDispose<Map<String, WatchEntry>>((
  ref,
) {
  final data = ref.watch(currentSessionProvider)?.userData;
  if (data == null) return Stream.value(const {});
  return data.watchAllProgress().map(
    (all) => {for (final e in all) '${e.kind.name}:${e.itemId}': e},
  );
});

/// Gesehen oder Prozent für einen Eintrag, `null`, wenn noch nichts gesehen ist.
Widget? _watchMark(WatchEntry? watched) {
  if (watched == null) return null;
  final done = watched.completed;
  final percent = watched.durationMs <= 0 || watched.positionMs <= 0
      ? null
      : (watched.positionMs * 100 / watched.durationMs).round().clamp(1, 99);
  return ProgressMark.of(watched: done, percent: percent);
}

String _watchKey(DownloadEntry e) =>
    '${(e.kind == MediaKind.movie ? MediaKind.movie : MediaKind.episode).name}:${e.itemId}';

class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  bool _nas = false;
  _Category _category = _Category.movies;

  @override
  void initState() {
    super.initState();
    // Inzwischen gelöschte Dateien verschwinden aus der Liste.
    unawaited(ref.read(downloadManagerProvider)?.pruneMissing());
    // Was auf anderen Geräten gesehen wurde, steht gleich hier.
    unawaited(ref.read(watchSyncProvider).run());
  }

  bool _fits(DownloadEntry e) {
    final isSeries = e.kind == MediaKind.series || e.seriesId != null;
    return e.isOnServer == _nas &&
        (_category == _Category.series ? isSeries : !isSeries);
  }

  Widget _list(DownloadManager? manager) {
    if (_category == _Category.recordings) {
      return RecordingsList(key: ValueKey(_nas), autofocus: false, onNas: _nas);
    }
    if (manager == null) return const SizedBox();
    return ValueListenableBuilder(
      valueListenable: manager.entries,
      builder: (context, all, _) {
        final entries = all.where(_fits).toList();
        if (entries.isEmpty) {
          return MessageView(
            _nas
                ? tr(
                    'Noch nichts auf dem NAS. Wähle in den Einstellungen ein NAS als Ziel und lade dann einen Film oder eine Folge herunter.',
                  )
                : tr(
                    'Noch keine Downloads. Du findest „Herunterladen“ auf der Seite eines Films oder einer Serie.',
                  ),
            icon: Icons.download_for_offline_rounded,
          );
        }
        // Serien erscheinen als je ein Ordner, die Staffeln liegen darin.
        final shows = <String, List<DownloadEntry>>{};
        if (_category == _Category.series) {
          for (final entry in entries) {
            (shows[_showOf(entry)] ??= []).add(entry);
          }
        }
        final folders = shows.entries.toList();
        return _PosterGrid(
          count: _category == _Category.series
              ? folders.length
              : entries.length,
          itemBuilder: (context, index) => _category == _Category.series
              ? _SeriesTile(
                  folders[index].value,
                  manager: manager,
                  key: ValueKey(folders[index].key),
                  onOpen: () => unawaited(
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            _SeriesDownloads(folders[index].key, onNas: _nas),
                      ),
                    ),
                  ),
                )
              : _DownloadTile(
                  entries[index],
                  manager: manager,
                  key: ValueKey(entries[index].key),
                ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(downloadManagerProvider);
    return AppPage(
      title: 'Downloads',
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    AppChip(
                      label: tr('Lokal'),
                      icon: Icons.smartphone_rounded,
                      big: true,
                      selected: !_nas,
                      autofocus: true,
                      onPressed: () => setState(() => _nas = false),
                    ),
                    AppChip(
                      label: 'NAS',
                      icon: Icons.dns_rounded,
                      big: true,
                      selected: _nas,
                      onPressed: () => setState(() => _nas = true),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (category, label, icon) in [
                      (
                        _Category.recordings,
                        tr('Aufnahmen'),
                        Icons.fiber_manual_record_rounded,
                      ),
                      (_Category.movies, tr('Filme'), Icons.movie_rounded),
                      (_Category.series, tr('Serien'), Icons.tv_rounded),
                    ])
                      AppChip(
                        label: label,
                        icon: icon,
                        selected: _category == category,
                        onPressed: () => setState(() => _category = category),
                      ),
                  ],
                ),
              ),
              Expanded(child: _list(manager)),
            ],
          ),
        ),
      ),
    );
  }
}

String _showOf(DownloadEntry entry) =>
    entry.seriesId?.toString() ?? entry.title;

/// Cover nebeneinander wie in der Filmliste.
class _PosterGrid extends StatelessWidget {
  const _PosterGrid({
    super.key,
    required this.count,
    required this.itemBuilder,
    this.wide = false,
  });

  /// Querformat für die Bilder der Folgen statt Hochformat für Cover.
  final bool wide;
  final int count;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      const padding = 8.0;
      final width = constraints.maxWidth - 2 * padding;
      final columns = (width / (wide ? 250 : 150)).ceil().clamp(2, 12);
      final itemWidth = (width - (columns - 1) * gap) / columns;
      return GridView.builder(
        padding: const EdgeInsets.all(padding),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          mainAxisExtent:
              itemWidth * (wide ? 9 / 16 : 1.5) + _DownloadTile.titleHeight,
        ),
        itemCount: count,
        itemBuilder: itemBuilder,
      );
    },
  );
}

/// Der Ordner einer Serie mit allen heruntergeladenen Folgen.
class _SeriesTile extends ConsumerWidget {
  const _SeriesTile(
    this.episodes, {
    super.key,
    required this.manager,
    required this.onOpen,
  });

  final List<DownloadEntry> episodes;
  final DownloadManager manager;
  final VoidCallback onOpen;

  Future<void> _delete(BuildContext context) async {
    final sure = await confirm(
      context,
      title: tr('„{0}“ löschen?', [episodes.first.title]),
      message: tr('Alle {0} Folgen werden entfernt.', [episodes.length]),
      action: tr('Löschen'),
    );
    if (!sure) return;
    for (final episode in episodes) {
      await manager.remove(episode.key);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = episodes.first;
    final done = episodes.where((e) => e.isDone).length;
    // Wie viele der Folgen schon gesehen sind.
    final watched = ref.watch(_watchedProvider).value ?? const {};
    final seen = episodes
        .where((e) => watched[_watchKey(e)]?.completed ?? false)
        .length;
    final seriesMark = seen == 0
        ? null
        : ProgressMark.of(
            watched: seen >= episodes.length,
            percent: (seen * 100 / episodes.length).round().clamp(1, 99),
          );
    // Ein fertiges Bild liegt auch ohne Internet vor.
    final cover = episodes.where((e) => e.isDone).firstOrNull ?? first;
    final count = done == episodes.length
        ? tr('{0} Folgen', [episodes.length])
        : tr('{0} von {1} Folgen', [done, episodes.length]);
    return HighlightScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: FocusCard(
              onTap: onOpen,
              semanticLabel: '${first.title}, $count',
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(10)),
                child: LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    fit: StackFit.expand,
                    children: [
                      _Cover(
                        cover,
                        series: true,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                      ),
                      if (seriesMark != null)
                        Positioned(top: 6, left: 6, child: seriesMark),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            color: Color(0xB3000000),
                            borderRadius: BorderRadius.all(Radius.circular(6)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [
                                const Icon(
                                  Icons.folder_rounded,
                                  size: 13,
                                  color: AppColors.cyan,
                                ),
                                Text(
                                  count,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: _DownloadTile.titleHeight,
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: MarqueeText(
                      first.title,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                AppIconButton(
                  icon: Icons.delete_outline_rounded,
                  label: tr('{0} löschen', [first.title]),
                  onPressed: () => unawaited(_delete(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Die Folgen einer Serie, nach Staffeln getrennt.
class _SeriesDownloads extends ConsumerStatefulWidget {
  const _SeriesDownloads(this.show, {required this.onNas});

  final String show;
  final bool onNas;

  @override
  ConsumerState<_SeriesDownloads> createState() => _SeriesDownloadsState();
}

class _SeriesDownloadsState extends ConsumerState<_SeriesDownloads> {
  int? _season;

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(downloadManagerProvider);
    if (manager == null) return const SizedBox();
    return ValueListenableBuilder(
      valueListenable: manager.entries,
      builder: (context, all, _) {
        final episodes =
            [
              for (final e in all)
                if (e.isOnServer == widget.onNas && _showOf(e) == widget.show)
                  e,
            ]..sort((a, b) {
              final season = (a.season ?? 0).compareTo(b.season ?? 0);
              return season != 0
                  ? season
                  : (a.episode ?? 0).compareTo(b.episode ?? 0);
            });
        if (episodes.isEmpty) {
          // Die letzte Folge wurde gelöscht.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted && (ModalRoute.isCurrentOf(context) ?? false)) {
              Navigator.pop(context);
            }
          });
          return const AppPage(title: 'Downloads', child: SizedBox());
        }
        final seasons = {for (final e in episodes) e.season ?? 0}.toList();
        final season = seasons.contains(_season) ? _season! : seasons.first;
        final shown = [
          for (final e in episodes)
            if ((e.season ?? 0) == season) e,
        ];
        return AppPage(
          title: episodes.first.title,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final number in seasons)
                          AppChip(
                            label: number == 0
                                ? 'Specials'
                                : tr('Staffel {0}', [number]),
                            icon: Icons.folder_rounded,
                            selected: number == season,
                            onPressed: () => setState(() => _season = number),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _PosterGrid(
                      key: ValueKey(season),
                      wide: true,
                      count: shown.length,
                      itemBuilder: (context, index) => _DownloadTile(
                        shown[index],
                        manager: manager,
                        inSeries: true,
                        autofocus: index == 0,
                        key: ValueKey(shown[index].key),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Ein heruntergeladener Film oder eine Folge als Cover wie in der
/// Filmliste. Antippen spielt ab, pausiert oder setzt fort, der Mülleimer
/// darunter löscht.
class _DownloadTile extends ConsumerWidget {
  const _DownloadTile(
    this.entry, {
    super.key,
    required this.manager,
    this.inSeries = false,
    this.autofocus = false,
  });

  /// Im Ordner der Serie genügt der Name der Folge.
  final bool inSeries;
  final bool autofocus;

  static const titleHeight = 48.0;

  final DownloadEntry entry;
  final DownloadManager manager;

  String get _badge => switch (entry.state) {
    DownloadState.done => sizeText(entry.total),
    DownloadState.running => [
      entry.progress == null
          ? sizeText(entry.received)
          : '${(entry.progress! * 100).round()} %',
      if (manager.speedOf(entry.key) case final speed?)
        '${sizeText(speed.round())}/s',
    ].join(' · '),
    DownloadState.waiting => tr('Wartet'),
    DownloadState.paused => tr('Pause'),
    DownloadState.failed =>
      manager.willRetry(entry.key)
          ? tr('Fehler, neuer Versuch folgt')
          : tr('Fehler'),
  };

  String get _title => entry.subtitle == null
      ? entry.title
      : inSeries
      ? entry.subtitle!
      : '${entry.title} · ${entry.subtitle}';

  Future<void> _delete(BuildContext context) async {
    final sure = await confirm(
      context,
      title: tr('„{0}“ löschen?', [entry.title]),
      message: entry.isOnServer
          ? tr('Die Datei wird vom NAS entfernt.')
          : tr('Die Datei wird vom Gerät entfernt.'),
      action: tr('Löschen'),
    );
    if (sure) await manager.remove(entry.key);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = entry.state == DownloadState.failed;
    final active = !entry.isDone && !failed;
    final mark = entry.isDone
        ? _watchMark(ref.watch(_watchedProvider).value?[_watchKey(entry)])
        : null;
    return HighlightScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: FocusCard(
              autofocus: autofocus,
              onTap: () => switch (entry.state) {
                DownloadState.done => unawaited(
                  ref.playDownload(context, entry),
                ),
                DownloadState.running => unawaited(manager.pause(entry.key)),
                _ => unawaited(manager.resume(entry.key)),
              },
              semanticLabel: '$_title, $_badge',
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(10)),
                child: LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    fit: StackFit.expand,
                    children: [
                      _Cover(
                        entry,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                      ),
                      // Oben links, rechts steht die Größe.
                      if (mark != null)
                        Positioned(top: 6, left: 6, child: mark),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            color: Color(0xB3000000),
                            borderRadius: BorderRadius.all(Radius.circular(6)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 3,
                              children: [
                                Icon(
                                  switch (entry.state) {
                                    DownloadState.done =>
                                      entry.isOnServer
                                          ? Icons.dns_rounded
                                          : Icons.download_done_rounded,
                                    DownloadState.running =>
                                      Icons.downloading_rounded,
                                    DownloadState.failed =>
                                      Icons.error_outline_rounded,
                                    _ => Icons.pause_rounded,
                                  },
                                  size: 13,
                                  color: failed
                                      ? AppColors.error
                                      : entry.isDone
                                      ? AppColors.mint
                                      : AppColors.cyan,
                                ),
                                Text(
                                  _badge,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (active)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: entry.progress,
                            minHeight: 4,
                            color: AppColors.cyan,
                            backgroundColor: Colors.black54,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: titleHeight,
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: MarqueeText(
                      _title,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                AppIconButton(
                  icon: Icons.delete_outline_rounded,
                  label: tr('{0} löschen', [entry.title]),
                  onPressed: () => unawaited(_delete(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Das Cover des Anbieters. Fehlt es oder lädt es nicht, sucht die App ein
/// passendes im Internet.
class _Cover extends ConsumerWidget {
  const _Cover(
    this.entry, {
    required this.width,
    required this.height,
    this.series = false,
  });

  /// Das Bild der Serie statt das der Folge.
  final bool series;
  final DownloadEntry entry;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lookup = _Lookup(entry, width: width, height: height);
    Widget network(String? url, Widget fallback) => url == null || url.isEmpty
        ? fallback
        : NetworkPicture(url, width: width, height: height, fallback: fallback);
    // Folgen zeigen ihr eigenes Bild vom Anbieter, wie in der Folgenliste.
    final ofSeries = network(entry.image, lookup);
    final online = series ? ofSeries : network(entry.thumb, ofSeries);
    // Das mitgeladene Bild geht auch ohne Internet.
    final manager = ref.watch(downloadManagerProvider);
    if (manager == null || !entry.isDone || entry.isOnNas) return online;
    return FutureBuilder<File?>(
      future: manager.imageOf(entry, series: series),
      builder: (context, snapshot) {
        final file = snapshot.data;
        return file == null
            ? online
            : Image.file(
                file,
                width: width,
                height: height,
                fit: BoxFit.cover,
                cacheWidth: (width * 2).round(),
                errorBuilder: (_, _, _) => online,
              );
      },
    );
  }
}

class _Lookup extends ConsumerWidget {
  const _Lookup(this.entry, {required this.width, required this.height});

  final DownloadEntry entry;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final series = entry.kind == MediaKind.series || entry.seriesId != null;
    final url = ref
        .watch(coverProvider((title: entry.title, series: series)))
        .value;
    return url == null
        ? const PosterFallback()
        : NetworkPicture(
            url,
            width: width,
            height: height,
            fallback: const PosterFallback(),
          );
  }
}
