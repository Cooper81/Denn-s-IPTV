import 'dart:io';
import 'dart:typed_data';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/nas/nas_client.dart';
import 'package:denns_iptv/data/nas/nas_proxy.dart';
import 'package:denns_iptv/data/nas/nas_server.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/features/nas/nas_providers.dart';
import 'package:drift/native.dart';
import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';
import 'data/fake_xtream_server.dart' show MemoryPasswordStore;

class _FakeNas implements NasClient {
  _FakeNas(this.bytes);

  final Uint8List bytes;
  bool closed = false;

  @override
  Future<List<NasEntry>> list(String path) async => switch (path) {
    '/' => const [
      NasEntry(name: 'Filme', path: '/Filme', isDirectory: true),
    ],
    '/Filme' => const [
      NasEntry(name: 'Serien', path: '/Filme/Serien', isDirectory: true),
      NasEntry(name: 'Film.mkv', path: '/Filme/Film.mkv', isDirectory: false, size: 3000000),
      NasEntry(name: 'notiz.txt', path: '/Filme/notiz.txt', isDirectory: false),
    ],
    _ => const [],
  };

  @override
  Future<int> sizeOf(String path) async => bytes.length;

  @override
  Stream<Uint8List> read(String path, int start, int end) async* {
    // In Stücken, wie ein echtes Netzwerk.
    for (var i = start; i < end; i += 64) {
      yield Uint8List.sublistView(bytes, i, i + 64 > end ? end : i + 64);
    }
  }

  @override
  Future<void> makeDirectories(String path) => throw UnimplementedError();

  @override
  Future<int?> sizeOrNull(String path) => throw UnimplementedError();

  @override
  Future<NasWriter> openWrite(String path, {required bool truncate}) =>
      throw UnimplementedError();

  @override
  Future<void> rename(String from, String to) => throw UnimplementedError();

  @override
  Future<void> delete(String path) => throw UnimplementedError();

  @override
  Future<void> close() async => closed = true;
}

// find.byTooltip kennt nur das alte Tooltip aus package:flutter.
Finder _iconButton(String label) =>
    find.byWidgetPredicate((w) => w is AppIconButton && w.label == label);

void main() {
  group('Einrichtung', () {
    late AppDatabase db;
    late NasRepository repository;
    final passwords = MemoryPasswordStore();

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      repository = NasRepository(SettingsRepository(db), passwords);
    });
    tearDown(() => db.close());

    test('Server speichern, ändern und löschen samt Passwort', () async {
      final saved = await repository.save(
        const NasServer(id: 0, name: 'Heim', host: '192.168.1.20', username: 'anna'),
        password: 'geheim',
      );
      expect(saved.id, 1);
      expect(await repository.passwordOf(saved), 'geheim');
      final second = await repository.save(
        const NasServer(id: 0, name: 'PC', host: 'pc.local', username: ''),
      );
      expect(second.id, 2);

      // Leeres Passwort lässt das alte stehen.
      await repository.save(saved.copyWith(share: 'Filme'));
      expect(await repository.passwordOf(saved), 'geheim');
      expect((await repository.read()).first.share, 'Filme');

      await repository.delete(saved);
      expect((await repository.read()).map((s) => s.name), ['PC']);
      expect(await repository.passwordOf(saved), '');
    });

    test('Kaputte Daten ergeben eine leere Liste', () async {
      await SettingsRepository(db).write('nas.servers', '[{"id": "x"}, 5]');
      expect(await repository.read(), isEmpty);
    });
  });

  group('Proxy', () {
    late HttpClient http;
    late NasProxy proxy;
    final bytes = Uint8List.fromList(List.generate(1000, (i) => i % 256));

    setUpAll(() => HttpOverrides.global = null);
    setUp(() {
      http = HttpClient();
      final nas = _FakeNas(bytes);
      proxy = NasProxy((_) async => nas);
    });
    tearDown(() async {
      http.close(force: true);
      await proxy.close();
    });

    Future<(HttpClientResponse, List<int>)> get(Uri uri, [String? range]) async {
      final request = await http.getUrl(uri);
      if (range != null) request.headers.set('range', range);
      final response = await request.close();
      final body = <int>[];
      await response.forEach(body.addAll);
      return (response, body);
    }

    test('Liefert die ganze Datei und Ausschnitte', () async {
      final url = await proxy.urlFor(1, '/Filme/Film.mkv');
      expect(url.host, '127.0.0.1');
      expect(url.pathSegments.last, 'Film.mkv');

      var (response, body) = await get(url);
      expect(response.statusCode, 200);
      expect(body, bytes);
      expect(response.headers.value('accept-ranges'), 'bytes');

      (response, body) = await get(url, 'bytes=100-199');
      expect(response.statusCode, 206);
      expect(response.headers.value('content-range'), 'bytes 100-199/1000');
      expect(body, bytes.sublist(100, 200));

      (response, body) = await get(url, 'bytes=900-');
      expect(body, bytes.sublist(900));

      (response, body) = await get(url, 'bytes=-50');
      expect(body, bytes.sublist(950));

      (response, _) = await get(url, 'bytes=5000-');
      expect(response.statusCode, 416);
    });

    test('Fremde Adressen werden abgewiesen', () async {
      final url = await proxy.urlFor(1, '/x.mkv');
      final other = url.replace(path: '/etc/passwd', query: 'p=/x.mkv');
      expect((await get(other)).$1.statusCode, 404);
      final noPath = url.replace(query: '');
      expect((await get(noPath)).$1.statusCode, 404);
    });
  });

  testWidgets('Server einrichten, Ordner öffnen und Video abspielen', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    final nas = _FakeNas(Uint8List(256));
    app.overrides.add(
      nasClientFactoryProvider.overrideWithValue((server, password) async {
        expect(server.host, 'nas.local');
        expect(password, 'pw');
        return nas;
      }),
    );
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await tester.tap(_iconButton('Einstellungen'));
    await app.waitFor(find.text('NAS öffnen'));
    await tester.ensureVisible(find.text('NAS öffnen'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('NAS öffnen'));
    await app.waitFor(find.text('Server hinzufügen'));
    await tester.tap(find.text('Server hinzufügen'));
    await app.waitFor(find.text('Adresse'));

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Heim-NAS');
    await tester.enterText(fields.at(1), 'nas.local');
    await tester.enterText(fields.at(2), 'Filme');
    await tester.enterText(fields.at(3), 'anna');
    await tester.enterText(fields.at(4), 'pw');
    await tester.tap(find.text('Speichern'));
    await app.waitFor(find.text('nas.local · Filme'));

    await tester.tap(find.text('Heim-NAS'));
    await app.waitFor(find.text('Film.mkv'));
    expect(find.text('Serien'), findsOneWidget);
    expect(find.text('notiz.txt'), findsNothing, reason: 'nur Videos');

    await tester.tap(find.text('Film.mkv'));
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 20 && app.played.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    final request = app.played.single;
    expect(request.title, 'Film');
    expect(request.isLive, isFalse);
    expect(request.uri.host, '127.0.0.1');
    expect(request.uri.pathSegments.last, 'Film.mkv');
    expect(request.uri.queryParameters['p'], '/Filme/Film.mkv');
  });
}
