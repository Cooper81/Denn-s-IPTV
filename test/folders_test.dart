import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/repositories/folder_repository.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';

void main() {
  group('Ordner-Daten', () {
    late AppDatabase db;
    late FolderRepository folders;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      folders = FolderRepository(SettingsRepository(db), 1);
    });
    tearDown(() => db.close());

    test('Ordner anlegen, füllen, umbenennen und löschen', () async {
      final sport = await folders.create('Sport');
      // Gleicher Name ergibt denselben Ordner.
      expect((await folders.create(' Sport ')).id, sport.id);
      await folders.toggle(sport.id, MediaKind.live, 5);
      await folders.toggle(sport.id, MediaKind.movie, 5);
      await folders.toggle(sport.id, MediaKind.live, 7);
      var read = (await folders.read()).single;
      expect(read.idsOf(MediaKind.live), unorderedEquals([5, 7]));
      expect(read.idsOf(MediaKind.movie), [5]);
      expect(read.idsOf(MediaKind.series), isEmpty);

      await folders.toggle(sport.id, MediaKind.live, 5);
      await folders.rename(sport.id, 'Fußball');
      read = (await folders.read()).single;
      expect(read.name, 'Fußball');
      expect(read.contains(MediaKind.live, 5), isFalse);

      // Andere Profile sehen die Ordner nicht.
      expect(
        await FolderRepository(SettingsRepository(db), 2).read(),
        isEmpty,
      );
      await folders.delete(sport.id);
      expect(await folders.read(), isEmpty);
    });

    test('Kaputte Daten ergeben keine Ordner statt eines Absturzes', () async {
      await SettingsRepository(db).write('folders.1', '{kaputt');
      expect(await folders.read(), isEmpty);
      await SettingsRepository(db).write('folders.1', '[1, {"id": 3}]');
      expect(await folders.read(), isEmpty);
    });

    test('Sicherung lässt sich lesen und legt Ordner zusammen', () async {
      final sport = await folders.create('Sport');
      await folders.toggle(sport.id, MediaKind.live, 1);
      final text = FavoritesBackup(
        favorites: const {
          MediaKind.live: [1, 2],
          MediaKind.series: [9],
        },
        folders: await folders.read(),
      ).toText();

      final backup = FavoritesBackup.parse(text)!;
      expect(backup.favorites[MediaKind.live], [1, 2]);
      expect(backup.favorites[MediaKind.movie], isEmpty);
      expect(backup.folders.single.name, 'Sport');

      // Einspielen in dasselbe Profil fügt nichts doppelt hinzu.
      await folders.toggle(sport.id, MediaKind.live, 3);
      await folders.merge(backup.folders);
      final read = (await folders.read()).single;
      expect(read.idsOf(MediaKind.live), unorderedEquals([1, 3]));

      expect(FavoritesBackup.parse('keine Sicherung'), isNull);
      expect(FavoritesBackup.parse('{"app": "anderes"}'), isNull);
    });
  });

  testWidgets('Ordner erscheint bei den Kategorien und zeigt seine Sender', (
    tester,
  ) async {
    final app = await AppHarness.create(tester);
    app.server.responses.addAll({
      'get_live_categories': [
        {'category_id': '1', 'category_name': 'Nachrichten'},
      ],
      'get_live_streams': [
        for (var i = 1; i <= 3; i++)
          {'stream_id': i, 'name': 'Sender $i', 'category_id': '1'},
      ],
    });
    await app.addProfile('Anna');
    await app.complete(() async {
      final repository = FolderRepository(SettingsRepository(app.db), 1);
      final folder = await repository.create('Lieblinge');
      await repository.toggle(folder.id, MediaKind.live, 2);
    }());
    await app.start();
    await app.waitFor(find.text('3 Sender'));
    await tester.tap(find.text('Live-TV'));
    await app.waitFor(find.text('Lieblinge'));
    await tester.tap(find.text('Lieblinge'));
    await app.waitFor(find.text('Sender 2'));
    expect(find.text('Sender 1'), findsNothing);
    expect(find.text('Sender 3'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  });
}
