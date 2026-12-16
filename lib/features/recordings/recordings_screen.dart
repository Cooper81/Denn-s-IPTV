import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_text.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../data/recording/recording_manager.dart';
import '../downloads/downloads_screen.dart' show sizeText;
import 'recording_providers.dart';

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

/// Die Liste der Aufnahmen, auch in der Downloads-Seite eingebettet.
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
                  if (onNas == null || e.isOnNas == onNas) e,
              ];
              if (entries.isEmpty) {
                return MessageView(
                  tr(
                    'Noch keine Aufnahmen. Merke Sendungen im TV-Guide vor oder wähle bei einem Sender „Jetzt aufnehmen“.',
                  ),
                  icon: Icons.fiber_manual_record_rounded,
                );
              }
              final sorted = [...entries]
                ..sort((a, b) => b.start.compareTo(a.start));
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: ListView(
                    padding: const EdgeInsets.all(8),
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(8, 0, 8, 12),
                        child: Text(
                          tr(
                            'Aufnahmen laufen nur, solange die App geöffnet ist.',
                          ),
                          style: TextStyle(color: AppColors.textMuted),
                        ),
                      ),
                      for (final (i, entry) in sorted.indexed)
                        Padding(
                          key: ValueKey(entry.id),
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _Row(
                            entry,
                            manager,
                            autofocus: autofocus && i == 0,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
  }
}

class _Row extends ConsumerWidget {
  const _Row(this.entry, this.manager, {required this.autofocus});

  final Recording entry;
  final RecordingManager manager;
  final bool autofocus;

  String get _status => switch (entry.state) {
    RecordingState.scheduled => tr('Geplant · {0}, {1}', [
      dayText(entry.start),
      timeRangeText(entry.start, entry.stop),
    ]),
    RecordingState.recording => tr('Läuft bis {0} · {1}', [
      timeText(entry.stop),
      sizeText(entry.bytes),
    ]),
    RecordingState.done =>
      '${dayText(entry.start)}, ${timeRangeText(entry.start, entry.stop)} · '
          '${sizeText(entry.bytes)}',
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playable = entry.bytes > 0 && entry.state != RecordingState.recording;
    return Row(
      children: [
        Expanded(
          child: FocusCard(
            autofocus: autofocus,
            focusedScale: 1.015,
            borderRadius: const BorderRadius.all(Radius.circular(16)),
            onTap: () {
              if (playable) unawaited(ref.playRecording(context, entry));
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    _icon,
                    size: 32,
                    color: entry.state == RecordingState.recording
                        ? AppColors.error
                        : entry.state == RecordingState.failed &&
                              entry.bytes == 0
                        ? AppColors.error
                        : AppColors.cyan,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${entry.title} · ${entry.channelName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          _status,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 13,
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
          label: tr('{0} löschen', [entry.title]),
          onPressed: () async {
            final sure = await confirm(
              context,
              title: entry.state == RecordingState.recording
                  ? tr('Aufnahme abbrechen?')
                  : tr('„{0}“ löschen?', [entry.title]),
              message: entry.state == RecordingState.scheduled
                  ? tr('Die Sendung wird nicht aufgenommen.')
                  : tr('Die Aufnahme wird vom Gerät entfernt.'),
              action: entry.state == RecordingState.scheduled
                  ? tr('Entfernen')
                  : tr('Löschen'),
            );
            if (sure) await manager.remove(entry.id);
          },
        ),
      ],
    );
  }
}
