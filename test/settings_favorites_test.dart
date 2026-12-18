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
      final folder = await repository.create('Sport');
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

    await tapAndSettle(tester, 'Aus Zwischenablage einspielen');
    expect(find.textContaining('Ordner eingespielt'), findsOneWidget);

    await tapAndSettle(tester, 'In Datei sichern');
    expect(FavoritesBackup.parse(dialogs.saved!)!.folders, hasLength(1));
    expect(find.text('Favoriten gesichert.'), findsOneWidget);

    await tapAndSettle(tester, 'Aus Datei einspielen');
    expect(find.textContaining('Ordner eingespielt'), findsOneWidget);

    await tapAndSettle(tester, 'Favoriten & Ordner');
    expect(find.text('Ordner verwalten'), findsOneWidget);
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
}
