import 'dart:io';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/repositories/folder_repository.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/features/favorites/favorites_transfer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';

class _Clipboard implements ClipboardAccess {
  String? text;

  @override
  Future<void> write(String value) async => text = value;

  @override
  Future<String?> read() async => text;
}

class _Dialogs implements BackupDialogs {
  String? saved;

  @override
  Future<bool> save(String name, String text) async {
    saved = text;
    return true;
  }

  @override
  Future<String?> open() async => saved;
}

void main() {
  Future<AppHarness> start(WidgetTester tester) async {
    final app = await AppHarness.create(tester);
    await app.addProfile('Anna');
    await app.complete(() async {
      final repository = FolderRepository(SettingsRepository(app.db), 1);
      final folder = await repository.create('Sport', MediaKind.live);
      await repository.toggle(folder.id, MediaKind.live, 1);
    }());
    return app;
  }

  Future<void> tapAndSettle(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  testWidgets('Einstellungen: alle Favoriten-Knöpfe tun etwas', (tester) async {
    final clipboard = _Clipboard();
    final dialogs = _Dialogs();
    final app = await start(tester);
    app.overrides.addAll([
      clipboardProvider.overrideWithValue(clipboard),
      backupDialogsProvider.overrideWithValue(dialogs),
    ]);
    await app.start();
    await app.waitForCatalog();
    await app.openSettings('FAVORITEN');

    await tapAndSettle(tester, 'In Zwischenablage kopieren');
    expect(
      FavoritesBackup.parse(clipboard.text!)!.folders.single.name,
      'Sport',
    );

    // Das Kopieren gibt die Sicherung auch im WLAN frei.
    expect(app.lan.shared, clipboard.text);
    await tapAndSettle(tester, 'Aus Zwischenablage einspielen');
    await tapAndSettle(tester, 'Ja, behalten und ergänzen');
    expect(find.textContaining('Ordner eingespielt'), findsOneWidget);

    // Auf einem anderen Gerät ist die eigene Zwischenablage leer.
    clipboard.text = null;
    await tapAndSettle(tester, 'Aus Zwischenablage einspielen');
    await tapAndSettle(tester, 'Ja, behalten und ergänzen');
    expect(find.textContaining('Ordner eingespielt'), findsOneWidget);

    await tapAndSettle(tester, 'In Datei sichern');
    expect(FavoritesBackup.parse(dialogs.saved!)!.folders, hasLength(1));
    expect(find.text('Favoriten gesichert.'), findsOneWidget);

    await tapAndSettle(tester, 'Aus Datei einspielen');
    await tapAndSettle(tester, 'Ja, behalten und ergänzen');
    expect(find.textContaining('Ordner eingespielt'), findsOneWidget);

    await tapAndSettle(tester, 'Live-TV-Ordner');
    expect(find.text('Sport (1)'), findsOneWidget);
  });

  testWidgets('Ohne Dialog liegt die Sicherung an fester Stelle', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('denns_backup');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/sicherung.json');
    final app = await start(tester);
    app.overrides.addAll([
      backupDialogsProvider.overrideWithValue(null),
      backupFileProvider.overrideWithValue(() async => file),
    ]);
    await app.start();
    await app.waitForCatalog();
    await app.openSettings('FAVORITEN');

    await tapAndSettle(tester, 'In Datei sichern');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(file.existsSync(), isTrue);
  });

  testWidgets('Einspielen ordnet über den Namen zu', (tester) async {
    final clipboard = _Clipboard();
    final app = await start(tester);
    app.server.responses.addAll({
      'get_live_categories': [
        {'category_id': '1', 'category_name': 'Alle'},
      ],
      'get_live_streams': [
        {'stream_id': 500, 'name': 'DE: Das Erste FHD', 'category_id': '1'},
        {'stream_id': 501, 'name': 'ZDF', 'category_id': '1'},
      ],
    });
    // Sicherung eines anderen Anbieters: andere Nummern, gleiche Namen.
    clipboard.text = FavoritesBackup(
      favorites: const {
        MediaKind.live: [1, 2, 3],
      },
      folders: const [
        FavoriteFolder(
          id: 'x',
          name: 'Öffentlich',
          kind: MediaKind.live,
          entries: {'live:2', 'live:3', 'live:1'},
          custom: true,
        ),
      ],
      names: const {
        'live:1': 'Das Erste HD',
        'live:2': '[DE] ZDF',
        'live:3': 'Gibt es nicht',
      },
    ).toText();
    app.overrides.add(clipboardProvider.overrideWithValue(clipboard));
    await app.start();
    await app.waitForCatalog();
    await app.openSettings('FAVORITEN');
    await tapAndSettle(tester, 'Aus Zwischenablage einspielen');
    await tapAndSettle(tester, 'Ja, behalten und ergänzen');

    expect(
      find.textContaining('1 Einträge gibt es hier nicht'),
      findsOneWidget,
    );
    final folders = await FolderRepository(
      SettingsRepository(app.db),
      1,
    ).read();
    final imported = folders.firstWhere((f) => f.name == 'Öffentlich');
    expect(imported.idsOf(MediaKind.live), [501, 500]);
    expect(imported.custom, isTrue);
    final favorites = await app.db.select(app.db.favorites).get();
    expect(favorites.map((f) => f.itemId), unorderedEquals([500, 501]));
  });

  testWidgets('Ersetzen übernimmt genau den Stand der Sicherung', (
    tester,
  ) async {
    final clipboard = _Clipboard();
    final app = await start(tester);
    clipboard.text = const FavoritesBackup(
      favorites: {MediaKind.live: []},
      folders: [FavoriteFolder(id: 'x', name: 'Neu', kind: MediaKind.live)],
    ).toText();
    app.overrides.add(clipboardProvider.overrideWithValue(clipboard));
    await app.start();
    await app.waitForCatalog();
    await app.openSettings('FAVORITEN');
    await tapAndSettle(tester, 'Aus Zwischenablage einspielen');
    await tapAndSettle(tester, 'Nein, ersetzen');

    final folders = await FolderRepository(
      SettingsRepository(app.db),
      1,
    ).read();
    expect(folders.map((f) => f.name), ['Neu']);
  });

  testWidgets('Eine leere Sicherung löscht nichts', (tester) async {
    final clipboard = _Clipboard();
    final app = await start(tester);
    clipboard.text = const FavoritesBackup().toText();
    app.overrides.add(clipboardProvider.overrideWithValue(clipboard));
    await app.start();
    await app.waitForCatalog();
    await app.openSettings('FAVORITEN');
    await tapAndSettle(tester, 'Aus Zwischenablage einspielen');

    expect(find.textContaining('Die Sicherung ist leer'), findsOneWidget);
    expect(find.text('Nein, ersetzen'), findsNothing);
    final folders = await FolderRepository(
      SettingsRepository(app.db),
      1,
    ).read();
    expect(folders.single.name, 'Sport');
  });
}
