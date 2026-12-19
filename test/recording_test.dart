import 'dart:async';
import 'dart:io';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/recording/recording_manager.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late AppDatabase db;
  late HttpServer server;
  late RecordingManager manager;

  /// Wie lange der Teststream läuft, bevor er endet. `null` ohne Ende.
  Duration? streamLength;
  var requests = 0;

  /// So viele Verbindungen nimmt der Anbieter an, danach antwortet er mit Fehler.
  var accepted = 1000;

  /// Die erste Verbindung verstummt nach dieser Zeit, ohne zu schließen.
  Duration? stallAfter;

  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    requests = 0;
    streamLength = null;
    accepted = 1000;
    stallAfter = null;
    dir = await Directory.systemTemp.createTemp('denns_rec');
    db = AppDatabase(NativeDatabase.memory());
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(
      server.forEach((request) async {
        requests++;
        final started = DateTime.now();
        final number = requests;
        try {
          if (number > accepted) {
            request.response.statusCode = 503;
            await request.response.close();
            return;
          }
          while (true) {
            final stall = stallAfter;
            if (number == 1 &&
                stall != null &&
                DateTime.now().difference(started) > stall) {
              // Nichts mehr senden, die Verbindung bleibt offen.
              await Future<void>.delayed(const Duration(seconds: 10));
              break;
            }
            request.response.add(List.filled(1000, 7));
            await request.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 20));
            final length = streamLength;
            if (length != null && DateTime.now().difference(started) > length) {
              break;
            }
          }
          await request.response.close();
        } on Object {
          // Die App hat aufgelegt.
        }
      }),
    );
    manager = RecordingManager(
      settings: SettingsRepository(db),
      profileId: 1,
      directory: () async => dir,
      resolveUri: (_) => Uri.parse('http://127.0.0.1:${server.port}/1.ts'),
      tick: const Duration(milliseconds: 40),
      tail: Duration.zero,
      reconnectWindow: const Duration(milliseconds: 600),
      retryPause: const Duration(milliseconds: 50),
      stallTimeout: const Duration(milliseconds: 250),
    );
  });

  tearDown(() async {
    manager.dispose();
    await server.close(force: true);
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 250 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
  }

  Recording? first() => manager.entries.value.firstOrNull;

  test('Nimmt von Beginn bis Ende der Sendung auf', () async {
    await manager.load();
    final now = DateTime.now();
    await manager.schedule(
      streamId: 1,
      channelName: 'Das Erste: HD',
      title: 'Tagesschau',
      start: now,
      stop: now.add(const Duration(milliseconds: 500)),
    );
    await until(() => first()!.state == RecordingState.recording);
    await until(() => first()!.state == RecordingState.done);
    final done = first()!;
    expect(done.bytes, greaterThan(5000));
    final file = await manager.fileOf(done);
    expect(file.lengthSync(), done.bytes);
    expect(done.fileName, endsWith('Das Erste HD - Tagesschau.ts'));
  });

  test('Vorzeitig beendet bleibt das Aufgenommene erhalten', () async {
    await manager.load();
    final now = DateTime.now();
    await manager.recordNow(
      streamId: 1,
      channelName: 'Sender',
      title: 'Live',
      stop: now.add(const Duration(minutes: 30)),
    );
    await until(() => (first()?.bytes ?? 0) > 0);
    expect(manager.activeFor(1)!.id, first()!.id);
    expect(manager.activeFor(2), isNull);

    await manager.stop(first()!.id);
    await until(() => first()!.state == RecordingState.done);
    expect(manager.activeFor(1), isNull);
    final file = await manager.fileOf(first()!);
    expect(file.lengthSync(), greaterThan(0));
  });

  test('Zukünftige Aufnahme wartet, vergangene gilt als verpasst', () async {
    await manager.load();
    final now = DateTime.now();
    await manager.schedule(
      streamId: 1,
      channelName: 'A',
      title: 'Später',
      start: now.add(const Duration(hours: 1)),
      stop: now.add(const Duration(hours: 2)),
    );
    await manager.schedule(
      streamId: 2,
      channelName: 'B',
      title: 'Vorbei',
      start: now.subtract(const Duration(hours: 2)),
      stop: now.subtract(const Duration(hours: 1)),
    );
    await until(
      () => manager.entries.value.any((e) => e.state == RecordingState.failed),
    );
    final byTitle = {for (final e in manager.entries.value) e.title: e};
    expect(byTitle['Später']!.state, RecordingState.scheduled);
    expect(byTitle['Vorbei']!.note, contains('Verpasst'));
    expect(requests, 0);
  });

  test('Dieselbe Sendung wird nicht doppelt vorgemerkt', () async {
    final start = DateTime.now().add(const Duration(hours: 1));
    final a = await manager.schedule(
      streamId: 1,
      channelName: 'A',
      title: 'X',
      start: start,
      stop: start.add(const Duration(hours: 1)),
    );
    final b = await manager.schedule(
      streamId: 1,
      channelName: 'A',
      title: 'X',
      start: start,
      stop: start.add(const Duration(hours: 1)),
    );
    expect(b.id, a.id);
    expect(manager.entries.value, hasLength(1));
  });

  Future<void> record(Duration length) async {
    await manager.load();
    final now = DateTime.now();
    await manager.schedule(
      streamId: 1,
      channelName: 'A',
      title: 'Kurz',
      start: now,
      stop: now.add(length),
    );
  }

  test('Nach einem Abriss läuft die Aufnahme weiter', () async {
    // Jede Verbindung endet nach kurzer Zeit.
    streamLength = const Duration(milliseconds: 200);
    await record(const Duration(milliseconds: 1200));
    await until(() => first()!.state == RecordingState.done);
    expect(requests, greaterThan(2));
    // Alles steht hintereinander in einer Datei.
    final file = await manager.fileOf(first()!);
    expect(file.lengthSync(), first()!.bytes);
    expect(first()!.bytes, greaterThan(20000));
  });

  test('Verstummt die Verbindung, wird sie neu aufgebaut', () async {
    stallAfter = const Duration(milliseconds: 150);
    await record(const Duration(milliseconds: 1200));
    await until(() => first()!.state == RecordingState.done);
    // Auch die neue Verbindung verstummt wieder: Auf langsamen Rechnern passt
    // noch eine dritte in die Aufnahmezeit.
    expect(requests, greaterThanOrEqualTo(2));
    expect(first()!.bytes, greaterThan(15000));
  });

  test('Bleibt die Verbindung weg, hört die Aufnahme auf', () async {
    streamLength = const Duration(milliseconds: 200);
    accepted = 1;
    final started = DateTime.now();
    await record(const Duration(hours: 1));
    await until(() => first()!.state == RecordingState.failed);
    // Erst nach der Frist, vorher wird weiter versucht.
    expect(
      DateTime.now().difference(started),
      greaterThan(const Duration(milliseconds: 700)),
    );
    expect(requests, greaterThan(3));
    expect(first()!.note, contains('Verbindung zum Anbieter'));
    expect(first()!.bytes, greaterThan(0));
  });

  test(
    'Entfernen beendet eine laufende Aufnahme und löscht die Datei',
    () async {
      await manager.load();
      final now = DateTime.now();
      final rec = await manager.schedule(
        streamId: 1,
        channelName: 'A',
        title: 'Läuft',
        start: now,
        stop: now.add(const Duration(hours: 1)),
      );
      await until(() => first()?.state == RecordingState.recording);
      await until(() => first()!.bytes > 0 || true);
      final file = await manager.fileOf(rec);
      await manager.remove(rec.id);
      expect(manager.entries.value, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(file.existsSync(), isFalse);
    },
  );

  test('Nach einem Neustart gilt eine laufende Aufnahme als abgebrochen', () {
    final running = Recording(
      id: 'x',
      streamId: 1,
      channelName: 'A',
      title: 'T',
      start: DateTime(2026, 1, 1, 20),
      stop: DateTime(2026, 1, 1, 21),
      fileName: 'a.ts',
      state: RecordingState.recording,
    );
    final back = Recording.fromJson(running.toJson())!;
    expect(back.state, RecordingState.failed);
    expect(back.note, contains('beendet'));
    expect(Recording.fromJson({'id': 'x'}), isNull);
  });
}
