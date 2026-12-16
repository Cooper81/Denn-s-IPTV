import '../../core/l10n/l10n.dart';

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
    title: tr('Aufnehmen: {0}', [channel.name]),
    selected: remaining != null && remaining.inMinutes >= 1 ? untilEnd : 60,
    options: {
      if (remaining != null && remaining.inMinutes >= 1)
        untilEnd: tr('Bis Ende der Sendung ({0} Min.)', [remaining.inMinutes]),
      30: tr('30 Minuten'),
      60: tr('1 Stunde'),
      90: tr('1,5 Stunden'),
      120: tr('2 Stunden'),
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
      SnackBar(
        content: Text(tr('Aufnahme läuft. Du findest sie unter „Aufnahmen“.')),
      ),
    );
}
