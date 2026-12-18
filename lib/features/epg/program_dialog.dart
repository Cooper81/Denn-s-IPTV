import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_text.dart';
import '../../core/widgets/app_button.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/program_access.dart';
import '../player/playback.dart';
import '../recordings/record_dialogs.dart';
import '../recordings/recording_providers.dart';

enum _Choice { live, catchUp, record, unrecord, stop }

/// Zeigt Details einer Sendung und startet auf Wunsch die Wiedergabe.
Future<void> showProgram(
  BuildContext context,
  WidgetRef ref,
  Channel channel,
  EpgProgram program,
) async {
  final now = DateTime.now();
  final isLive = program.isLiveAt(now);
  final hasCatchUp = program.hasCatchUp(channel, now);
  final isMissed = !isLive && !hasCatchUp && !program.start.isAfter(now);
  final recordings = ref.read(recordingManagerProvider);
  final planned = recordings?.scheduledFor(channel.streamId, program.start);
  // Nur bei der laufenden Sendung: Eine Aufnahme des Senders lässt sich beenden.
  final running = isLive ? recordings?.activeFor(channel.streamId) : null;
  final canRecord = recordings != null && program.stop.isAfter(now);
  const muted = TextStyle(color: AppColors.textMuted);
  final choice = await showDialog<_Choice>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(program.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${channel.name} · ${dayText(program.start)}, '
                '${timeRangeText(program.start, program.stop)}',
                style: muted,
              ),
              if (program.description case final description?) ...[
                const SizedBox(height: 12),
                Text(description),
              ],
              if (isMissed) ...[
                const SizedBox(height: 12),
                Text(
                  tr('Diese Sendung ist nicht im Archiv verfügbar.'),
                  style: muted,
                ),
              ],
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.all(20),
      actions: [
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 12,
          runSpacing: 10,
          children: [
            if (isLive)
              AppButton(
                label: tr('Live ansehen'),
                icon: Icons.play_arrow_rounded,
                primary: true,
                autofocus: true,
                onPressed: () => Navigator.pop(context, _Choice.live),
              ),
            if (hasCatchUp)
              AppButton(
                label: isLive ? tr('Von Anfang') : tr('Aufzeichnung ansehen'),
                icon: Icons.history_rounded,
                primary: !isLive,
                autofocus: !isLive,
                onPressed: () => Navigator.pop(context, _Choice.catchUp),
              ),
            if (canRecord && running != null)
              AppButton(
                label: tr('Aufnahme beenden'),
                icon: Icons.stop_circle_rounded,
                onPressed: () => Navigator.pop(context, _Choice.stop),
              )
            else if (canRecord)
              AppButton(
                label: planned == null
                    ? (isLive
                          ? tr('Jetzt aufnehmen')
                          : tr('Aufnahme vormerken'))
                    : tr('Aufnahme entfernen'),
                icon: planned == null
                    ? Icons.fiber_manual_record_rounded
                    : Icons.cancel_outlined,
                onPressed: () => Navigator.pop(
                  context,
                  planned == null ? _Choice.record : _Choice.unrecord,
                ),
              ),
            AppButton(
              label: tr('Schließen'),
              autofocus: !isLive && !hasCatchUp,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case _Choice.live:
      unawaited(ref.playLive(context, channel, program: program));
    case _Choice.catchUp:
      unawaited(ref.playCatchUp(context, channel, program));
    case _Choice.record when isLive:
      await recordNowDialog(context, ref, channel, current: program);
    case _Choice.stop:
      await stopRecording(context, ref, channel);
    case _Choice.record:
      await recordings!.schedule(
        streamId: channel.streamId,
        channelName: channel.name,
        title: program.title,
        start: program.start.isBefore(now) ? now : program.start,
        stop: program.stop,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Aufnahme vorgemerkt. Die App muss zur Sendezeit offen sein.',
                ),
              ),
            ),
          );
      }
    case _Choice.unrecord:
      if (planned != null) await recordings!.remove(planned.id);
  }
}
