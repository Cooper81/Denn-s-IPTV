import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/choice_dialog.dart';
import '../../data/database/app_database.dart';
import 'recording_providers.dart';

/// Fragt nach der Länge und startet die Aufnahme des Senders.
Future<void> recordNowDialog(
  BuildContext context,
  WidgetRef ref,
  Channel channel, {
  EpgProgram? current,
}) async {
  final manager = ref.read(recordingManagerProvider);
  if (manager == null) return;
  const untilEnd = -1;
  final now = DateTime.now();
  final remaining = current?.stop.difference(now);
  final minutes = await choose<int>(
    context,
    title: 'Aufnehmen: ${channel.name}',
    selected: remaining != null && remaining.inMinutes >= 1 ? untilEnd : 60,
    options: {
      if (remaining != null && remaining.inMinutes >= 1)
        untilEnd: 'Bis Ende der Sendung (${remaining.inMinutes} Min.)',
      30: '30 Minuten',
      60: '1 Stunde',
      90: '1,5 Stunden',
      120: '2 Stunden',
    },
  );
  if (minutes == null || !context.mounted) return;
  final stop = minutes == untilEnd
      ? current!.stop
      : now.add(Duration(minutes: minutes));
  await manager.recordNow(
    streamId: channel.streamId,
    channelName: channel.name,
    title: current?.title ?? 'Live',
    stop: stop,
  );
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text('Aufnahme läuft. Du findest sie unter „Aufnahmen“.'),
      ),
    );
}
