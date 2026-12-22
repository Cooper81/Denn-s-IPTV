import 'dart:convert';
import 'dart:typed_data';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/nas/nas_client.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/features/nas/nas_positions.dart';
import 'package:denns_iptv/features/nas/nas_progress_sync.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ein NAS im Arbeitsspeicher, auf das mehrere Geräte zugreifen.
class _Nas implements NasClient {
  final files = <String, List<int>>{};
  bool offline = false;
  bool readOnly = false;

  @override
  Future<int?> sizeOrNull(String path) async {
    if (offline) throw StateError('NAS aus');
    return files[path]?.length;
  }

  @override
  Stream<Uint8List> read(String path, int start, int end) =>
      Stream.value(Uint8List.fromList(files[path]!.sublist(start, end)));

  @override
  Future<NasWriter> openWrite(String path, {required bool truncate}) async {
    if (readOnly) throw StateError('Nur lesen');
    files[path] = [];
    return _Writer(files[path]!);
  }

  @override
  Future<void> rename(String from, String to) async =>
      files[to] = files.remove(from)!;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Writer implements NasWriter {
  _Writer(this.target);

  final List<int> target;

  @override
  Future<void> write(Uint8List data, int offset) async => target.addAll(data);

  @override
  Future<void> close() async {}
}

void main() {
  // Zwei Geräte, zwei Datenbanken.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase dbA;
  late AppDatabase dbB;
  setUp(() {
    dbA = AppDatabase(NativeDatabase.memory());
    dbB = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await dbA.close();
    await dbB.close();
  });

  const hour = Duration(hours: 1);
  const root = '/Medien/Filme';
  const film = '/Medien/Filme/Urlaub/Strand.mp4';

  test('Jedes Profil hat seinen eigenen Stand', () async {
    final settings = SettingsRepository(dbA);
    final anna = NasPositions(settings, profileId: 1);
    final ben = NasPositions(settings, profileId: 2);
    anna.recorder('1:$film')(const Duration(minutes: 20), hour);
    await anna.flush();
    expect((await anna.all()).keys, ['1:$film']);
    expect(await ben.all(), isEmpty);
  });

  test('Der Stand wandert über das NAS auf ein anderes Gerät', () async {
    final nas = _Nas();
    // Das andere Gerät kennt dasselbe NAS unter einer anderen Nummer.
    final a = NasPositions(SettingsRepository(dbA), profileId: 1);
    final b = NasPositions(SettingsRepository(dbB), profileId: 5);
    a.recorder('1:$film')(const Duration(minutes: 20), hour);
    await a.flush();

    expect(
      await NasProgressSync(a)
          .sync(nas, serverId: 1, root: root, profile: 'Anna'),
      isFalse,
      reason: 'hier ist nichts Neues',
    );
    expect(nas.files.keys, ['$root/.denns-iptv-fortschritt-anna.json']);

    final changed = await NasProgressSync(b)
        .sync(nas, serverId: 7, root: root, profile: 'Anna');
    expect(changed, isTrue);
    final seen = (await b.all())['7:$film']!;
    expect(seen.position, const Duration(minutes: 20));
    expect(seen.percent, 33);

    // Weiter geschaut: Der neuere Stand gewinnt auf beiden Seiten.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    b.recorder('7:$film')(const Duration(minutes: 59), hour);
    await b.flush();
    await NasProgressSync(b)
        .sync(nas, serverId: 7, root: root, profile: 'Anna');
    expect(
      await NasProgressSync(a)
          .sync(nas, serverId: 1, root: root, profile: 'Anna'),
      isTrue,
    );
    expect((await a.all())['1:$film']!.watched, isTrue);
    expect(await a.of('1:$film'), Duration.zero);

    // Ein anderes Profil liest eine andere Datei.
    await NasProgressSync(b).sync(nas, serverId: 7, root: root, profile: 'Ben');
    expect(nas.files.keys, hasLength(2));
    expect(
      jsonDecode(
        utf8.decode(nas.files['$root/.denns-iptv-fortschritt-anna.json']!),
      ),
      containsPair(film, isA<List<dynamic>>()),
    );
  });

  test('Ohne NAS oder Schreibrecht bleibt der Stand hier', () async {
    final nas = _Nas();
    final a = NasPositions(SettingsRepository(dbA), profileId: 1);
    a.recorder('1:$film')(const Duration(minutes: 20), hour);
    await a.flush();

    nas.offline = true;
    expect(
      await NasProgressSync(a)
          .sync(nas, serverId: 1, root: root, profile: 'Anna'),
      isFalse,
    );
    nas.offline = false;
    nas.readOnly = true;
    await NasProgressSync(a)
        .sync(nas, serverId: 1, root: root, profile: 'Anna');
    expect(nas.files, isEmpty);
    expect((await a.all()), isNotEmpty);
  });

  test('Dateiname aus dem Profilnamen', () {
    expect(
      NasProgressSync.fileName('Anna'),
      '.denns-iptv-fortschritt-anna.json',
    );
    expect(
      NasProgressSync.fileName('Papa & Mama!'),
      '.denns-iptv-fortschritt-papa_mama.json',
    );
    expect(
      NasProgressSync.fileName('!!'),
      '.denns-iptv-fortschritt-profil.json',
    );
  });
}
