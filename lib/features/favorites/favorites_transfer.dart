import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/l10n/l10n.dart';
import '../../core/platform/device.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/folder_repository.dart';
import '../catalog/catalog_providers.dart';

/// Datei der Sicherung. Als Provider, damit Tests einen eigenen Ort nehmen.
final backupFileProvider = Provider<Future<File> Function()>(
  (ref) => () async {
    final dir = Platform.isAndroid
        ? await getExternalStorageDirectory()
        : await getDownloadsDirectory();
    final base = dir ?? await getApplicationDocumentsDirectory();
    return File(p.join(base.path, 'denns-iptv-favoriten.json'));
  },
);

/// Speichern- und Öffnen-Dialog des Systems.
class BackupDialogs {
  const BackupDialogs();

  /// `false`, wenn der Nutzer abbricht.
  Future<bool> save(String name, String text) async =>
      await FilePicker.saveFile(
        fileName: name,
        bytes: utf8.encode(text),
        mimeType: 'application/json',
        dialogTitle: tr('Favoriten sichern'),
      ) !=
      null;

  /// Inhalt der gewählten Datei, `null` bei Abbruch.
  Future<String?> open() async {
    final file = await FilePicker.pickFile(dialogTitle: tr('Favoriten laden'));
    return file == null ? null : utf8.decode(await file.readAsBytes());
  }
}

/// Am Fernseher und im Kiosk gibt es keinen brauchbaren Dialog, dort liegt die
/// Sicherung immer an derselben Stelle ([backupFileProvider]).
final backupDialogsProvider = Provider<BackupDialogs?>(
  (ref) => ref.watch(isTvProvider) || ref.watch(kioskProvider)
      ? null
      : const BackupDialogs(),
);

/// Zwischenablage, ebenfalls austauschbar für Tests.
class ClipboardAccess {
  const ClipboardAccess();

  Future<void> write(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  Future<String?> read() async => (await Clipboard.getData('text/plain'))?.text;
}

final clipboardProvider = Provider((ref) => const ClipboardAccess());

extension FavoritesTransfer on WidgetRef {
  /// Alle Favoriten und Ordner des aktiven Profils als Text.
  Future<String> createBackup() async {
    // Direkt aus der Datenbank: Ein Provider, den gerade niemand anzeigt, ist
    // angehalten und liefert nie, der Knopf täte dann nichts.
    final session = read(currentSessionProvider);
    final favorites = <MediaKind, List<int>>{};
    for (final kind in [MediaKind.live, MediaKind.movie, MediaKind.series]) {
      final ids = await session?.userData.favoriteIds(kind);
      favorites[kind] = [...?ids]..sort();
    }
    final folders = await read(folderRepositoryProvider)?.read() ?? const [];
    return FavoritesBackup(favorites: favorites, folders: folders).toText();
  }

  /// Speichert [text] als Datei. Liefert die Meldung dazu, `null` bei Abbruch.
  Future<String?> saveBackup(String text) async {
    final dialogs = read(backupDialogsProvider);
    if (dialogs != null) {
      try {
        return await dialogs.save('denns-iptv-favoriten.json', text)
            ? tr('Favoriten gesichert.')
            : null;
      } on Object {
        // Ohne Dialog (etwa fehlt er unter Linux) an die feste Stelle.
      }
    }
    try {
      final file = await read(backupFileProvider)();
      await file.writeAsString(text);
      return tr('Gesichert in {0}', [file.path]);
    } on Object {
      return tr('Die Datei konnte nicht geschrieben werden.');
    }
  }

  /// Holt den Text einer Sicherung. `cancelled`, wenn der Nutzer abbricht,
  /// sonst `text`, oder `null`, wenn es keine gibt.
  Future<({bool cancelled, String? text})> loadBackup() async {
    final dialogs = read(backupDialogsProvider);
    if (dialogs != null) {
      try {
        final text = await dialogs.open();
        return (cancelled: text == null, text: text);
      } on FormatException {
        return (cancelled: false, text: '');
      } on Object {
        // Siehe saveBackup.
      }
    }
    try {
      final file = await read(backupFileProvider)();
      final text = await file.exists() ? await file.readAsString() : null;
      return (cancelled: false, text: text);
    } on Object {
      return (cancelled: false, text: null);
    }
  }

  /// Spielt eine Sicherung ein, ohne Vorhandenes zu löschen. Liefert die
  /// Anzahl der Favoriten und Ordner, `null` bei fremdem Text.
  Future<({int favorites, int folders})?> restoreBackup(String text) async {
    final backup = FavoritesBackup.parse(text);
    final session = read(currentSessionProvider);
    if (backup == null || session == null) return null;
    var count = 0;
    for (final MapEntry(:key, :value) in backup.favorites.entries) {
      for (final id in value) {
        await session.userData.setFavorite(key, id, favorite: true);
        count++;
      }
    }
    await read(foldersProvider.notifier).mutate((r) => r.merge(backup.folders));
    return (favorites: count, folders: backup.folders.length);
  }
}
