import 'dart:convert';

import 'package:denns_iptv/core/utils/search_text.dart';
import 'package:denns_iptv/data/xtream/xtream_client.dart';
import 'package:denns_iptv/data/xtream/xtream_credentials.dart';
import 'package:denns_iptv/data/xtream/xtream_exception.dart';
import 'package:denns_iptv/data/xtream/xtream_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_xtream_server.dart';

Matcher throwsXtream(XtreamError error) =>
    throwsA(isA<XtreamException>().having((e) => e.error, 'error', error));

void main() {
  group('Server-Adresse', () {
    const valid = {
      'example.com': 'http://example.com',
      ' example.com:8080/ ': 'http://example.com:8080',
      'https://example.com': 'https://example.com',
      'http://example.com:8080/get.php?username=a&password=b&type=m3u':
          'http://example.com:8080',
      'http://example.com/panel/player_api.php': 'http://example.com/panel',
    };
    for (final MapEntry(:key, :value) in valid.entries) {
      test(key, () => expect(XtreamCredentials.normalizeServerUrl(key), value));
    }
    for (final input in ['', '   ', 'ftp://example.com', 'http://', 'a b']) {
      test('"$input" wird abgelehnt', () {
        expect(
          () => XtreamCredentials.normalizeServerUrl(input),
          throwsXtream(XtreamError.invalidServerUrl),
        );
      });
    }
  });

  test('Stream-Adressen maskieren Sonderzeichen', () {
    const base = 'http://example.com:8080/panel';
    const credentials = XtreamCredentials(
      serverUrl: base,
      username: 'a/b',
      password: 'p#1?',
    );
    expect('${credentials.liveUri(5)}', '$base/live/a%2Fb/p%231%3F/5.ts');
    expect(
      '${credentials.movieUri(6, 'mkv')}',
      '$base/movie/a%2Fb/p%231%3F/6.mkv',
    );
    expect(credentials.apiUri({'action': 'x'}).queryParameters, {
      'username': 'a/b',
      'password': 'p#1?',
      'action': 'x',
    });
    final catchUp = credentials.catchUpUri(
      5,
      serverStart: '2026-01-31:20-15',
      duration: const Duration(minutes: 89, seconds: 30),
    );
    expect(catchUp.pathSegments.skip(1), [
      'timeshift',
      'a/b',
      'p#1?',
      '90',
      '2026-01-31:20-15',
      '5.ts',
    ]);
  });

  test('Suchform ignoriert Großschreibung und Akzente', () {
    expect(foldForSearch('ÜBER Straße Çelik Łódź'), 'uber strasse celik lodz');
  });

  group('Modelle', () {
    test('Serie mit Folgen als Objekt, Liste und flacher Liste', () {
      Map<String, Object> episode(int id, int season, String number) => {
        'id': '$id',
        'season': season,
        'episode_num': number,
        'title': 'F$id',
        'info': <Object>[],
      };
      final shapes = <Object>[
        {
          '2': [episode(3, 2, '1')],
          '1': [episode(2, 1, '2'), episode(1, 1, '1')],
        },
        [
          [episode(2, 1, '2'), episode(1, 1, '1')],
          [episode(3, 2, '1')],
        ],
        [episode(3, 2, '1'), episode(2, 1, '2'), episode(1, 1, '1')],
      ];
      for (final shape in shapes) {
        final json = jsonEncode({
          'info': <Object>[],
          'seasons': [
            {'season_number': 2, 'name': 'Finale'},
          ],
          'episodes': shape,
        });
        final details = XtreamSeriesDetails.fromJson(
          jsonDecode(json) as Map<String, dynamic>,
        );
        expect(details.seasons.map((s) => s.name), ['Staffel 1', 'Finale']);
        expect(details.episodeAfter(1)?.id, 2);
        expect(details.episodeAfter(2)?.id, 3, reason: 'nächste Staffel');
        expect(details.episodeAfter(3), isNull);
      }
    });

    test('Film mit Laufzeit als Text und leerem info', () {
      final details = XtreamMovieDetails.fromJson({
        'info': <String, dynamic>{
          'duration': '01:32:10',
          'rating': '7,5',
          'backdrop_path': ['', 'http://bild'],
        },
        'movie_data': <String, dynamic>{'container_extension': 'mkv'},
      });
      expect(
        details.duration,
        const Duration(hours: 1, minutes: 32, seconds: 10),
      );
      expect(details.info.rating, 7.5);
      expect(details.info.backdrop, 'http://bild');
      expect(details.extension, 'mkv');
      final empty = XtreamMovieDetails.fromJson({'info': <Object>[]});
      expect(empty.info.plot, isNull);
    });

    test('EPG-Texte mit und ohne Base64', () {
      XtreamProgram parse(String title) => XtreamProgram.fromJson({
        'title': title,
        'start': '2026-01-31 20:15:00',
        'start_timestamp': '1769886900',
        'stop_timestamp': 1769892300,
        'has_archive': 1,
      })!;
      final program = parse(base64.encode(utf8.encode('Über den Wolken')));
      expect(program.title, 'Über den Wolken');
      expect(program.serverStart, '2026-01-31:20-15');
      expect(program.hasArchive, isTrue);
      expect(parse('News').title, 'News');
      expect(parse('Tagesschau!').title, 'Tagesschau!');
    });
  });

  group('Client', () {
    late FakeXtreamServer server;
    late XtreamClient client;

    setUp(() async {
      server = await FakeXtreamServer.start();
      client = XtreamClient(
        server.credentials,
        retryDelay: Duration.zero,
        receiveTimeout: const Duration(milliseconds: 500),
      );
    });
    tearDown(() async {
      client.close();
      await server.close();
    });

    test('liest die Kontodaten', () async {
      final account = await client.authenticate();
      expect(account.status, 'Active');
      expect(account.maxConnections, 2);
      expect(account.isTrial, isFalse);
      expect(account.expiresAt, DateTime.utc(2100));
    });

    test('meldet falsche Zugangsdaten', () async {
      final wrong = XtreamClient(
        XtreamCredentials(
          serverUrl: server.url,
          username: 'anna',
          password: 'falsch',
        ),
      );
      addTearDown(wrong.close);
      await expectLater(
        wrong.authenticate(),
        throwsXtream(XtreamError.unauthorized),
      );
      await expectLater(
        wrong.channels(),
        throwsXtream(XtreamError.forbidden),
        reason: 'darf nicht als leere Senderliste gelten',
      );
    });

    test('liest Sender trotz gemischter Datentypen', () async {
      server.responses['get_live_streams'] = [
        {
          'stream_id': '7',
          'num': 1,
          'name': ' Das Erste ',
          'stream_icon': '',
          'epg_channel_id': null,
          'category_id': null,
          'category_ids': [4],
          'tv_archive': 1,
          'tv_archive_duration': '3',
        },
        {'name': 'ohne Kennung'},
        'Unsinn',
      ];
      final channel = (await client.channels()).single;
      expect(channel.id, 7);
      expect(channel.name, 'Das Erste');
      expect(channel.categoryId, '4');
      expect(channel.logo, isNull);
      expect(channel.archiveDays, 3);
    });

    test('wiederholt bei Serverfehlern', () async {
      server.responses['get_series'] = <Object>[];
      server.failures.addAll([502, 503]);
      expect(await client.series(), isEmpty);
      expect(server.count('get_series'), 3);
    });

    test('wiederholt bei 403 nicht', () async {
      server.failures.add(403);
      await expectLater(client.series(), throwsXtream(XtreamError.forbidden));
      expect(server.requests, hasLength(1));
    });

    test('erkennt HTML, Fehlerobjekte und leere Antworten', () async {
      for (final body in ['<html>Wartung</html>', '', '{"error":"x"}']) {
        server.responses['get_series'] = body;
        await expectLater(
          client.series(),
          throwsXtream(XtreamError.invalidResponse),
          reason: body,
        );
      }
    });

    test('bricht langsame Antworten ab', () async {
      server.delay = const Duration(seconds: 2);
      await expectLater(
        client.authenticate(),
        throwsXtream(XtreamError.timeout),
      );
    });

    test('Fehlertexte enthalten keine Zugangsdaten', () async {
      await server.close();
      try {
        await client.authenticate();
        fail('Fehler erwartet');
      } on XtreamException catch (exception) {
        expect(exception.error, XtreamError.unreachable);
        expect('$exception', isNot(contains('geheim')));
      }
    });
  });
}
