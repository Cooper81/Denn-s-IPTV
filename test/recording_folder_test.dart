import 'dart:io';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/providers.dart';
import 'package:denns_iptv/data/recording/recording_manager.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/features/recordings/recording_providers.dart';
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
    temp = Directory.systemTemp.createTempSync('denns_aufnahme');
  });
  tearDown(() async {
    container.dispose();
    await db.close();
    temp.deleteSync(recursive: true);
  });

  test('Eigener Aufnahme-Ordner wird gemerkt und genutzt', () async {
    expect(await container.read(customRecordingFolderProvider.future), isNull);
    final target = '${temp.path}${Platform.pathSeparator}Aufnahmen';
    final notifier = container.read(customRecordingFolderProvider.notifier);
    expect(await notifier.set(target), isTrue);
    expect(Directory(target).existsSync(), isTrue);
    expect(
      await container.read(settingsRepositoryProvider).readAll(),
      containsPair('recording.directory', target),
    );
    expect((await container.read(recordingDirectoryProvider)()).path, target);
    expect(await container.read(recordingFolderLabelProvider.future), target);

    expect(await notifier.set(null), isTrue);
    expect(await container.read(customRecordingFolderProvider.future), isNull);
  });

  test('Nicht beschreibbarer Ordner wird abgelehnt', () async {
    final file = File('${temp.path}${Platform.pathSeparator}datei')
      ..writeAsStringSync('x');
    final notifier = container.read(customRecordingFolderProvider.notifier);
    expect(
      await notifier.set('${file.path}${Platform.pathSeparator}unter'),
      isFalse,
    );
  });

  test('NAS-Ziel wird gemerkt und beim Start wieder gelesen', () async {
    expect(await container.read(nasRecordTargetProvider.future), isNull);
    await container
        .read(nasRecordTargetProvider.notifier)
        .set(const NasRecordTarget(serverId: 3, folder: '/Medien/Aufnahmen'));
    final text = (await container
        .read(settingsRepositoryProvider)
        .readAll())['recording.nas'];
    expect(text, contains('/Medien/Aufnahmen'));

    final again = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(SettingsRepository(db)),
      ],
    );
    addTearDown(again.dispose);
    final target = await again.read(nasRecordTargetProvider.future);
    expect(target?.serverId, 3);
    expect(target?.folder, '/Medien/Aufnahmen');

    await again.read(nasRecordTargetProvider.notifier).set(null);
    expect(await again.read(nasRecordTargetProvider.future), isNull);
  });
}
