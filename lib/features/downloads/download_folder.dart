import '../../core/l10n/l10n.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/platform/device.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../core/widgets/text_dialog.dart';
import '../../data/download/download_manager.dart';
import '../../data/nas/device_folder.dart';
import '../../data/providers.dart';
import '../nas/nas_folder_dialog.dart';
import '../nas/nas_providers.dart';

const _key = 'download.directory';

/// Standardordner der Downloads, wenn der Nutzer keinen eigenen wählt.
Future<Directory> defaultDownloadDirectory() async {
  final base = Platform.isAndroid
      ? await getExternalStorageDirectory()
      : await getDownloadsDirectory();
  final root = base ?? await getApplicationDocumentsDirectory();
  return Directory(
    p.join(root.path, Platform.isAndroid ? 'downloads' : 'Denns IPTV'),
  );
}

/// Der Pfad zur Antwort der Ordnerauswahl, `null`, wenn es keiner ist. Android
/// nennt keinen Pfad, sondern eine Adresse wie
/// "content://…externalstorage.documents/tree/primary%3AMovies".
String? folderFromPicker(Uri uri) {
  if (uri.scheme == 'file' || uri.scheme.isEmpty) return uri.toFilePath();
  if (uri.host != 'com.android.externalstorage.documents') return null;
  final segments = uri.pathSegments;
  final tree = segments.indexOf('tree');
  if (tree < 0 || tree + 1 >= segments.length) return null;
  final id = segments[tree + 1];
  final colon = id.indexOf(':');
  if (colon < 0) return null;
  final volume = id.substring(0, colon);
  final root = switch (volume) {
    'primary' => '/storage/emulated/0',
    'home' => '/storage/emulated/0/Documents',
    // Speicherkarte oder USB-Stick.
    _ => '/storage/$volume',
  };
  final folder = id.substring(colon + 1);
  return folder.isEmpty ? root : '$root/$folder';
}

/// Name eines gewählten Ordners für die Anzeige.
String deviceFolderName(String tree) =>
    folderFromPicker(Uri.parse(tree)) ?? tree;

/// Android: Öffnet die Ordnerauswahl und merkt sich den angetippten Ordner.
/// Liefert seine Nummer und seinen Namen, `null` bei Abbruch.
Future<({int id, String name})?> pickDeviceFolder(WidgetRef ref) async {
  final tree = await DeviceFolders.pick();
  if (tree == null) return null;
  final folders = DeviceFolders(ref.read(settingsRepositoryProvider));
  return (id: await folders.add(tree), name: deviceFolderName(tree));
}

/// Prüft, ob in [path] geschrieben werden kann. Legt den Ordner bei Bedarf an.
Future<bool> isWritableDirectory(String path) async {
  try {
    final dir = Directory(path);
    await dir.create(recursive: true);
    final probe = File(p.join(dir.path, '.denns_probe'));
    await probe.writeAsString('ok');
    await probe.delete();
    return true;
  } on Object {
    return false;
  }
}

/// Der selbst gewählte Download-Ordner, `null` heißt Standard.
final customDownloadFolderProvider =
    AsyncNotifierProvider<CustomDownloadFolder, String?>(
      CustomDownloadFolder.new,
    );

class CustomDownloadFolder extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async {
    final value = (await ref.watch(settingsRepositoryProvider).readAll())[_key];
    return value == null || value.isEmpty ? null : value;
  }

  /// Setzt den Ordner. Gibt `false` zurück, wenn dort nicht geschrieben
  /// werden kann. Bestehende Downloads bleiben, wo sie sind.
  Future<bool> set(String? path) async {
    if (path != null && !await isWritableDirectory(path)) return false;
    await ref.read(settingsRepositoryProvider).write(_key, path);
    state = AsyncData(path);
    return true;
  }
}

const _nasKey = 'download.nas';

/// Das NAS-Ziel der Downloads, `null` heißt Gerät.
final nasDownloadTargetProvider =
    AsyncNotifierProvider<NasDownloadTargetController, NasDownloadTarget?>(
      NasDownloadTargetController.new,
    );

class NasDownloadTargetController extends AsyncNotifier<NasDownloadTarget?> {
  @override
  Future<NasDownloadTarget?> build() async {
    final text = (await ref
        .watch(settingsRepositoryProvider)
        .readAll())[_nasKey];
    if (text == null) return null;
    try {
      return NasDownloadTarget.fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  Future<void> set(NasDownloadTarget? target) async {
    await ref
        .read(settingsRepositoryProvider)
        .write(_nasKey, target == null ? null : jsonEncode(target.toJson()));
    state = AsyncData(target);
  }
}

/// Anzeige für die Einstellungen: wohin neue Downloads gehen.
final downloadFolderLabelProvider = FutureProvider<String>((ref) async {
  final nas = await ref.watch(nasDownloadTargetProvider.future);
  if (nas != null && isDeviceFolder(nas.serverId)) {
    final folders = DeviceFolders(ref.watch(settingsRepositoryProvider));
    return deviceFolderName(await folders.treeOf(nas.serverId) ?? '');
  }
  if (nas != null) {
    final servers = await ref.watch(nasServersProvider.future);
    final name =
        servers.where((s) => s.id == nas.serverId).firstOrNull?.name ??
        tr('NAS (gelöscht)');
    return tr('NAS „{0}“ · Filme: {1} · Serien: {2}', [
      name,
      nas.movieFolder,
      nas.seriesFolder,
    ]);
  }
  final custom = await ref.watch(customDownloadFolderProvider.future);
  return custom ??
      tr('Standard · {0}', [(await defaultDownloadDirectory()).path]);
});

/// Wählt das NAS und je einen Ordner für Filme und Serien. Gibt eine Meldung
/// zurück oder `null`.
Future<String?> chooseNasDownloadTarget(
  BuildContext context,
  WidgetRef ref, {
  int? serverId,
}) async {
  final servers = await ref.read(nasServersProvider.future);
  if (servers.isEmpty) {
    return tr('Lege zuerst unter „NAS öffnen“ einen Server an.');
  }
  if (!context.mounted) return null;
  final current = await ref.read(nasDownloadTargetProvider.future);
  if (!context.mounted) return null;
  final id =
      serverId ??
      (servers.length == 1
          ? servers.single.id
          : await choose<int>(
              context,
              title: tr('Welches NAS?'),
              selected: current?.serverId ?? servers.first.id,
              options: {for (final s in servers) s.id: s.name},
            ));
  if (id == null || !context.mounted) return null;
  final server = servers.firstWhere((s) => s.id == id);
  final movies = await pickNasFolder(
    context,
    server,
    initial: current?.serverId == id ? current!.movieFolder : '',
  );
  if (movies == null || !context.mounted) return null;
  final series = await pickNasFolder(
    context,
    server,
    initial: current?.serverId == id ? current!.seriesFolder : movies,
  );
  if (series == null) return null;
  await ref
      .read(nasDownloadTargetProvider.notifier)
      .set(
        NasDownloadTarget(
          serverId: id,
          movieFolder: movies,
          seriesFolder: series,
        ),
      );
  return tr('Neue Downloads landen auf dem NAS: Filme in {0}, Serien in {1}.', [
    movies,
    series,
  ]);
}

/// Ändert nur den Ordner für Filme oder Serien des gewählten NAS.
Future<String?> changeNasFolder(
  BuildContext context,
  WidgetRef ref, {
  required bool series,
}) async {
  final target = await ref.read(nasDownloadTargetProvider.future);
  final servers = await ref.read(nasServersProvider.future);
  final server = servers.where((s) => s.id == target?.serverId).firstOrNull;
  if (target == null || server == null || !context.mounted) return null;
  final folder = await pickNasFolder(
    context,
    server,
    initial: series ? target.seriesFolder : target.movieFolder,
  );
  if (folder == null) return null;
  await ref
      .read(nasDownloadTargetProvider.notifier)
      .set(
        series
            ? target.copyWith(seriesFolder: folder)
            : target.copyWith(movieFolder: folder),
      );
  return series
      ? tr('Serien landen jetzt in {0}.', [folder])
      : tr('Filme landen jetzt in {0}.', [folder]);
}

enum _Choice { standard, nas, pick, manual }

/// Dialog zur Wahl des Download-Ordners. Gibt eine Meldung zurück oder `null`.
Future<String?> chooseDownloadFolder(
  BuildContext context,
  WidgetRef ref,
) async {
  // Am Handy wählt man den Ordner im Dateidialog des Geräts. Fire TV hat
  // keinen, dort bleibt die Eingabe von Hand.
  final typed = !Platform.isAndroid || ref.read(isTvProvider);
  final picked = !Platform.isAndroid || !ref.read(isTvProvider);
  final choice = await choose<_Choice>(
    context,
    title: tr('Download-Ordner'),
    selected: _Choice.standard,
    options: {
      _Choice.standard: tr('Standard (App-Speicher)'),
      _Choice.nas: tr('Auf dem NAS …'),
      if (picked) _Choice.pick: tr('Ordner wählen …'),
      if (typed) _Choice.manual: tr('Pfad eingeben …'),
    },
  );
  if (choice == null || !context.mounted) return null;
  final notifier = ref.read(customDownloadFolderProvider.notifier);
  String? path;
  switch (choice) {
    case _Choice.standard:
      await ref.read(nasDownloadTargetProvider.notifier).set(null);
      await notifier.set(null);
      return tr('Neue Downloads landen wieder im Standard-Ordner.');
    case _Choice.nas:
      return chooseNasDownloadTarget(context, ref);
    case _Choice.pick when Platform.isAndroid:
      // Ohne weiteres Recht: Die App darf nur in den angetippten Ordner.
      try {
        final picked = await pickDeviceFolder(ref);
        if (picked == null) return null;
        await ref
            .read(nasDownloadTargetProvider.notifier)
            .set(
              NasDownloadTarget(
                serverId: picked.id,
                movieFolder: '/Filme',
                seriesFolder: '/Serien',
              ),
            );
        await notifier.set(null);
        return tr('Neue Downloads landen in {0}.', [picked.name]);
      } on PlatformException {
        return tr('Dieser Ordner ist nicht nutzbar.');
      }
    case _Choice.pick:
      try {
        final uri = await FilePicker.pickDirectory(
          dialogTitle: tr('Download-Ordner wählen'),
        );
        if (uri == null) return null;
        path = folderFromPicker(uri);
      } on Object {
        path = null;
      }
      if (path == null) return tr('Dieser Ordner ist nicht nutzbar.');
    case _Choice.manual:
      final current =
          ref.read(customDownloadFolderProvider).value ??
          (await defaultDownloadDirectory()).path;
      if (!context.mounted) return null;
      path = await askFolderPath(context, current);
  }
  if (path == null || path.trim().isEmpty) return null;
  final ok = await notifier.set(path.trim());
  if (ok) await ref.read(nasDownloadTargetProvider.notifier).set(null);
  return ok
      ? tr('Neue Downloads landen in {0}.', [path.trim()])
      : tr(
          'In diesen Ordner kann nicht geschrieben werden. Wähle einen anderen.',
        );
}

/// Fragt nach einem Ordnerpfad. `null` heißt abgebrochen.
Future<String?> askFolderPath(BuildContext context, String current) => askText(
  context,
  title: tr('Pfad eingeben'),
  label: tr('Ordner'),
  icon: Icons.folder_open_rounded,
  action: tr('Übernehmen'),
  initial: current,
  hint: Platform.isWindows ? r'D:\Videos' : '/pfad/zum/ordner',
);
