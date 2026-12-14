import 'dart:convert';
import 'dart:io';

import 'package:denns_iptv/features/remote/remote_input.dart';
import 'package:denns_iptv/features/remote/remote_server.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';

class _Client {
  _Client(this.port);

  final int port;
  final _http = HttpClient();
  final cookies = <Cookie>[];

  Future<(int, String)> post(String path, [Object? body]) async {
    final request = await _http.post('127.0.0.1', port, path);
    request.headers.contentType = ContentType.json;
    request.cookies.addAll(cookies);
    request.write(jsonEncode(body ?? {}));
    final response = await request.close();
    cookies.addAll(response.cookies);
    return (response.statusCode, await utf8.decodeStream(response));
  }

  Future<(int, String)> get(String path) async {
    final request = await _http.get('127.0.0.1', port, path);
    final response = await request.close();
    return (response.statusCode, await utf8.decodeStream(response));
  }
}

void main() {
  group('Server', () {
    late RemoteServer server;
    late _Client client;
    final keys = <String>[];
    final texts = <String>[];
    var hasField = true;

    setUpAll(() => HttpOverrides.global = null);

    setUp(() async {
      keys.clear();
      texts.clear();
      hasField = true;
      server = RemoteServer(
        pin: '4711',
        lockTime: const Duration(milliseconds: 300),
        onKey: (key) {
          keys.add(key);
          return key != 'unbekannt';
        },
        onText: (text) {
          texts.add(text);
          return hasField;
        },
      );
      await server.start(address: InternetAddress.loopbackIPv4);
      client = _Client(server.port!);
    });
    tearDown(() => server.stop());

    test('Seite ist ohne PIN erreichbar, Befehle nicht', () async {
      final (status, body) = await client.get('/');
      expect(status, 200);
      expect(body, contains('Fernbedienung'));
      expect((await client.post('/api/key', {'key': 'up'})).$1, 401);
      expect(keys, isEmpty);
    });

    test('Mit richtiger PIN gehen Tasten und Text durch', () async {
      expect((await client.post('/api/login', {'pin': '4711'})).$1, 200);
      expect((await client.post('/api/ping')).$1, 200);
      expect((await client.post('/api/key', {'key': 'up'})).$1, 200);
      expect((await client.post('/api/key', {'key': 'unbekannt'})).$1, 400);
      expect((await client.post('/api/key', {'key': 5})).$1, 400);
      expect(keys, ['up', 'unbekannt']);

      expect((await client.post('/api/text', {'text': 'Hallo'})).$1, 200);
      hasField = false;
      expect((await client.post('/api/text', {'text': 'Hallo'})).$1, 409);
      expect(
        (await client.post('/api/text', {'text': 'x' * 501})).$1,
        409,
        reason: 'zu lang',
      );
      expect(texts, ['Hallo', 'Hallo']);
    });

    test('Falsche PIN: nach drei Versuchen gesperrt, danach wieder frei', () async {
      for (var i = 0; i < 3; i++) {
        expect((await client.post('/api/login', {'pin': '0000'})).$1, 403);
      }
      // Auch die richtige PIN gilt während der Sperre nicht.
      expect((await client.post('/api/login', {'pin': '4711'})).$1, 429);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect((await client.post('/api/login', {'pin': '4711'})).$1, 200);
      expect((await client.post('/api/key', {'key': 'ok'})).$1, 200);
    });

    test('Nach dem Beenden ist die Anmeldung ungültig', () async {
      await client.post('/api/login', {'pin': '4711'});
      final port = server.port!;
      await server.stop();
      await server.start(port: port, address: InternetAddress.loopbackIPv4);
      // Neue Verbindung mit demselben Cookie.
      final again = _Client(port)..cookies.addAll(client.cookies);
      expect((await again.post('/api/key', {'key': 'up'})).$1, 401);
    });
  });

  testWidgets('Tasten und Text vom Handy wirken wie die Fernbedienung', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, isTv: true);
    await app.addProfile('Anna');
    await app.start();
    await app.waitFor(find.text('1.234 Sender'));
    expect(app.focusedText, contains('Live-TV'));
    expect(pressRemoteKey('right'), isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.focusedText, contains('Filme'));
    expect(pressRemoteKey('down'), isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.focusedText, isNot(contains('Filme')));
    expect(pressRemoteKey('gibtsnicht'), isFalse);
    // OK öffnet wie auf der Fernbedienung.
    expect(pressRemoteKey('up'), isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(pressRemoteKey('ok'), isTrue);
    await app.waitFor(find.text('Filme'));
  });

  testWidgets('Text landet im angewählten Eingabefeld', (tester) async {
    final app = await AppHarness.create(tester, isTv: true);
    await app.start();
    await app.waitFor(find.text('Server-URL'));
    // Auf dem Fernseher ist das Feld nur angewählt, nicht geöffnet.
    expect(setRemoteText('Wohnzimmer'), isTrue);
    await tester.pump();
    expect(find.text('Wohnzimmer'), findsOneWidget);
  });
}
