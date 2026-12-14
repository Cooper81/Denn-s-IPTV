import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../data/download/download_manager.dart';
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

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(downloadManagerProvider);
    return AppPage(
      title: 'Downloads',
      child: manager == null
          ? const SizedBox()
          : ValueListenableBuilder(
              valueListenable: manager.entries,
              builder: (context, entries, _) => entries.isEmpty
                  ? const MessageView(
                      'Noch keine Downloads. Du findest „Herunterladen“ auf '
                      'der Seite eines Films oder einer Serie.',
                      icon: Icons.download_for_offline_rounded,
                    )
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 820),
                        child: ListView(
                          padding: const EdgeInsets.all(8),
                          children: [
                            for (final (index, entry) in entries.indexed)
                              Padding(
                                key: ValueKey(entry.key),
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _Row(
                                  entry,
                                  manager: manager,
                                  autofocus: index == 0,
                                ),
                              ),
                          ],
                        ),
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
    DownloadState.done => 'Fertig · ${sizeText(entry.total)}',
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
            message: 'Die Datei wird vom Gerät entfernt.',
            action: 'Löschen',
          );
          if (sure) await manager.remove(entry.key);
        },
      ),
    ],
  );
}
