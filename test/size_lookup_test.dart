import 'dart:async';
import 'dart:io';

import 'package:denns_iptv/data/download/size_lookup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  final requests = <String>[];
  Uri uri(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    requests.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(
      server.forEach((request) async {
        requests.add('${request.method} ${request.uri.path}');
        final response = request.response;
        switch (request.uri.path) {
          case '/head':
            // Ein Server ohne Bereichsunterstützung schickt alles.
            response.contentLength = 3900;
            if (request.method != 'HEAD') response.write('x' * 3900);
          case '/headonly' when request.method == 'GET':
            response.statusCode = 405;
          case '/headonly':
            response.contentLength = 5000;
          case '/range':
            response.statusCode = 206;
            response.headers.set('content-range', 'bytes 0-0/1234567');
            response.contentLength = 1;
            response.write('x');
          default:
            response.statusCode = 404;
        }
        await response.close();
      }),
    );
  });

  tearDown(() => server.close(force: true));

  test('Größe aus der Antwort, danach aus dem Speicher', () async {
    final lookup = SizeLookup();
    expect(await lookup.sizeOf('movie:1', uri('/head')), 3900);
    expect(await lookup.sizeOf('movie:1', uri('/head')), 3900);
    expect(requests, ['GET /head']);
  });

  test('Größe aus dem Bereich einer Antwort mit 206', () async {
    final lookup = SizeLookup();
    expect(await lookup.sizeOf('movie:2', uri('/range')), 1234567);
    expect(requests, ['GET /range']);
  });

  test('Erlaubt der Server den Bereich nicht, hilft HEAD', () async {
    final lookup = SizeLookup();
    expect(await lookup.sizeOf('movie:4', uri('/headonly')), 5000);
    expect(requests, ['GET /headonly', 'HEAD /headonly']);
  });

  test('Fehlt die Datei, gibt es keine Größe', () async {
    final lookup = SizeLookup();
    expect(await lookup.sizeOf('movie:3', uri('/nichts')), isNull);
  });

  test('Staffelgröße nach Laufzeit oder Anzahl geschätzt', () {
    const m = Duration(minutes: 40);
    expect(estimateSeasonBytes(1000, [m, m, m, m]), 4000);
    expect(
      estimateSeasonBytes(1000, [m, const Duration(minutes: 20), m]),
      2500,
    );
    // Eine Laufzeit fehlt: dann zählt die Anzahl.
    expect(estimateSeasonBytes(1000, [m, null, m]), 3000);
    expect(estimateSeasonBytes(1000, []), 1000);
  });
}
