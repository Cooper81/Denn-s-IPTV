import 'dart:io';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/providers.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/features/downloads/download_folder.dart';
import 'package:denns_iptv/features/downloads/download_providers.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late Directory temp;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(SettingsRepository(db)),
      ],
    );
    temp = Directory.systemTemp.createTempSync('denns_ordner');
  });
  tearDown(() async {
    container.dispose();
    await db.close();
    temp.deleteSync(recursive: true);
  });

  test('Eigener Download-Ordner wird gemerkt und genutzt', () async {
    expect(await container.read(customDownloadFolderProvider.future), isNull);

    final target = '${temp.path}${Platform.pathSeparator}Filme';
    final notifier = container.read(customDownloadFolderProvider.notifier);
    expect(await notifier.set(target), isTrue);
    // Der Ordner wurde angelegt und wird beim nächsten Start wieder gelesen.
    expect(Directory(target).existsSync(), isTrue);
    expect(
      await container.read(settingsRepositoryProvider).readAll(),
      containsPair('download.directory', target),
    );
    final directory = await container.read(downloadDirectoryProvider)();
    expect(directory.path, target);

    // Zurück zum Standard.
    expect(await notifier.set(null), isTrue);
    expect(await container.read(customDownloadFolderProvider.future), isNull);
  });

  test('Nicht beschreibbarer Ordner wird abgelehnt', () async {
    final file = File('${temp.path}${Platform.pathSeparator}datei')
      ..writeAsStringSync('x');
    final notifier = container.read(customDownloadFolderProvider.notifier);
    // Unter einer Datei lässt sich kein Ordner anlegen.
    expect(
      await notifier.set('${file.path}${Platform.pathSeparator}unter'),
      isFalse,
    );
    expect(await container.read(customDownloadFolderProvider.future), isNull);
  });
}
