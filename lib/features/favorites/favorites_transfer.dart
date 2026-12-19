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
import '../../data/repositories/favorites_match.dart';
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
    // Selbst angeordnete Favoriten wandern in ihrer Reihenfolge mit.
    final ordered = <MediaKind>{};
    for (final kind in favorites.keys.toList()) {
      final order =
          await read(folderRepositoryProvider)?.favoriteOrder(kind) ?? const [];
      if (order.isEmpty) continue;
      ordered.add(kind);
      favorites[kind] = inOrder(favorites[kind]!, order, (id) => id);
    }
    final names = <String, String>{};
    for (final MapEntry(key: kind, value: ids) in favorites.entries) {
      final catalog = await session?.catalog.names(kind) ?? const {};
      for (final id in [
        ...ids,
        for (final folder in folders) ...folder.idsOf(kind),
      ]) {
        if (catalog[id] case final name?) {
          names[FavoriteFolder.key(kind, id)] = name;
        }
      }
    }
    return FavoritesBackup(
      favorites: favorites,
      folders: folders,
      names: names,
      ordered: ordered,
    ).toText();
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

  /// Ob es etwas gibt, das beim Einspielen verloren gehen könnte.
  Future<bool> hasFavoritesOrFolders() async {
    final session = read(currentSessionProvider);
    for (final kind in FavoriteFolder.kinds) {
      final ids = await session?.userData.favoriteIds(kind);
      if (ids != null && ids.isNotEmpty) return true;
    }
    final folders = await read(folderRepositoryProvider)?.read();
    return folders != null && folders.isNotEmpty;
  }

  /// Spielt eine Sicherung ein. Mit [keep] kommt sie zum Vorhandenen hinzu,
  /// sonst ersetzt sie Favoriten und Ordner. Zugeordnet wird über den Namen, damit es auch bei einem anderen Anbieter passt. Liefert die
  /// Anzahl der Favoriten und Ordner und die nicht gefundenen Einträge, `null`
  /// bei fremdem Text.
  Future<({int favorites, int folders, int missing})?> restoreBackup(
    String text, {
    bool keep = true,
  }) async {
    final backup = FavoritesBackup.parse(text);
    final session = read(currentSessionProvider);
    if (backup == null || session == null) return null;
    final matchers = <MediaKind, NameMatcher>{
      for (final kind in [MediaKind.live, MediaKind.movie, MediaKind.series])
        kind: NameMatcher(await session.catalog.names(kind)),
    };
    final missing = <String>{};
    int? resolve(MediaKind kind, int id) {
      final key = FavoriteFolder.key(kind, id);
      final found = matchers[kind]!.resolve(id, backup.names[key]);
      if (found == null) missing.add(key);
      return found;
    }

    var count = 0;
    for (final MapEntry(:key, :value) in backup.favorites.entries) {
      final restored = <int>[];
      for (final id in value) {
        final found = resolve(key, id);
        if (found == null) continue;
        await session.userData.setFavorite(key, found, favorite: true);
        restored.add(found);
        count++;
      }
      // Gibt es hier keinen der Favoriten, bleibt alles, wie es ist.
      final replaced = !keep && (restored.isNotEmpty || value.isEmpty);
      if (replaced) {
        for (final id in await session.userData.favoriteIds(key)) {
          if (!restored.contains(id)) {
            await session.userData.setFavorite(key, id, favorite: false);
          }
        }
      }
      if (backup.ordered.contains(key)) {
        await read(folderRepositoryProvider)?.setFavoriteOrder(key, restored);
      } else if (replaced) {
        await read(folderRepositoryProvider)?.setFavoriteOrder(key, const []);
      }
    }
    final resolved = [
      for (final folder in backup.folders)
        folder.copyWith(
          entries: {
            for (final entry in folder.entries)
              for (final kind in matchers.keys)
                if (entry.startsWith('${kind.name}:'))
                  if (int.tryParse(entry.substring(kind.name.length + 1))
                      case final id?)
                    if (resolve(kind, id) case final found?)
                      FavoriteFolder.key(kind, found),
          },
        ),
    ];
    if (keep) {
      await read(foldersProvider.notifier).mutate((r) => r.merge(resolved));
    } else {
      // Fand sich hier keiner der Sender eines Ordners, etwa vor dem Laden der
      // Liste, bleibt ein vorhandener mit diesem Namen, wie er ist.
      final existing = {
        for (final f
            in await read(folderRepositoryProvider)?.read() ??
                const <FavoriteFolder>[])
          (f.kind, f.name): f,
      };
      final folders = [
        for (final (index, folder) in resolved.indexed)
          folder.entries.isEmpty && backup.folders[index].entries.isNotEmpty
              ? existing[(folder.kind, folder.name)] ?? folder
              : folder,
      ];
      await read(foldersProvider.notifier).mutate((r) => r.replaceAll(folders));
    }
    return (
      favorites: count,
      folders: resolved.length,
      missing: missing.length,
    );
  }
}
