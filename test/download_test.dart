import 'dart:async';
import 'dart:io';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/download/download_manager.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Kleiner Server, der Dateien mit Range-Unterstützung ausliefert.
class _FileServer {
  _FileServer(this.bytes);

  final List<int> bytes;
  late final HttpServer server;
  final ranges = <String?>[];
  final paths = <String>[];

  /// Bricht nach so vielen Bytes ab, solange gesetzt.
  int? cutAfter;
  bool ignoreRange = false;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(
      server.forEach((request) async {
        final range = request.headers.value('range');
        paths.add(request.uri.path);
        ranges.add(range);
        var from = 0;
        final match = RegExp(r'bytes=(\d+)-').firstMatch(range ?? '');
        if (match != null && !ignoreRange) {
          from = int.parse(match.group(1)!);
          request.response.statusCode = 206;
        }
        final body = bytes.sublist(from);
        request.response.contentLength = body.length;
        final cut = cutAfter;
        if (cut != null) {
          request.response.add(body.sublist(0, cut));
          await request.response.flush();
          cutAfter = null;
          // Zu wenig Bytes für die genannte Länge: Dart trennt die Verbindung.
          try {
            await request.response.close();
          } on Object {
            // Gewollt.
          }
          return;
        }
        request.response.add(body);
        await request.response.close();
      }),
    );
  }

  Uri get uri => Uri.parse('http://127.0.0.1:${server.port}/film.mp4');
}

void main() {
  late Directory dir;
  late AppDatabase db;
  late _FileServer server;
  late DownloadManager manager;
  final bytes = List<int>.generate(200000, (i) => i % 251);

  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('denns_dl');
    db = AppDatabase(NativeDatabase.memory());
    server = _FileServer(bytes);
    await server.start();
    manager = DownloadManager(
      settings: SettingsRepository(db),
      profileId: 1,
      directory: () async => dir,
      resolveUri: (_) => server.uri,
    );
  });

  tearDown(() async {
    manager.dispose();
    await server.server.close(force: true);
    await db.close();
    await dir.delete(recursive: true);
  });

  DownloadEntry entry() => DownloadManager.newEntry(
    kind: MediaKind.movie,
    itemId: 7,
    title: 'Der: Film?',
    extension: 'mp4',
  );

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(done(), isTrue);
  }

  test('Film im eigenen Ordner mit Vorschaubild, Löschen räumt auf', () async {
    final movie = DownloadManager.newEntry(
      kind: MediaKind.movie,
      itemId: 7,
      title: 'Der: Film?',
      extension: 'mp4',
      image: '${server.uri.resolve('bild.jpg')}',
    );
    await manager.enqueue(movie);
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    final file = await manager.fileOf(manager.find(MediaKind.movie, 7)!);
    expect(file.parent.path.replaceAll('\\', '/'), endsWith('/Filme/Der Film'));
    final image = await manager.imageOf(manager.find(MediaKind.movie, 7)!);
    expect(image!.path.endsWith('Der Film [7]-poster.jpg'), isTrue);
    expect(image.existsSync(), isTrue);

    await manager.remove('movie:7');
    final left = dir.listSync(recursive: true);
    expect(left.map((e) => e.path.replaceAll('\\', '/').split('/').last), [
      'Filme',
    ]);
  });

  test('Folgen liegen unter Serien, Staffel und mit den Bildern', () async {
    final image = '${server.uri.resolve('bild.jpg')}';
    for (final id in [1, 2]) {
      await manager.enqueue(
        DownloadManager.newEntry(
          kind: MediaKind.episode,
          itemId: id,
          title: 'Die Serie',
          subtitle: 'S1 F$id',
          extension: 'mp4',
          seriesId: 3,
          season: 1,
          episode: id,
          image: image,
          thumb: image,
        ),
      );
    }
    await until(() => manager.entries.value.every((e) => e.isDone));
    List<String> files() => [
      for (final f in dir.listSync(recursive: true).whereType<File>())
        f.path.replaceAll('\\', '/').substring(dir.path.length + 1),
    ]..sort();
    expect(files(), [
      'Serien/Die Serie/Staffel 1/Die Serie - S1 F1 [1]-thumb.jpg',
      'Serien/Die Serie/Staffel 1/Die Serie - S1 F1 [1].mp4',
      'Serien/Die Serie/Staffel 1/Die Serie - S1 F2 [2]-thumb.jpg',
      'Serien/Die Serie/Staffel 1/Die Serie - S1 F2 [2].mp4',
      'Serien/Die Serie/poster.jpg',
    ]);
    // Das Serienbild bleibt, bis die letzte Folge gelöscht ist.
    await manager.remove('episode:1');
    expect(files(), contains('Serien/Die Serie/poster.jpg'));
    await manager.remove('episode:2');
    expect(files(), isEmpty);
  });

  test('Alle Bilder kommen vor dem ersten Video', () async {
    for (final id in [1, 2]) {
      await manager.enqueue(
        DownloadManager.newEntry(
          kind: MediaKind.episode,
          itemId: id,
          title: 'Die Serie',
          subtitle: 'S1 F$id',
          extension: 'mp4',
          seriesId: 3,
          season: 1,
          episode: id,
          image: '${server.uri.resolve('serie.jpg')}',
          thumb: '${server.uri.resolve('folge$id.jpg')}',
        ),
      );
    }
    await until(() => manager.entries.value.every((e) => e.isDone));
    final paths = [for (final p in server.paths) p.split('/').last];
    expect(paths.indexOf('folge2.jpg'), lessThan(paths.indexOf('film.mp4')));
    expect(paths.indexOf('serie.jpg'), lessThan(paths.indexOf('film.mp4')));
  });

  test('Downloads früherer Versionen bleiben an ihrem Platz', () async {
    final old = DownloadEntry.fromJson(const {
      'kind': 'movie',
      'itemId': 7,
      'title': 'Alt',
      'extension': 'mp4',
      'fileName': 'Alt [7].mp4',
      'state': 'done',
    })!;
    final file = await manager.fileOf(old);
    expect(
      file.parent.path.replaceAll('\\', '/'),
      dir.path.replaceAll('\\', '/'),
    );
    expect(await manager.imageOf(old), isNull);
  });

  test('Nach einem Verbindungsfehler geht es von selbst weiter', () async {
    manager.dispose();
    manager = DownloadManager(
      settings: SettingsRepository(db),
      profileId: 1,
      directory: () async => dir,
      resolveUri: (_) => server.uri,
      retryDelay: const Duration(milliseconds: 100),
    );
    server.cutAfter = 40000;
    await manager.enqueue(entry());
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    expect(server.ranges.last, startsWith('bytes='));
    final done = manager.find(MediaKind.movie, 7)!;
    expect(await (await manager.fileOf(done)).readAsBytes(), bytes);
  });

  test(
    'Auch andere Fehler und ein Neustart führen zu neuen Versuchen',
    () async {
      var broken = 3;
      manager.dispose();
      DownloadManager create() => DownloadManager(
        settings: SettingsRepository(db),
        profileId: 1,
        // Der Speicherort ist erst beim vierten Versuch beschreibbar.
        directory: () async =>
            broken-- > 0 ? throw const FileSystemException('nicht da') : dir,
        resolveUri: (_) => server.uri,
        retryDelay: const Duration(milliseconds: 50),
      );
      manager = create();
      await manager.enqueue(entry());
      await until(() => manager.find(MediaKind.movie, 7)!.isDone);
      await manager.remove('movie:7');

      broken = 1;
      manager.dispose();
      manager = DownloadManager(
        settings: SettingsRepository(db),
        profileId: 1,
        directory: () async => throw const FileSystemException('nicht da'),
        resolveUri: (_) => server.uri,
        retryDelay: const Duration(hours: 1),
      );
      await manager.enqueue(entry());
      await until(
        () => manager.find(MediaKind.movie, 7)!.state == DownloadState.failed,
      );
      expect(manager.willRetry('movie:7'), isTrue);

      // Neu gestartet: der gescheiterte Download läuft von selbst wieder an.
      manager.dispose();
      broken = 0;
      manager = create();
      await manager.load();
      await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    },
  );

  test('Von Hand gelöschte Dateien verschwinden aus der Liste', () async {
    await manager.enqueue(entry());
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    await manager.pruneMissing();
    expect(manager.entries.value, hasLength(1));
    await (await manager.fileOf(manager.find(MediaKind.movie, 7)!)).delete();
    await manager.pruneMissing();
    expect(manager.entries.value, isEmpty);
  });

  test('Lädt eine Datei vollständig und benennt sie sicher', () async {
    await manager.enqueue(entry());
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    final done = manager.find(MediaKind.movie, 7)!;
    expect(done.fileName, 'Der Film [7].mp4');
    expect(done.total, bytes.length);
    final file = await manager.fileOf(done);
    expect(await file.readAsBytes(), bytes);
    expect(File('${file.path}.part').existsSync(), isFalse);
  });

  test('Nach einem Abbruch geht es an der Stelle weiter', () async {
    server.cutAfter = 50000;
    await manager.enqueue(entry());
    await until(
      () => manager.find(MediaKind.movie, 7)!.state == DownloadState.failed,
    );
    final part = File(
      '${(await manager.fileOf(manager.find(MediaKind.movie, 7)!)).path}.part',
    );
    expect(part.lengthSync(), greaterThan(0));
    expect(part.lengthSync(), lessThan(bytes.length));

    await manager.resume('movie:7');
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    expect(server.ranges.last, startsWith('bytes='));
    expect(
      await (await manager.fileOf(manager.find(MediaKind.movie, 7)!))
          .readAsBytes(),
      bytes,
    );
  });

  test('Ignoriert der Server Range, beginnt die Datei von vorn', () async {
    server.cutAfter = 30000;
    await manager.enqueue(entry());
    await until(
      () => manager.find(MediaKind.movie, 7)!.state == DownloadState.failed,
    );
    server.ignoreRange = true;
    await manager.resume('movie:7');
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);
    expect(
      await (await manager.fileOf(manager.find(MediaKind.movie, 7)!))
          .readAsBytes(),
      bytes,
    );
  });

  test('Eintrag und Dateien lassen sich entfernen und neu laden', () async {
    await manager.enqueue(entry());
    await until(() => manager.find(MediaKind.movie, 7)!.isDone);

    final again = DownloadManager(
      settings: SettingsRepository(db),
      profileId: 1,
      directory: () async => dir,
      resolveUri: (_) => server.uri,
    );
    await again.load();
    expect(again.find(MediaKind.movie, 7)!.isDone, isTrue);
    again.dispose();

    final file = await manager.fileOf(manager.find(MediaKind.movie, 7)!);
    await manager.remove('movie:7');
    expect(manager.entries.value, isEmpty);
    expect(file.existsSync(), isFalse);
  });

  test('Ein Download beim Beenden gilt danach als angehalten', () {
    final running = entry().copyWith(state: DownloadState.running);
    expect(
      DownloadEntry.fromJson(running.toJson())!.state,
      DownloadState.paused,
    );
    expect(DownloadEntry.fromJson({'kind': 'movie'}), isNull);
  });
}
