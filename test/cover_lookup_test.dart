import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:denns_iptv/data/cover/cover_lookup.dart';
import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// So lang wie die Token von TMDB.
final _token = 'ey${'x' * 200}';

void main() {
  late AppDatabase db;
  late HttpServer server;
  late CoverLookup lookup;
  final terms = <String>[];

  setUpAll(() => HttpOverrides.global = null);

  Future<void> startServer() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(
      server.forEach((request) async {
        final q = request.uri.queryParameters;
        terms.add('${request.uri.path}?${q['q'] ?? q['query']}');
        final Object body = switch (request.uri.path) {
          '/tvmaze/search/shows' when q['q'] == 'Dexter' => [
            {
              'show': {
                'name': 'Dexter',
                'premiered': '2006-10-01',
                'image': {'medium': 'http://x/b/medium.jpg'},
              },
            },
          ],
          '/tmdb/search/movie'
              when (q['api_key'] == 'k' ||
                      (q['api_key'] == null &&
                          request.headers.value('authorization') ==
                              'Bearer $_token')) &&
                  q['query'] == 'Practical Magic' =>
            {
              'results': [
                {
                  'title': 'Practical Magic 2',
                  'release_date': '2026-01-01',
                  'poster_path': '/zwei.jpg',
                },
                {
                  'title': 'Practical Magic',
                  'release_date': '1998-10-16',
                  'poster_path': '/eins.jpg',
                },
              ],
            },
          _ => <Object>[],
        };
        request.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(body));
        await request.response.close();
      }),
    );
  }

  CoverLookup make() => CoverLookup(
    SettingsRepository(db),
    tvmaze: Uri.parse('http://127.0.0.1:${server.port}/tvmaze'),
    tmdb: Uri.parse('http://127.0.0.1:${server.port}/tmdb'),
    tmdbImages: Uri.parse('http://127.0.0.1:${server.port}/img'),
  );

  setUp(() async {
    terms.clear();
    db = AppDatabase(NativeDatabase.memory());
    await startServer();
    lookup = make();
  });

  tearDown(() async {
    await server.close(force: true);
    await db.close();
  });

  test('Titel werden von Vorsatz, Jahr und Klammern befreit', () {
    expect(
      CoverLookup.clean('4K-DE-DV - Practical Magic (1998)').name,
      'Practical Magic',
    );
    expect(CoverLookup.clean('4K-DE-DV - Practical Magic (1998)').year, 1998);
    expect(
      CoverLookup.clean('DE - Where Hope Grows (2014)').name,
      'Where Hope Grows',
    );
    expect(CoverLookup.clean('Dexter').year, isNull);
  });

  test('Film ohne Schlüssel: nichts gesucht', () async {
    expect(
      await lookup.find('4K-DE-DV - Practical Magic (1998)', series: false),
      isNull,
    );
    expect(terms, isEmpty);
  });

  test('Film mit Schlüssel: richtiger Treffer nach Titel und Jahr', () async {
    await SettingsRepository(db).write(CoverLookup.tmdbKeySetting, 'k');
    final url = await lookup.find(
      '4K-DE-DV - Practical Magic (1998)',
      series: false,
    );
    expect(url, endsWith('/img/eins.jpg'));
    expect(terms, ['/tmdb/search/movie?Practical Magic']);

    // Danach aus dem Speicher und nach einem Neustart aus der Datenbank.
    expect(
      await lookup.find('4K-DE-DV - Practical Magic (1998)', series: false),
      url,
    );
    expect(
      await make().find('4K-DE-DV - Practical Magic (1998)', series: false),
      url,
    );
    expect(terms, hasLength(1));
  });

  test('Auch das lange Lesezugriffstoken von TMDB geht', () async {
    await SettingsRepository(db).write(CoverLookup.tmdbKeySetting, ' $_token ');
    final url = await lookup.find('Practical Magic (1998)', series: false);
    expect(url, endsWith('/img/eins.jpg'));
  });

  test('Serie ohne Schlüssel: über TVmaze, mit https', () async {
    expect(await lookup.find('Dexter', series: true), 'https://x/b/medium.jpg');
    expect(terms, ['/tvmaze/search/shows?Dexter']);
  });

  test('Ohne Treffer null, und nicht noch einmal fragen', () async {
    expect(await lookup.find('XXX - Unbekannt', series: true), isNull);
    final first = terms.length;
    expect(await lookup.find('XXX - Unbekannt', series: true), isNull);
    expect(terms, hasLength(first));
  });
}
