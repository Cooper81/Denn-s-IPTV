import '../../core/l10n/l10n.dart';

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../data/recording/recording_manager.dart';
import '../downloads/download_folder.dart'
    show askFolderPath, folderFromPicker, pickDeviceFolder;
import '../nas/nas_folder_dialog.dart';
import '../nas/nas_providers.dart';
import 'recording_providers.dart';

enum _Choice { standard, nas, pick, manual }

/// Wählt das NAS und den Ordner darauf. Gibt eine Meldung zurück oder `null`.
Future<String?> chooseNasRecordTarget(
  BuildContext context,
  WidgetRef ref,
) async {
  final servers = await ref.read(nasServersProvider.future);
  if (servers.isEmpty) {
    return tr('Lege zuerst unter „NAS öffnen“ einen Server an.');
  }
  if (!context.mounted) return null;
  final current = await ref.read(nasRecordTargetProvider.future);
  if (!context.mounted) return null;
  final id = servers.length == 1
      ? servers.single.id
      : await choose<int>(
          context,
          title: tr('Welches NAS?'),
          selected: current?.serverId ?? servers.first.id,
          options: {for (final s in servers) s.id: s.name},
        );
  if (id == null || !context.mounted) return null;
  final server = servers.firstWhere((s) => s.id == id);
  final folder = await pickNasFolder(
    context,
    server,
    initial: current?.serverId == id ? current!.folder : '',
  );
  if (folder == null) return null;
  await ref
      .read(nasRecordTargetProvider.notifier)
      .set(NasRecordTarget(serverId: id, folder: folder));
  return tr('Neue Aufnahmen landen auf dem NAS in {0}.', [folder]);
}

/// Ändert nur den Ordner auf dem gewählten NAS.
Future<String?> changeNasRecordFolder(
  BuildContext context,
  WidgetRef ref,
) async {
  final target = await ref.read(nasRecordTargetProvider.future);
  final servers = await ref.read(nasServersProvider.future);
  final server = servers.where((s) => s.id == target?.serverId).firstOrNull;
  if (target == null || server == null || !context.mounted) return null;
  final folder = await pickNasFolder(context, server, initial: target.folder);
  if (folder == null) return null;
  await ref
      .read(nasRecordTargetProvider.notifier)
      .set(NasRecordTarget(serverId: target.serverId, folder: folder));
  return tr('Neue Aufnahmen landen jetzt in {0}.', [folder]);
}

/// Dialog zur Wahl des Aufnahme-Ziels. Gibt eine Meldung zurück oder `null`.
Future<String?> chooseRecordingFolder(
  BuildContext context,
  WidgetRef ref,
) async {
  // Wie beim Download-Ziel: am Handy der Dateidialog, am Fernseher die Eingabe.
  final typed = !Platform.isAndroid || ref.read(isTvProvider);
  final picked = !Platform.isAndroid || !ref.read(isTvProvider);
  final choice = await choose<_Choice>(
    context,
    title: tr('Aufnahme-Ziel'),
    selected: _Choice.standard,
    options: {
      _Choice.standard: tr('Standard (App-Speicher)'),
      _Choice.nas: tr('Auf dem NAS …'),
      if (picked) _Choice.pick: tr('Ordner wählen …'),
      if (typed) _Choice.manual: tr('Pfad eingeben …'),
    },
  );
  if (choice == null || !context.mounted) return null;
  final folder = ref.read(customRecordingFolderProvider.notifier);
  final nas = ref.read(nasRecordTargetProvider.notifier);
  String? path;
  switch (choice) {
    case _Choice.standard:
      await nas.set(null);
      await folder.set(null);
      return tr('Neue Aufnahmen landen wieder im Standard-Ordner.');
    case _Choice.nas:
      return chooseNasRecordTarget(context, ref);
    case _Choice.pick when Platform.isAndroid:
      try {
        final picked = await pickDeviceFolder(ref);
        if (picked == null) return null;
        await nas.set(NasRecordTarget(serverId: picked.id, folder: '/'));
        await folder.set(null);
        return tr('Neue Aufnahmen landen in {0}.', [picked.name]);
      } on PlatformException {
        return tr('Dieser Ordner ist nicht nutzbar.');
      }
    case _Choice.pick:
      try {
        final uri = await FilePicker.pickDirectory(
          dialogTitle: tr('Aufnahme-Ordner wählen'),
        );
        if (uri == null) return null;
        path = folderFromPicker(uri);
      } on Object {
        path = null;
      }
      if (path == null) return tr('Dieser Ordner ist nicht nutzbar.');
    case _Choice.manual:
      final current =
          ref.read(customRecordingFolderProvider).value ??
          (await ref.read(recordingDirectoryProvider)()).path;
      if (!context.mounted) return null;
      path = await askFolderPath(context, current);
  }
  if (path == null || path.trim().isEmpty) return null;
  final ok = await folder.set(path.trim());
  if (ok) await nas.set(null);
  return ok
      ? tr('Neue Aufnahmen landen in {0}.', [path.trim()])
      : tr(
          'In diesen Ordner kann nicht geschrieben werden. Wähle einen anderen.',
        );
}
