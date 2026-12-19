import '../../core/l10n/l10n.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_text.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../core/widgets/network_picture.dart';
import '../../data/recording/recording_manager.dart';
import '../downloads/downloads_screen.dart' show sizeText;
import '../nas/nas_cover.dart';
import 'recording_providers.dart';
import '../../core/widgets/highlight.dart';
import '../../core/widgets/marquee_text.dart';

Future<void> openRecordings(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const RecordingsScreen()),
);

class RecordingsScreen extends StatelessWidget {
  const RecordingsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      AppPage(title: tr('Aufnahmen'), child: RecordingsList());
}

/// Die Aufnahmen nebeneinander wie die Filme, auch in der Downloads-Seite.
class RecordingsList extends ConsumerWidget {
  const RecordingsList({super.key, this.autofocus = true, this.onNas});

  /// `true` zeigt nur Aufnahmen auf dem NAS, `false` nur die auf dem Gerät,
  /// ohne Angabe alle.
  final bool? onNas;

  /// Der erste Eintrag übernimmt beim Öffnen den Fokus.
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(recordingManagerProvider);
    return manager == null
        ? const SizedBox()
        : ValueListenableBuilder(
            valueListenable: manager.entries,
            builder: (context, all, _) {
              final entries = [
                for (final e in all)
                  if (onNas == null || e.isOnServer == onNas) e,
              ]..sort((a, b) => b.start.compareTo(a.start));
              if (entries.isEmpty) {
                return MessageView(
                  tr(
                    'Noch keine Aufnahmen. Merke Sendungen im TV-Guide vor oder wähle bei einem Sender „Jetzt aufnehmen“.',
                  ),
                  icon: Icons.fiber_manual_record_rounded,
                );
              }
              _fillImages(manager, entries);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                    child: Text(
                      tr('Aufnahmen laufen nur, solange die App geöffnet ist.'),
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                  Expanded(
                    child: _Grid(
                      count: entries.length,
                      itemBuilder: (context, index) => _Show(
                        entries[index],
                        manager,
                        key: ValueKey(entries[index].id),
                        autofocus: autofocus && index == 0,
                      ),
                    ),
                  ),
                ],
              );
            },
          );
  }
}

const _titleHeight = 48.0;

/// Kacheln im Querformat, damit das Bild aus der Aufnahme ganz zu sehen ist.
class _Grid extends StatelessWidget {
  const _Grid({required this.count, required this.itemBuilder});

  final int count;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      const padding = 8.0;
      final width = constraints.maxWidth - 2 * padding;
      final columns = (width / 250).ceil().clamp(2, 12);
      final itemWidth = (width - (columns - 1) * gap) / columns;
      return GridView.builder(
        padding: const EdgeInsets.all(padding),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          mainAxisExtent: itemWidth * 9 / 16 + _titleHeight,
        ),
        itemCount: count,
        itemBuilder: itemBuilder,
      );
    },
  );
}

/// Kachel mit Bild, Plakette oben rechts, Titel und Mülleimer darunter.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.picture,
    required this.badgeIcon,
    required this.badge,
    required this.title,
    required this.onTap,
    required this.onDelete,
    required this.deleteLabel,
    required this.autofocus,
    this.badgeColor = AppColors.cyan,
  });

  final Widget picture;
  final IconData badgeIcon;
  final Color badgeColor;
  final String badge;
  final String title;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final String deleteLabel;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => HighlightScope(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: FocusCard(
            autofocus: autofocus,
            onTap: onTap,
            semanticLabel: '$title, $badge',
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(10)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  picture,
                  Positioned(
                    top: 6,
                    right: 6,
                    left: 6,
                    child: Align(
                      alignment: Alignment.topRight,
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
                              Icon(badgeIcon, size: 13, color: badgeColor),
                              Flexible(
                                child: MarqueeText(
                                  badge,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(
          height: _titleHeight,
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: MarqueeText(
                    title,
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
                label: deleteLabel,
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Das Bild aus der Aufnahme.
class _Picture extends ConsumerWidget {
  const _Picture(this.entry, this.manager);

  final Recording? entry;
  final RecordingManager manager;

  static const _empty = ColoredBox(
    color: AppColors.surfaceHigh,
    child: Icon(Icons.videocam_rounded, size: 40, color: AppColors.textMuted),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recording = entry;
    if (recording == null || !recording.hasImage) return _empty;
    if (recording.isOnNas) {
      final url = ref
          .watch(
            nasImageUrlProvider((
              serverId: recording.nasServerId!,
              path: recording.imagePath!,
            )),
          )
          .value;
      return url == null
          ? _empty
          : LayoutBuilder(
              builder: (context, box) => NetworkPicture(
                url,
                width: box.maxWidth,
                height: box.maxHeight,
                fallback: _empty,
              ),
            );
    }
    return FutureBuilder<File?>(
      future: manager.imageOf(recording),
      builder: (context, snapshot) {
        final file = snapshot.data;
        return file == null
            ? _empty
            : Image.file(
                file,
                fit: BoxFit.cover,
                cacheWidth: 500,
                errorBuilder: (_, _, _) => _empty,
              );
      },
    );
  }
}

/// Holt nach dem Aufbau fehlende Bilder, eines nach dem anderen.
void _fillImages(RecordingManager manager, List<Recording> entries) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    for (final entry in entries) {
      if (!entry.hasImage &&
          entry.bytes > 0 &&
          entry.state != RecordingState.recording) {
        unawaited(manager.ensureImage(entry.id));
      }
    }
  });
}

/// Eine Aufnahme mit dem Namen der Sendung.
class _Show extends ConsumerWidget {
  const _Show(this.entry, this.manager, {super.key, required this.autofocus});

  final Recording entry;
  final RecordingManager manager;
  final bool autofocus;

  String get _badge => switch (entry.state) {
    RecordingState.scheduled => tr('Geplant · {0}, {1}', [
      dayText(entry.start),
      timeRangeText(entry.start, entry.stop),
    ]),
    RecordingState.recording => tr('Läuft bis {0} · {1}', [
      timeText(entry.stop),
      sizeText(entry.bytes),
    ]),
    RecordingState.done => sizeText(entry.bytes),
    RecordingState.failed =>
      entry.bytes > 0
          ? '${tr(entry.note ?? 'Unvollständig')} · ${sizeText(entry.bytes)}'
          : tr(entry.note ?? 'Fehlgeschlagen'),
  };

  IconData get _icon => switch (entry.state) {
    RecordingState.scheduled => Icons.schedule_rounded,
    RecordingState.recording => Icons.fiber_manual_record_rounded,
    RecordingState.done => Icons.play_circle_rounded,
    RecordingState.failed =>
      entry.bytes > 0
          ? Icons.play_circle_outline_rounded
          : Icons.error_outline_rounded,
  };

  Future<void> _delete(BuildContext context) async {
    final sure = await confirm(
      context,
      title: entry.state == RecordingState.recording
          ? tr('Aufnahme abbrechen?')
          : tr('„{0}“ löschen?', [entry.title]),
      message: entry.state == RecordingState.scheduled
          ? tr('Die Sendung wird nicht aufgenommen.')
          : entry.isOnServer
          ? tr('Die Datei wird vom NAS entfernt.')
          : tr('Die Aufnahme wird vom Gerät entfernt.'),
      action: entry.state == RecordingState.scheduled
          ? tr('Entfernen')
          : tr('Löschen'),
    );
    if (sure) await manager.remove(entry.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playable = entry.bytes > 0 && entry.state != RecordingState.recording;
    final bad =
        entry.state == RecordingState.recording ||
        entry.state == RecordingState.failed && entry.bytes == 0;
    return _Tile(
      picture: _Picture(entry, manager),
      badgeIcon: _icon,
      badgeColor: bad ? AppColors.error : AppColors.cyan,
      badge: _badge,
      title:
          '${entry.title} · ${entry.channelName} · '
          '${dayText(entry.start)}, ${timeText(entry.start)}',
      autofocus: autofocus,
      onTap: () {
        if (playable) unawaited(ref.playRecording(context, entry));
      },
      onDelete: () => unawaited(_delete(context)),
      deleteLabel: tr('{0} löschen', [entry.title]),
    );
  }
}
