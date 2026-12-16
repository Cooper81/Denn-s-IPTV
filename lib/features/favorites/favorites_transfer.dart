import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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
    final favorites = <MediaKind, List<int>>{};
    for (final kind in [MediaKind.live, MediaKind.movie, MediaKind.series]) {
      favorites[kind] = (await read(favoriteIdsProvider(kind).future)).toList()
        ..sort();
    }
    final folders = await read(foldersProvider.future);
    return FavoritesBackup(favorites: favorites, folders: folders).toText();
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
