import 'dart:async';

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
import '../nas/nas_providers.dart';
import '../recordings/recordings_screen.dart';
import '../vod/poster_card.dart' show PosterFallback;
import 'download_folder.dart';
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
  return '${text.replaceAll('.', ',')} ${units[unit]}';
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

  bool _fits(DownloadEntry e) {
    final isSeries = e.kind == MediaKind.series || e.seriesId != null;
    return e.isOnNas == _nas &&
        (_category == _Category.series ? isSeries : !isSeries);
  }

  Future<void> _say(Future<String?> action) async {
    final message = await action;
    if (message != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// "Neue Downloads speichern auf": Gerät oder eines der NAS.
  Widget _targets() {
    final servers = ref.watch(nasServersProvider).value ?? const [];
    final target = ref.watch(nasDownloadTargetProvider).value;
    final notifier = ref.read(nasDownloadTargetProvider.notifier);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          'Neue Downloads speichern auf:',
          style: TextStyle(color: AppColors.textMuted),
        ),
        AppChip(
          label: 'Dieses Gerät',
          icon: Icons.smartphone_rounded,
          selected: target == null,
          onPressed: () => unawaited(notifier.set(null)),
        ),
        for (final server in servers)
          AppChip(
            label: server.name,
            icon: Icons.dns_rounded,
            selected: target?.serverId == server.id,
            onPressed: () => unawaited(
              _say(chooseNasDownloadTarget(context, ref, serverId: server.id)),
            ),
          ),
        if (target != null) ...[
          AppChip(
            label: 'Filme: ${target.movieFolder}',
            icon: Icons.folder_rounded,
            outlined: true,
            onPressed: () => unawaited(
              _say(changeNasFolder(context, ref, series: false)),
            ),
          ),
          AppChip(
            label: 'Serien: ${target.seriesFolder}',
            icon: Icons.folder_rounded,
            outlined: true,
            onPressed: () => unawaited(
              _say(changeNasFolder(context, ref, series: true)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _list(DownloadManager? manager) {
    if (_category == _Category.recordings) {
      return _nas
          ? const MessageView(
              'Aufnahmen werden auf dem Gerät gespeichert.',
              icon: Icons.fiber_manual_record_rounded,
            )
          : const RecordingsList(autofocus: false);
    }
    if (manager == null) return const SizedBox();
    return ValueListenableBuilder(
      valueListenable: manager.entries,
      builder: (context, all, _) {
        final entries = all.where(_fits).toList();
        if (entries.isEmpty) {
          return MessageView(
            _nas
                ? 'Noch nichts auf dem NAS. Wähle oben ein NAS als Ziel und '
                      'lade dann einen Film oder eine Folge herunter.'
                : 'Noch keine Downloads. Du findest „Herunterladen“ auf der '
                      'Seite eines Films oder einer Serie.',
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
                      label: 'Lokal',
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
                    for (final (category, label, icon) in const [
                      (
                        _Category.recordings,
                        'Aufnahmen',
                        Icons.fiber_manual_record_rounded,
                      ),
                      (_Category.movies, 'Filme', Icons.movie_rounded),
                      (_Category.series, 'Serien', Icons.tv_rounded),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: _targets(),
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
    DownloadState.running =>
      entry.progress == null
          ? sizeText(entry.received)
          : '${(entry.progress! * 100).round()} %',
    DownloadState.waiting => 'Wartet',
    DownloadState.paused => 'Pause',
    DownloadState.failed => 'Fehler',
  };

  String get _title =>
      entry.subtitle == null ? entry.title : '${entry.title} · ${entry.subtitle}';

  Future<void> _delete(BuildContext context) async {
    final sure = await confirm(
      context,
      title: '„${entry.title}“ löschen?',
      message: entry.isOnNas
          ? 'Die Datei wird vom NAS entfernt.'
          : 'Die Datei wird vom Gerät entfernt.',
      action: 'Löschen',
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
                label: '${entry.title} löschen',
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
    if (image == null || image.isEmpty) return lookup;
    return NetworkPicture(
      image,
      width: width,
      height: height,
      fallback: lookup,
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
