import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/repositories/folder_repository.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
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
      final sport = await folders.create('Sport', MediaKind.live);
      // Gleicher Name ergibt denselben Ordner.
      expect((await folders.create(' Sport ', MediaKind.live)).id, sport.id);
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
      expect(await FolderRepository(SettingsRepository(db), 2).read(), isEmpty);
      await folders.delete(sport.id);
      expect(await folders.read(), isEmpty);
    });

    test('Eintrag aus einem Ordner in einen anderen verschieben', () async {
      final sport = await folders.create('Sport', MediaKind.live);
      final kinder = await folders.create('Kinder', MediaKind.live);
      await folders.toggle(sport.id, MediaKind.live, 5);
      await folders.toggle(sport.id, MediaKind.live, 6);
      await folders.toggle(kinder.id, MediaKind.live, 5);

      await folders.move(sport.id, kinder.id, MediaKind.live, 6);
      var read = await folders.read();
      expect(read[0].idsOf(MediaKind.live), [5]);
      expect(read[1].idsOf(MediaKind.live), unorderedEquals([5, 6]));

      // Liegt der Eintrag schon im Ziel, bleibt er dort genau einmal.
      await folders.move(sport.id, kinder.id, MediaKind.live, 5);
      read = await folders.read();
      expect(read[0].idsOf(MediaKind.live), isEmpty);
      expect(read[1].idsOf(MediaKind.live), unorderedEquals([5, 6]));

      // Gleicher Ordner oder unbekanntes Ziel ändern nichts an den anderen.
      await folders.move(kinder.id, kinder.id, MediaKind.live, 5);
      expect((await folders.read())[1].idsOf(MediaKind.live), hasLength(2));
    });

    test('Reihenfolge im Ordner anordnen und behalten', () async {
      final sport = await folders.create('Sport', MediaKind.live);
      for (final id in [1, 2, 3, 4]) {
        await folders.toggle(sport.id, MediaKind.live, id);
      }
      await folders.toggle(sport.id, MediaKind.movie, 9);
      // Ohne Anordnung zählt die angezeigte Sortierung.
      var folder = (await folders.read()).single;
      expect(folder.custom, isFalse);
      expect(folder.arranged([4, 2, 1, 3], MediaKind.live, (id) => id), [
        4,
        2,
        1,
        3,
      ]);

      // Angezeigt wird zum Beispiel 4, 3, 2, 1: Die 1 rückt eine Stelle vor.
      await folders.place(sport.id, MediaKind.live, 1, 2, shown: [4, 3, 2, 1]);
      folder = (await folders.read()).single;
      expect(folder.custom, isTrue);
      expect(folder.idsOf(MediaKind.live), [4, 3, 1, 2]);
      expect(folder.idsOf(MediaKind.movie), [9], reason: 'andere Bereiche');
      expect(folder.arranged([2, 1, 3, 4], MediaKind.live, (id) => id), [
        4,
        3,
        1,
        2,
      ]);

      await folders.place(sport.id, MediaKind.live, 2, 0, shown: [4, 3, 1, 2]);
      await folders.place(sport.id, MediaKind.live, 4, 99, shown: [2, 4, 3, 1]);
      expect((await folders.read()).single.idsOf(MediaKind.live), [2, 3, 1, 4]);
      // Fremde Einträge ändern nichts.
      await folders.place(sport.id, MediaKind.live, 77, 0, shown: [2, 3, 1, 4]);
      expect((await folders.read()).single.idsOf(MediaKind.live), [2, 3, 1, 4]);

      // Die Anordnung übersteht eine Sicherung.
      final backup = FavoritesBackup.parse(
        FavoritesBackup(folders: await folders.read()).toText(),
      )!;
      expect(backup.folders.single.custom, isTrue);
      expect(backup.folders.single.idsOf(MediaKind.live), [2, 3, 1, 4]);
    });

    test('Favoriten selbst anordnen', () async {
      expect(await folders.favoriteOrder(MediaKind.live), isEmpty);
      expect(inOrder([3, 1, 2], const [], (id) => id), [3, 1, 2]);

      // Angezeigt 1, 2, 3: die 1 rückt ans Ende.
      await folders.placeFavorite(MediaKind.live, 1, 2, shown: [1, 2, 3]);
      final order = await folders.favoriteOrder(MediaKind.live);
      expect(order, [2, 3, 1]);
      // Ein neuer Favorit steht hinten.
      expect(inOrder([9, 1, 2, 3], order, (id) => id), [2, 3, 1, 9]);
      expect(await folders.favoriteOrder(MediaKind.movie), isEmpty);

      // Die Reihenfolge übersteht eine Sicherung.
      final backup = FavoritesBackup.parse(
        const FavoritesBackup(
          favorites: {
            MediaKind.live: [2, 3, 1],
          },
          ordered: {MediaKind.live},
        ).toText(),
      )!;
      expect(backup.ordered, {MediaKind.live});
      expect(backup.favorites[MediaKind.live], [2, 3, 1]);
    });

    test('Alte gemischte Ordner werden je Bereich aufgeteilt', () async {
      await SettingsRepository(db).write(
        'folders.1',
        '[{"id":"a","name":"Kinder","entries":["movie:5","live:1","series:2"]},'
            '{"id":"b","name":"Leer","entries":[]}]',
      );
      final read = await folders.read();
      expect(
        [for (final f in read) '${f.id} ${f.name} ${f.kind.name}'],
        [
          'a Kinder live',
          'a-movie Kinder movie',
          'a-series Kinder series',
          'b Leer live',
        ],
      );
      expect(read[1].idsOf(MediaKind.movie), [5]);
      expect(read[1].idsOf(MediaKind.live), isEmpty);
      // Gleicher Name in einem anderen Bereich ist ein eigener Ordner.
      final other = await folders.create('Leer', MediaKind.movie);
      expect(other.id, isNot('b'));
      // Gespeichert bleibt die Aufteilung.
      expect(await folders.read(), hasLength(5));
    });

    test('Kaputte Daten ergeben keine Ordner statt eines Absturzes', () async {
      await SettingsRepository(db).write('folders.1', '{kaputt');
      expect(await folders.read(), isEmpty);
      await SettingsRepository(db).write('folders.1', '[1, {"id": 3}]');
      expect(await folders.read(), isEmpty);
    });

    test('Einspielen auf einem Gerät ohne eigene Ordner', () async {
      final fresh = FolderRepository(SettingsRepository(db), 99);
      await fresh.merge(const [
        FavoriteFolder(
          id: 'a',
          name: 'Sport',
          kind: MediaKind.live,
          entries: {'live:1'},
        ),
      ]);
      expect((await fresh.read()).single.entries, {'live:1'});
    });

    test('Sicherung lässt sich lesen und legt Ordner zusammen', () async {
      final sport = await folders.create('Sport', MediaKind.live);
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

      // Behalten: Nichts geht verloren und nichts kommt doppelt.
      await folders.toggle(sport.id, MediaKind.live, 3);
      await folders.create('Kinder', MediaKind.live);
      await folders.merge(backup.folders);
      var read = await folders.read();
      expect(read.map((f) => f.name), ['Sport', 'Kinder']);
      expect(read.first.idsOf(MediaKind.live), unorderedEquals([1, 3]));

      // Ersetzen: genau der Stand der Sicherung.
      await folders.replaceAll(backup.folders);
      read = await folders.read();
      expect(read.single.name, 'Sport');
      expect(read.single.idsOf(MediaKind.live), [1]);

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
      final folder = await repository.create('Lieblinge', MediaKind.live);
      await repository.toggle(folder.id, MediaKind.live, 2);
    }());
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('LIVE-TV'));
    await app.waitFor(find.text('Lieblinge'));
    await tester.tap(find.text('Lieblinge'));
    await app.waitFor(find.text('Sender 2'));
    expect(find.text('Sender 1'), findsNothing);
    expect(find.text('Sender 3'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  });

  testWidgets('Sender im Ordner per Ziehen anordnen', (tester) async {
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
      final lieblinge = await repository.create('Lieblinge', MediaKind.live);
      for (final id in [1, 2, 3]) {
        await repository.toggle(lieblinge.id, MediaKind.live, id);
      }
    }());
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('LIVE-TV'));
    await app.waitFor(find.text('Lieblinge'));
    await tester.tap(find.text('Lieblinge'));
    await app.waitFor(find.text('Sender 3'));
    double top(String name) => tester.getTopLeft(find.text(name).first).dy;
    expect(top('Sender 1'), lessThan(top('Sender 2')));

    // Sender 1 an den drei Streifen zwei Zeilen nach unten ziehen.
    final handles = find.byIcon(Icons.menu_rounded);
    expect(handles, findsNWidgets(3));
    await tester.drag(handles.first, const Offset(0, 200));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(top('Sender 2'), lessThan(top('Sender 3')));
    expect(top('Sender 3'), lessThan(top('Sender 1')));
    final folder = (await FolderRepository(
      SettingsRepository(app.db),
      1,
    ).read()).single;
    expect(folder.idsOf(MediaKind.live), [2, 3, 1]);
  });

  testWidgets('Sender aus einem Ordner in einen anderen verschieben', (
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
      final lieblinge = await repository.create('Lieblinge', MediaKind.live);
      await repository.create('Kinder', MediaKind.live);
      await repository.toggle(lieblinge.id, MediaKind.live, 2);
    }());
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('LIVE-TV'));
    await app.waitFor(find.text('Lieblinge'));
    await tester.tap(find.text('Lieblinge'));
    await app.waitFor(find.text('Sender 2'));

    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is AppIconButton && w.label == 'Sender 2 zu Ordner',
      ),
    );
    await app.waitFor(find.text('Zu Ordner hinzufügen'));
    await tester.tap(find.text('In anderen Ordner verschieben'));
    await app.waitFor(find.text('In Ordner verschieben'));
    // Der Ordner, aus dem verschoben wird, steht nicht zur Auswahl.
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Lieblinge'),
      ),
      findsNothing,
    );
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('Kinder')),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    final folders = await FolderRepository(
      SettingsRepository(app.db),
      1,
    ).read();
    expect(folders.firstWhere((f) => f.name == 'Lieblinge').entries, isEmpty);
    expect(
      folders.firstWhere((f) => f.name == 'Kinder').idsOf(MediaKind.live),
      [2],
    );
    expect(find.text('Sender 2'), findsNothing);
  });

  testWidgets('Filme im Ordner per Ziehen auf ein anderes Cover anordnen', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, size: const Size(1200, 800));
    app.server.responses.addAll({
      'get_vod_categories': [
        {'category_id': '1', 'category_name': 'Action'},
      ],
      'get_vod_streams': [
        for (var i = 1; i <= 4; i++)
          {
            'stream_id': i,
            'name': 'Film $i',
            'category_id': '1',
            'container_extension': 'mkv',
          },
      ],
    });
    await app.addProfile('Anna');
    await app.complete(() async {
      final repository = FolderRepository(SettingsRepository(app.db), 1);
      final lieblinge = await repository.create('Lieblinge', MediaKind.movie);
      for (final id in [1, 2, 3, 4]) {
        await repository.toggle(lieblinge.id, MediaKind.movie, id);
      }
    }());
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('FILME'));
    await app.waitFor(find.text('Lieblinge'));
    await tester.tap(find.text('Lieblinge'));
    await app.waitFor(find.text('Film 4'));

    // Film 1 an den Streifen auf das Cover von Film 3 ziehen.
    final handles = find.byIcon(Icons.menu_rounded);
    expect(handles, findsNWidgets(4));
    final target = tester.getCenter(find.text('Film 3'));
    await tester.timedDragFrom(
      tester.getCenter(handles.first),
      target - tester.getCenter(handles.first),
      const Duration(milliseconds: 400),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    final folder = (await FolderRepository(
      SettingsRepository(app.db),
      1,
    ).read()).single;
    expect(folder.idsOf(MediaKind.movie), [2, 3, 1, 4]);
    expect(folder.custom, isTrue);
  });

  testWidgets('Favoriten per Ziehen anordnen', (tester) async {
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
      for (final id in [1, 2, 3]) {
        await app.db
            .into(app.db.favorites)
            .insert(
              FavoritesCompanion.insert(
                profileId: 1,
                kind: MediaKind.live,
                itemId: id,
                addedAt: DateTime(2026),
              ),
            );
      }
    }());
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('LIVE-TV'));
    await app.waitFor(find.text('Sender 3'));
    double top(String name) => tester.getTopLeft(find.text(name).first).dy;

    final handles = find.byIcon(Icons.menu_rounded);
    expect(handles, findsNWidgets(3));
    await tester.drag(handles.first, const Offset(0, 200));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    final order = await FolderRepository(
      SettingsRepository(app.db),
      1,
    ).favoriteOrder(MediaKind.live);
    expect(order.length, 3);
    expect(top('Sender ${order.first}'), lessThan(top('Sender ${order.last}')));
    expect(order, isNot([1, 2, 3]));
  });
}
