import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/download/download_manager.dart';
import 'package:denns_iptv/data/nas/nas_client.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// NAS im Speicher: Dateien als Bytes, Ordner als Menge.
class _MemoryNas implements NasClient {
  final files = <String, Uint8List>{};
  final folders = <String>{};

  @override
  Future<void> makeDirectories(String path) async => folders.add(path);

  @override
  Future<int?> sizeOrNull(String path) async => files[path]?.length;

  @override
  Future<NasWriter> openWrite(String path, {required bool truncate}) async {
    if (truncate || files[path] == null) files[path] = Uint8List(0);
    return _Writer(this, path);
  }

  @override
  Future<void> rename(String from, String to) async =>
      files[to] = files.remove(from)!;

  @override
  Future<void> delete(String path) async => files.remove(path);

  @override
  Future<List<NasEntry>> list(String path) async {
    final names = <String, bool>{};
    for (final entry in [...files.keys, ...folders]) {
      if (!entry.startsWith('$path/')) continue;
      final rest = entry.substring(path.length + 1);
      final slash = rest.indexOf('/');
      final name = slash < 0 ? rest : rest.substring(0, slash);
      names[name] = slash >= 0 || folders.contains('$path/$name');
    }
    return [
      for (final MapEntry(:key, :value) in names.entries)
        NasEntry(name: key, path: '$path/$key', isDirectory: value),
    ];
  }

  @override
  Future<void> deleteEmptyFolder(String path) async {
    if ((await list(path)).isEmpty) folders.remove(path);
  }

  @override
  Future<int> sizeOf(String path) async => files[path]!.length;

  @override
  Stream<Uint8List> read(String path, int start, int end) =>
      Stream.value(files[path]!.sublist(start, end));

  @override
  Future<void> close() async {}
}

class _Writer implements NasWriter {
  _Writer(this.nas, this.path);

  final _MemoryNas nas;
  final String path;

  @override
  Future<void> write(Uint8List data, int offset) async {
    final old = nas.files[path]!;
    final end = offset + data.length;
    final next = Uint8List(end > old.length ? end : old.length)
      ..setRange(0, old.length, old);
    next.setRange(offset, end, data);
    nas.files[path] = next;
  }

  @override
  Future<void> close() async {}
}

void main() {
  late AppDatabase db;
  late HttpServer server;
  late _MemoryNas nas;
  late DownloadManager manager;
  final bytes = Uint8List.fromList(
    List<int>.generate(3 * 1024 * 1024 + 123, (i) => i % 251),
  );
  final ranges = <String?>[];
  var open = 0;
  var peak = 0;
  var limit = 99;

  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    ranges.clear();
    open = 0;
    peak = 0;
    limit = 99;
    db = AppDatabase(NativeDatabase.memory());
    nas = _MemoryNas();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(
      server.forEach((request) async {
        final range = request.headers.value('range');
        ranges.add(range);
        var from = 0;
        var to = bytes.length;
        final match = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range ?? '');
        if (match != null) {
          // Mehr gleichzeitige Verbindungen lehnt der Anbieter ab.
          if (open >= limit) {
            request.response.statusCode = 403;
            await request.response.close();
            return;
          }
          from = int.parse(match.group(1)!);
          if (match.group(2)!.isNotEmpty) to = int.parse(match.group(2)!) + 1;
          request.response.statusCode = 206;
          request.response.headers.set(
            'content-range',
            'bytes $from-${to - 1}/${bytes.length}',
          );
        }
        final body = bytes.sublist(from, to);
        open++;
        peak = open > peak ? open : peak;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        open--;
        request.response.contentLength = body.length;
        request.response.add(body);
        await request.response.close();
      }),
    );
    manager = DownloadManager(
      settings: SettingsRepository(db),
      profileId: 1,
      directory: () async => Directory.systemTemp,
      resolveUri: (_) => Uri.parse('http://127.0.0.1:${server.port}/f.mkv'),
      nasTarget: () async => const NasDownloadTarget(
        serverId: 4,
        movieFolder: '/Medien/Filme',
        seriesFolder: '/Medien/Serien/',
      ),
      nasClient: (_) async => nas,
    );
  });

  tearDown(() async {
    manager.dispose();
    await server.close(force: true);
    await db.close();
  });

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(done(), isTrue);
  }

  test('Film bekommt einen eigenen Ordner auf dem NAS', () async {
    await manager.enqueue(
      DownloadManager.newEntry(
        kind: MediaKind.movie,
        itemId: 7,
        title: 'Der Film',
        extension: 'mkv',
      ),
    );
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    final done = manager.find(MediaKind.movie, 7)!;
    expect(done.isOnNas, isTrue);
    expect(done.nasPath, '/Medien/Filme/Der Film/Der Film [7].mkv');
    expect(nas.files['/Medien/Filme/Der Film/Der Film [7].mkv'], bytes);
    expect(nas.files.keys.any((k) => k.endsWith('.part')), isFalse);
    expect(nas.folders, contains('/Medien/Filme/Der Film'));
  });

  test('Folge landet im Staffel-Ordner ihrer Serie', () async {
    await manager.enqueue(
      DownloadManager.newEntry(
        kind: MediaKind.series,
        itemId: 9,
        title: 'Die: Serie',
        subtitle: 'S1 F2',
        extension: 'mkv',
        seriesId: 3,
        season: 1,
        episode: 2,
      ),
    );
    await until(() => manager.find(MediaKind.series, 9)!.isDone);
    expect(
      manager.find(MediaKind.series, 9)!.nasPath,
      '/Medien/Serien/Die Serie/Staffel 1/Die Serie - S1 F2 [9].mkv',
    );
    expect(nas.folders, contains('/Medien/Serien/Die Serie/Staffel 1'));
  });

  test('Fortsetzen beginnt hinter dem bereits geschriebenen Teil', () async {
    const path = '/Medien/Filme/Der Film/Der Film [7].mkv';
    nas.files['$path.part'] = Uint8List.sublistView(bytes, 0, 1000);
    await manager.enqueue(
      DownloadManager.newEntry(
        kind: MediaKind.movie,
        itemId: 7,
        title: 'Der Film',
        extension: 'mkv',
      ),
    );
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    expect(ranges.single, 'bytes=1000-');
    expect(nas.files[path], bytes);
  });

  test('Löschen entfernt die Datei vom NAS', () async {
    await manager.enqueue(
      DownloadManager.newEntry(
        kind: MediaKind.movie,
        itemId: 7,
        title: 'Der Film',
        extension: 'mkv',
      ),
    );
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    await manager.remove('movie:7');
    expect(nas.files, isEmpty);
    expect(manager.entries.value, isEmpty);
    // Der Ordner des Films ist weg, der gewählte Filme-Ordner bleibt.
    expect(nas.folders, isNot(contains('/Medien/Filme/Der Film')));
  });

  test('Vorschaubilder liegen neben der Folge und im Serienordner', () async {
    final image = 'http://127.0.0.1:${server.port}/bild.png?x=1';
    await manager.enqueue(
      DownloadManager.newEntry(
        kind: MediaKind.series,
        itemId: 9,
        title: 'Die Serie',
        subtitle: 'S1 F2',
        extension: 'mkv',
        seriesId: 3,
        season: 1,
        episode: 2,
        image: image,
        thumb: image,
      ),
    );
    await until(() => manager.find(MediaKind.series, 9)!.isDone);
    const series = '/Medien/Serien/Die Serie';
    expect(nas.files.keys, contains('$series/poster.png'));
    expect(
      nas.files.keys,
      contains('$series/Staffel 1/Die Serie - S1 F2 [9]-thumb.png'),
    );
    // Mit der letzten Folge verschwinden Bilder, Staffel- und Serienordner.
    await manager.remove('series:9');
    expect(nas.files, isEmpty);
    expect(nas.folders.where((f) => f.startsWith(series)), isEmpty);
  });

  test('Die Ordner bleiben, solange noch etwas darin liegt', () async {
    for (final id in [1, 2]) {
      await manager.enqueue(
        DownloadManager.newEntry(
          kind: MediaKind.series,
          itemId: id,
          title: 'Die Serie',
          subtitle: 'S1 F$id',
          extension: 'mkv',
          seriesId: 3,
          season: 1,
          episode: id,
          image: 'http://127.0.0.1:${server.port}/serie.png',
        ),
      );
    }
    await until(() => manager.entries.value.every((e) => e.isDone));
    const series = '/Medien/Serien/Die Serie';
    await manager.remove('series:1');
    expect(nas.files.keys, contains('$series/poster.png'));
    expect(nas.folders, contains('$series/Staffel 1'));

    // Eine eigene Datei des Nutzers hält die Ordner ebenfalls.
    nas.files['$series/Notiz.txt'] = Uint8List(1);
    await manager.remove('series:2');
    expect(nas.folders, isNot(contains('$series/Staffel 1')));
    expect(nas.files.keys, contains('$series/Notiz.txt'));
  });

  Future<DownloadManager> parallel() async {
    manager.dispose();
    return manager = DownloadManager(
      settings: SettingsRepository(db),
      profileId: 1,
      directory: () async => Directory.systemTemp,
      resolveUri: (_) => Uri.parse('http://127.0.0.1:${server.port}/f.mkv'),
      nasTarget: () async => const NasDownloadTarget(
        serverId: 4,
        movieFolder: '/Medien/Filme',
        seriesFolder: '/Medien/Serien/',
      ),
      nasClient: (_) async => nas,
      connections: () async => 3,
      chunkSize: 500000,
    );
  }

  DownloadEntry film() => DownloadManager.newEntry(
    kind: MediaKind.movie,
    itemId: 7,
    title: 'Der Film',
    extension: 'mkv',
  );
  const filmPath = '/Medien/Filme/Der Film/Der Film [7].mkv';

  test('Mehrere Verbindungen ergeben dieselbe Datei', () async {
    await parallel();
    await manager.enqueue(film());
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    expect(nas.files[filmPath], bytes);
    expect(peak, greaterThan(1));
    expect(manager.find(MediaKind.movie, 7)!.parts, isEmpty);
  });

  test('Erlaubt der Anbieter nur eine Verbindung, reicht die', () async {
    limit = 1;
    await parallel();
    await manager.enqueue(film());
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    expect(nas.files[filmPath], bytes);
  });
}
