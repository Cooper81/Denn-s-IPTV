import 'dart:typed_data';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/nas/nas_client.dart';
import 'package:denns_iptv/data/repositories/user_data_repository.dart';
import 'package:denns_iptv/features/nas/watch_sync.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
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
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase dbA;
  late AppDatabase dbB;
  setUp(() {
    dbA = AppDatabase(NativeDatabase.memory());
    dbB = AppDatabase(NativeDatabase.memory());
  });
  Future<UserDataRepository> device(AppDatabase db, int profileId) async {
    // Der Verlauf gehört zu einem Profil.
    await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: Value(profileId),
            name: 'Anna',
            serverUrl: 'http://anbieter.example',
            username: 'anna',
            status: 'Active',
            isTrial: false,
            activeConnections: 0,
            maxConnections: 1,
          ),
        );
    return UserDataRepository(db, profileId);
  }

  tearDown(() async {
    await dbA.close();
    await dbB.close();
  });

  const root = '/Medien/Filme';
  const account = 'http://anbieter.example|anna';
  const hour = Duration(hours: 1);

  Future<bool> sync(UserDataRepository data, _Nas nas, {String? who}) =>
      WatchHistorySync(data)
          .sync(nas, root: root, profile: who ?? 'Anna', account: account);

  test('Der Verlauf wandert über das NAS auf ein anderes Gerät', () async {
    final nas = _Nas();
    // Die Geräte haben ihre Profile unter verschiedenen Nummern.
    final a = await device(dbA, 1);
    final b = await device(dbB, 7);
    await a.saveProgress(
      const WatchedItem.movie(itemId: 5, title: 'Der Film', extension: 'mkv'),
      position: const Duration(minutes: 20),
      duration: hour,
    );
    await a.saveProgress(
      const WatchedItem.episode(
        itemId: 11,
        seriesId: 3,
        season: 1,
        episode: 2,
        title: 'Die Serie',
        subtitle: 'Folge 2',
        extension: 'mkv',
      ),
      position: const Duration(minutes: 59),
      duration: hour,
    );

    expect(await sync(a, nas), isFalse, reason: 'hier ist nichts Neues');
    expect(nas.files, hasLength(1));
    expect(nas.files.keys.single, startsWith('$root/.denns-iptv-verlauf-anna'));

    expect(await sync(b, nas), isTrue);
    final movie = (await b.progressOf(MediaKind.movie, 5))!;
    expect(movie.positionMs, const Duration(minutes: 20).inMilliseconds);
    expect(movie.profileId, 7);
    final episode = (await b.progressOf(MediaKind.episode, 11))!;
    expect(episode.completed, isTrue);
    expect(episode.subtitle, 'Folge 2');
    expect(episode.seriesId, 3);

    // Auf dem zweiten Gerät weiter geschaut: Der neuere Stand gewinnt.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await b.saveProgress(
      const WatchedItem.movie(itemId: 5, title: 'Der Film', extension: 'mkv'),
      position: const Duration(minutes: 40),
      duration: hour,
    );
    await sync(b, nas);
    expect(await sync(a, nas), isTrue);
    expect(
      (await a.progressOf(MediaKind.movie, 5))!.positionMs,
      const Duration(minutes: 40).inMilliseconds,
    );
  });

  test('Anderes Profil oder anderer Anbieter, andere Datei', () async {
    final nas = _Nas();
    final a = await device(dbA, 1);
    await a.saveProgress(
      const WatchedItem.movie(itemId: 5, title: 'Der Film', extension: 'mkv'),
      position: const Duration(minutes: 20),
      duration: hour,
    );
    await sync(a, nas);
    await sync(a, nas, who: 'Ben');
    expect(nas.files, hasLength(2));
    expect(
      WatchHistorySync.fileName('Anna', account: 'x|y'),
      isNot(WatchHistorySync.fileName('Anna', account: 'x|z')),
    );
  });

  test('Ohne NAS oder Schreibrecht bleibt der Stand hier', () async {
    final nas = _Nas();
    final a = await device(dbA, 1);
    await a.saveProgress(
      const WatchedItem.movie(itemId: 5, title: 'Der Film', extension: 'mkv'),
      position: const Duration(minutes: 20),
      duration: hour,
    );
    nas.offline = true;
    expect(await sync(a, nas), isFalse);
    nas.offline = false;
    nas.readOnly = true;
    await sync(a, nas);
    expect(nas.files, isEmpty);
    expect(await a.progressOf(MediaKind.movie, 5), isNotNull);
  });

  test('Die Verlaufsdatei liegt im Wurzelordner der Freigabe', () {
    expect(WatchSyncRunner.shareRoot('/Medien/Filme/Serien'), '/Medien');
    expect(WatchSyncRunner.shareRoot('/Medien'), '/Medien');
    expect(WatchSyncRunner.shareRoot('/'), '/');
  });
}
