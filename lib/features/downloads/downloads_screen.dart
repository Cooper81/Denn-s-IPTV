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
import '../../data/database/app_database.dart';
import '../../data/download/download_manager.dart';
import '../recordings/recordings_screen.dart';
import '../vod/poster_card.dart' show PosterFallback;
import 'download_providers.dart';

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
  }

  bool _fits(DownloadEntry e) {
    final isSeries = e.kind == MediaKind.series || e.seriesId != null;
    return e.isOnNas == _nas &&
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
        return LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            const padding = 8.0;
            final width = constraints.maxWidth - 2 * padding;
            final columns = (width / 150).ceil().clamp(2, 12);
            final itemWidth = (width - (columns - 1) * gap) / columns;
            return GridView.builder(
              padding: const EdgeInsets.all(padding),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: gap,
                crossAxisSpacing: gap,
                mainAxisExtent: itemWidth * 1.5 + _DownloadTile.titleHeight,
              ),
              itemCount: entries.length,
              itemBuilder: (context, index) => _DownloadTile(
                entries[index],
                manager: manager,
                key: ValueKey(entries[index].key),
              ),
            );
          },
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

/// Ein heruntergeladener Film oder eine Folge als Cover wie in der
/// Filmliste. Antippen spielt ab, pausiert oder setzt fort, der Mülleimer
/// darunter löscht.
class _DownloadTile extends ConsumerWidget {
  const _DownloadTile(this.entry, {super.key, required this.manager});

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
    DownloadState.failed => tr('Fehler'),
  };

  String get _title => entry.subtitle == null
      ? entry.title
      : '${entry.title} · ${entry.subtitle}';

  Future<void> _delete(BuildContext context) async {
    final sure = await confirm(
      context,
      title: tr('„{0}“ löschen?', [entry.title]),
      message: entry.isOnNas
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: FocusCard(
            onTap: () => switch (entry.state) {
              DownloadState.done => unawaited(ref.playDownload(context, entry)),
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
                                    entry.isOnNas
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
                  child: Text(
                    _title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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
    );
  }
}

/// Das Cover des Anbieters. Fehlt es oder lädt es nicht, sucht die App ein
/// passendes im Internet.
class _Cover extends ConsumerWidget {
  const _Cover(this.entry, {required this.width, required this.height});

  final DownloadEntry entry;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lookup = _Lookup(entry, width: width, height: height);
    final image = entry.image;
    final online = image == null || image.isEmpty
        ? lookup
        : NetworkPicture(image, width: width, height: height, fallback: lookup);
    // Das mitgeladene Bild geht auch ohne Internet.
    final manager = ref.watch(downloadManagerProvider);
    if (manager == null || !entry.isDone || entry.isOnNas) return online;
    return FutureBuilder<File?>(
      future: manager.imageOf(entry),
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
