import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_chip.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../data/database/app_database.dart';
import '../../data/download/download_manager.dart';
import '../nas/nas_providers.dart';
import '../recordings/recordings_screen.dart';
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
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final entry in entries)
              Padding(
                key: ValueKey(entry.key),
                padding: const EdgeInsets.only(bottom: 10),
                child: _Row(entry, manager: manager, autofocus: false),
              ),
          ],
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

class _Row extends ConsumerWidget {
  const _Row(this.entry, {required this.manager, required this.autofocus});

  final DownloadEntry entry;
  final DownloadManager manager;
  final bool autofocus;

  String get _status => switch (entry.state) {
    DownloadState.done =>
      'Fertig · ${sizeText(entry.total)}${entry.isOnNas ? ' · NAS' : ''}',
    DownloadState.running =>
      entry.total > 0
          ? '${sizeText(entry.received)} von ${sizeText(entry.total)}'
          : '${sizeText(entry.received)} geladen',
    DownloadState.waiting => 'Wartet',
    DownloadState.paused => 'Angehalten · ${sizeText(entry.received)}',
    DownloadState.failed => 'Fehlgeschlagen. Tippen zum Wiederholen.',
  };

  IconData get _icon => switch (entry.state) {
    DownloadState.done => Icons.play_circle_rounded,
    DownloadState.running => Icons.pause_circle_rounded,
    _ => Icons.download_for_offline_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
    children: [
      Expanded(
        child: FocusCard(
          autofocus: autofocus,
          focusedScale: 1.015,
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          onTap: () => switch (entry.state) {
            DownloadState.done => unawaited(ref.playDownload(context, entry)),
            DownloadState.running => unawaited(manager.pause(entry.key)),
            _ => unawaited(manager.resume(entry.key)),
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(
                  _icon,
                  size: 34,
                  color: entry.state == DownloadState.failed
                      ? AppColors.error
                      : AppColors.cyan,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.subtitle == null
                            ? entry.title
                            : '${entry.title} · ${entry.subtitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _status,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                        ),
                      ),
                      if (!entry.isDone && entry.state != DownloadState.failed)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: LinearProgressIndicator(
                            value: entry.progress,
                            minHeight: 3,
                            color: AppColors.cyan,
                            backgroundColor: AppColors.outline,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      AppIconButton(
        icon: Icons.delete_outline_rounded,
        label: '${entry.title} löschen',
        onPressed: () async {
          final sure = await confirm(
            context,
            title: '„${entry.title}“ löschen?',
            message: entry.isOnNas
                ? 'Die Datei wird vom NAS entfernt.'
                : 'Die Datei wird vom Gerät entfernt.',
            action: 'Löschen',
          );
          if (sure) await manager.remove(entry.key);
        },
      ),
    ],
  );
}
