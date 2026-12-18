import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/nas/nas_client.dart';
import 'package:denns_iptv/data/recording/recording_manager.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// NAS im Speicher: Dateien als Bytes, Ordner als Menge.
class _MemoryNas implements NasClient {
  @override
  Future<void> deleteEmptyFolder(String path) async {}

  final files = <String, Uint8List>{};
  final folders = <String>{};

  @override
  Future<void> makeDirectories(String path) async => folders.add(path);

  @override
  Future<int?> sizeOrNull(String path) async => files[path]?.length;

  @override
  Future<NasWriter> openWrite(String path, {required bool truncate}) async {
    files[path] = Uint8List(0);
    return _Writer(this, path);
  }

  @override
  Future<void> rename(String from, String to) async =>
      files[to] = files.remove(from)!;

  @override
  Future<void> delete(String path) async => files.remove(path);

  @override
  Future<List<NasEntry>> list(String path) async => const [];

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
  late RecordingManager manager;
  NasRecordTarget? target;
  Object? nasError;

  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    nasError = null;
    target = const NasRecordTarget(serverId: 4, folder: '/Medien/Aufnahmen/');
    db = AppDatabase(NativeDatabase.memory());
    nas = _MemoryNas();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(
      server.forEach((request) async {
        try {
          // Läuft, bis die App die Aufnahme beendet.
          while (true) {
            request.response.add(List.filled(256 * 1024, 7));
            await request.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        } on Object {
          // Die App hat aufgelegt.
        }
      }),
    );
    manager = RecordingManager(
      settings: SettingsRepository(db),
      profileId: 1,
      directory: () async => Directory.systemTemp,
      resolveUri: (_) => Uri.parse('http://127.0.0.1:${server.port}/1.ts'),
      nasTarget: () async => target,
      nasClient: (_) async {
        if (nasError != null) throw nasError!;
        return nas;
      },
      tick: const Duration(milliseconds: 40),
      tail: Duration.zero,
    );
  });

  tearDown(() async {
    manager.dispose();
    await server.close(force: true);
    await db.close();
  });

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 250 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
  }

  Recording? first() => manager.entries.value.firstOrNull;

  Future<void> recordFor(Duration length) async {
    await manager.load();
    final now = DateTime.now();
    await manager.schedule(
      streamId: 1,
      channelName: 'Sender',
      title: 'Film',
      start: now,
      stop: now.add(length),
    );
  }

  test('Nimmt direkt aufs NAS auf und merkt sich den Ort', () async {
    await recordFor(const Duration(milliseconds: 600));
    expect(first()!.isOnNas, isTrue);
    expect(first()!.nasPath, startsWith('/Medien/Aufnahmen/'));
    expect(first()!.nasPath, isNot(contains('//')));
    await until(() => first()!.state == RecordingState.done);
    expect(nas.folders, contains('/Medien/Aufnahmen/Sender'));
    expect(first()!.bytes, greaterThan(1 << 20), reason: 'mehr als ein Block');
    expect(nas.files[first()!.nasPath]!.length, first()!.bytes);
  });

  test('Spätere Änderung des Ziels betrifft nur neue Aufnahmen', () async {
    await recordFor(const Duration(milliseconds: 600));
    final path = first()!.nasPath;
    target = null;
    await until(() => first()!.state == RecordingState.done);
    expect(first()!.nasPath, path);
    final text = (await SettingsRepository(db).readAll())['recordings.1']!;
    expect(text, contains('Medien/Aufnahmen'));
  });

  test('Ohne NAS-Ziel bleibt es eine Datei auf dem Gerät', () async {
    target = null;
    await recordFor(const Duration(milliseconds: 600));
    expect(first()!.isOnNas, isFalse);
    await until(() => first()!.state == RecordingState.done);
    final file = await manager.fileOf(first()!);
    expect(file.existsSync(), isTrue);
    file.deleteSync();
    expect(nas.files, isEmpty);
  });

  test(
    'Ist das NAS nicht erreichbar, scheitert die Aufnahme mit Hinweis',
    () async {
      nasError = const SocketException('weg');
      await recordFor(const Duration(milliseconds: 600));
      await until(() => first()!.state == RecordingState.failed);
      expect(first()!.note, contains('NAS'));
    },
  );

  test('Entfernen löscht die Datei auf dem NAS', () async {
    await recordFor(const Duration(milliseconds: 600));
    await until(() => first()!.state == RecordingState.done);
    final path = first()!.nasPath!;
    expect(nas.files, contains(path));
    await manager.remove(first()!.id);
    expect(nas.files, isEmpty);
  });
}
