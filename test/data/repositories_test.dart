import 'dart:convert';
import 'dart:io';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/providers.dart';
import 'package:denns_iptv/data/repositories/catalog_repository.dart';
import 'package:denns_iptv/data/repositories/catalog_sync.dart';
import 'package:denns_iptv/data/repositories/epg_repository.dart';
import 'package:denns_iptv/data/repositories/profile_repository.dart';
import 'package:denns_iptv/data/repositories/user_data_repository.dart';
import 'package:denns_iptv/data/xtream/xtream_client.dart';
import 'package:denns_iptv/data/xtream/xtream_credentials.dart';
import 'package:denns_iptv/data/xtream/xtream_exception.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_xtream_server.dart';

void main() {
  late FakeXtreamServer server;
  late Directory directory;
  late AppDatabase db;
  late MemoryPasswordStore passwords;
  late ProfileRepository profiles;
  late CatalogSync sync;
  late XtreamClient client;

  setUp(() async {
    server = await FakeXtreamServer.start();
    server.responses.addAll({
      'get_live_categories': [
        {'category_id': '1', 'category_name': 'Deutschland'},
        {'category_id': '2', 'category_name': 'Sport'},
      ],
      'get_live_streams': [
        {'stream_id': 11, 'name': 'ZDF', 'category_id': '1'},
        {'stream_id': 10, 'name': 'Das Erste', 'category_id': '1'},
        {'stream_id': 12, 'name': 'Sport 100%', 'category_id': '2'},
      ],
      'get_vod_categories': [
        {'category_id': '1', 'category_name': 'Kino'},
      ],
      'get_vod_streams': [
        {
          'stream_id': 20,
          'name': 'Über den Wolken',
          'category_id': '1',
          'rating': '6.1',
          'added': '100',
        },
        {
          'stream_id': 21,
          'name': 'Das Boot',
          'category_id': '2',
          'rating': 8.4,
          'added': '50',
        },
      ],
      'get_series_categories': <Object>[],
      'get_series': [
        {'series_id': 30, 'name': 'Dark', 'category_id': '9'},
      ],
    });
    // Wie in der App: SQLite läuft in einem eigenen Isolate.
    directory = await Directory.systemTemp.createTemp('denns_iptv_test');
    db = AppDatabase(
      NativeDatabase.createInBackground(File('${directory.path}/test.sqlite')),
    );
    passwords = MemoryPasswordStore();
    profiles = ProfileRepository(db, passwords);
    sync = CatalogSync(db);
    client = XtreamClient(server.credentials, retryDelay: Duration.zero);
  });

  tearDown(() async {
    client.close();
    await db.close();
    await server.close();
    await directory.delete(recursive: true);
  });

  Future<int> addProfile([String name = 'Wohnzimmer']) =>
      profiles.add(name: name, credentials: server.credentials);

  Future<void> syncAll(int profileId) async {
    for (final kind in CatalogSync.kinds) {
      await sync.sync(profileId, server.credentials, kind);
    }
  }

  group('Profile', () {
    test('anlegen, wechseln, abmelden, löschen', () async {
      final first = await addProfile();
      final second = await addProfile('  ');
      expect((await profiles.watchActive().first)?.id, second);
      expect((await profiles.watchActive().first)?.name, 'anna');

      await profiles.activate(first);
      final active = (await profiles.watchActive().first)!;
      expect(active.id, first);
      expect(active.isUsable, isTrue);
      expect((await profiles.credentialsOf(active)).password, 'geheim');

      await profiles.signOut();
      expect(await profiles.watchActive().first, isNull);
      expect(await profiles.watchAll().first, hasLength(2));

      await profiles.delete(first);
      expect(passwords.values.keys, [second]);
      expect(await profiles.watchAll().first, hasLength(1));
    });

    test('falsche Zugangsdaten werden nicht gespeichert', () async {
      final credentials = XtreamCredentials(
        serverUrl: server.url,
        username: 'anna',
        password: 'falsch',
      );
      await expectLater(
        profiles.add(name: 'X', credentials: credentials),
        throwsA(isA<XtreamException>()),
      );
      expect(await profiles.watchAll().first, isEmpty);
    });

    test('ohne gespeichertes Passwort bleibt kein Profil zurück', () async {
      passwords.failing = true;
      await expectLater(addProfile(), throwsStateError);
      expect(await profiles.watchAll().first, isEmpty);
    });

    test('Umzug des Servers behält Favoriten', () async {
      final id = await addProfile();
      await syncAll(id);
      final userData = UserDataRepository(db, id);
      await userData.setFavorite(MediaKind.live, 10, favorite: true);

      final moved = await FakeXtreamServer.start();
      addTearDown(moved.close);
      await profiles.update(
        (await profiles.watchActive().first)!,
        name: 'Neu',
        credentials: moved.credentials,
      );
      final profile = (await profiles.watchActive().first)!;
      expect(profile.serverUrl, moved.url);
      expect(profile.name, 'Neu');
      expect(await sync.isStale(id, MediaKind.live), isTrue);
      expect(await userData.watchFavoriteIds(MediaKind.live).first, [10]);
    });
  });

  group('Katalog', () {
    test('Abgleich speichert alles und entfernt Verschwundenes', () async {
      final id = await addProfile();
      final catalog = CatalogRepository(db, client, id);
      expect(await sync.isStale(id, MediaKind.live), isTrue);
      await syncAll(id);
      expect(await sync.isStale(id, MediaKind.live), isFalse);

      final categories = await catalog.categories(MediaKind.live);
      expect(categories.map((c) => (c.name, c.count)), [
        ('Deutschland', 2),
        ('Sport', 1),
      ]);
      expect((await catalog.channels(categoryId: '1')).map((c) => c.name), [
        'ZDF',
        'Das Erste',
      ], reason: 'Serverreihenfolge');
      expect((await catalog.series()).single.name, 'Dark');

      server.responses['get_live_categories'] = [
        {'category_id': '1', 'category_name': 'DE'},
      ];
      server.responses['get_live_streams'] = [
        {'stream_id': 10, 'name': 'ARD', 'category_id': '1'},
      ];
      await sync.sync(id, server.credentials, MediaKind.live);
      expect((await catalog.channels()).map((c) => c.name), ['ARD']);
      expect((await catalog.categories(MediaKind.live)).single.name, 'DE');
      expect(await catalog.movies(), hasLength(2));
    });

    test('Fehler beim Abgleich lässt den Katalog unverändert', () async {
      final id = await addProfile();
      await syncAll(id);
      server.responses['get_live_streams'] = '<html>Wartung</html>';
      await expectLater(
        sync.sync(id, server.credentials, MediaKind.live),
        throwsA(
          isA<XtreamException>().having(
            (e) => e.error,
            'error',
            XtreamError.invalidResponse,
          ),
        ),
      );
      final catalog = CatalogRepository(db, client, id);
      expect(await catalog.channels(), hasLength(3));
    });

    test('gleichzeitige Abgleiche teilen sich einen Lauf', () async {
      final id = await addProfile();
      await [
        for (var i = 0; i < 3; i++)
          sync.sync(id, server.credentials, MediaKind.movie),
      ].wait;
      expect(server.count('get_vod_streams'), 1);
    });

    test('Sortierung und Seiten', () async {
      final id = await addProfile();
      await syncAll(id);
      final catalog = CatalogRepository(db, client, id);
      Future<List<int>> ids(CatalogSort sort) async => [
        for (final movie in await catalog.movies(sort: sort)) movie.streamId,
      ];
      expect(await ids(CatalogSort.name), [21, 20]);
      expect(await ids(CatalogSort.newest), [20, 21]);
      expect(await ids(CatalogSort.rating), [21, 20]);
      expect((await catalog.movies(limit: 1, offset: 1)).single.streamId, 21);
    });

    test('Suche über alle Bereiche', () async {
      final id = await addProfile();
      await syncAll(id);
      final catalog = CatalogRepository(db, client, id);
      expect((await catalog.search('WOLKEN uber')).movies.single.streamId, 20);
      final das = await catalog.search('das');
      expect(das.channels.single.name, 'Das Erste');
      expect(das.movies.single.name, 'Das Boot');
      expect((await catalog.search('100%')).channels, hasLength(1));
      expect((await catalog.search('%')).movies, isEmpty);
      expect((await catalog.search('  ')).isEmpty, isTrue);
    });

    test('ausgeblendet und gesperrt übersteht den Abgleich', () async {
      final id = await addProfile();
      await syncAll(id);
      final catalog = CatalogRepository(db, client, id);
      await catalog.setCategory(MediaKind.live, '2', locked: true);
      await catalog.setCategory(MediaKind.live, '2', hidden: true);
      await syncAll(id);

      expect(await catalog.categories(MediaKind.live), hasLength(1));
      final all = await catalog.categories(MediaKind.live, includeHidden: true);
      expect((all.last.hidden, all.last.locked), (true, true));
      expect(await catalog.channels(), hasLength(2));
      expect((await catalog.search('sport')).isEmpty, isTrue);
      expect(await catalog.channels(categoryId: '2'), hasLength(1));
      expect(
        await catalog.movies(),
        hasLength(2),
        reason: 'Film-Kategorie 2 ist eine andere als Sender-Kategorie 2',
      );
    });

    test('Details kommen aus dem Cache', () async {
      final id = await addProfile();
      final catalog = CatalogRepository(db, client, id);
      server.responses['get_vod_info'] = {
        'info': {'plot': 'Ein U-Boot.'},
      };
      await catalog.movieDetails(21);
      await server.close();
      expect((await catalog.movieDetails(21)).info.plot, 'Ein U-Boot.');
    });

    test('Löschen des Profils räumt alles auf', () async {
      final id = await addProfile();
      await syncAll(id);
      final userData = UserDataRepository(db, id);
      await userData.setFavorite(MediaKind.movie, 20, favorite: true);
      await profiles.delete(id);
      for (final table in db.allTables) {
        expect(
          await db.select(table).get(),
          isEmpty,
          reason: table.actualTableName,
        );
      }
    });

    test('große Filmliste', () async {
      final id = await addProfile();
      server.responses['get_vod_streams'] = [
        for (var i = 0; i < 50000; i++)
          {'stream_id': i, 'name': 'Film Nr. $i', 'category_id': '${i % 50}'},
      ];
      await sync.sync(id, server.credentials, MediaKind.movie);
      final catalog = CatalogRepository(db, client, id);
      final page = await catalog.movies(categoryId: '7', limit: 60, offset: 60);
      expect(page.first.streamId, 60 * 50 + 7);
      expect((await catalog.search('nr. 49999')).movies, hasLength(1));
    });
  });

  group('EPG', () {
    Map<String, Object> program(String title, int fromMinutes, int toMinutes) {
      int seconds(int minutes) =>
          DateTime.now()
              .add(Duration(minutes: minutes))
              .millisecondsSinceEpoch ~/
          1000;
      return {
        'title': base64.encode(utf8.encode(title)),
        'start_timestamp': '${seconds(fromMinutes)}',
        'stop_timestamp': '${seconds(toMinutes)}',
      };
    }

    Future<(EpgRepository, List<Channel>)> prepare(int channelCount) async {
      final id = await addProfile();
      server.responses['get_live_streams'] = [
        for (var i = 1; i <= channelCount; i++)
          {'stream_id': i, 'name': 'S$i', 'epg_channel_id': 'epg$i'},
      ];
      await sync.sync(id, server.credentials, MediaKind.live);
      final channels = await CatalogRepository(db, client, id).channels();
      return (EpgRepository(db, client, id), channels);
    }

    test('jetzt und danach, anschließend aus dem Speicher', () async {
      final (epg, channels) = await prepare(1);
      server.responses['get_short_epg'] = {
        'epg_listings': [program('Läuft', -10, 20), program('Danach', 20, 60)],
      };
      final first = await epg.nowNext(channels.single);
      expect(first.now?.title, 'Läuft');
      expect(first.next?.title, 'Danach');
      await epg.nowNext(channels.single);
      expect(server.count('get_short_epg'), 1);
    });

    test('Programmänderung ersetzt überlappende Sendungen', () async {
      final (epg, channels) = await prepare(1);
      final now = DateTime.now();
      server.responses['get_short_epg'] = {
        'epg_listings': [program('Alt', -10, 20)],
      };
      await epg.nowNext(channels.single);
      server.responses['get_simple_data_table'] = {
        'epg_listings': [program('Neu', -5, 30), program('Später', 30, 60)],
      };
      final programs = await epg.programs(
        channels.single,
        from: now.subtract(const Duration(hours: 1)),
        to: now.add(const Duration(hours: 2)),
      );
      expect(programs.map((p) => p.title), ['Neu', 'Später']);
    });

    test('begrenzt parallele Anfragen und merkt sich leere', () async {
      final (epg, channels) = await prepare(12);
      server.responses['get_short_epg'] = {'epg_listings': <Object>[]};
      server
        ..delay = const Duration(milliseconds: 20)
        ..maxParallel = 0;
      for (var round = 0; round < 2; round++) {
        await channels.map(epg.nowNext).wait;
      }
      expect(server.count('get_short_epg'), 12);
      expect(server.maxParallel, 3);
    });

    test('ohne Verbindung bleibt die Anzeige leer statt Fehler', () async {
      final (epg, channels) = await prepare(1);
      await server.close();
      expect((await epg.nowNext(channels.single)).now, isNull);
    });
  });

  group('Weitersehen', () {
    const hour = Duration(hours: 1);
    const movie = WatchedItem.movie(
      itemId: 20,
      title: 'Film',
      extension: 'mp4',
    );

    WatchedItem episode(int id, int number) => WatchedItem.episode(
      itemId: id,
      seriesId: 30,
      season: 1,
      episode: number,
      title: 'Dark',
      subtitle: 'Folge $number',
      extension: 'mkv',
    );

    test('speichert die Position und blendet Beendetes aus', () async {
      final data = UserDataRepository(db, await addProfile());
      Future<void> save(Duration position) =>
          data.saveProgress(movie, position: position, duration: hour);

      await save(const Duration(seconds: 10));
      expect(await data.watchContinue().first, isEmpty);

      await save(const Duration(minutes: 12, milliseconds: 345));
      final entry = await data.progressOf(MediaKind.movie, 20);
      expect(entry?.positionMs, 720345);
      expect(await data.watchContinue().first, hasLength(1));

      await save(const Duration(minutes: 58));
      expect(await data.watchContinue().first, isEmpty);
    });

    test('zeigt je Serie nur die letzte Folge', () async {
      final data = UserDataRepository(db, await addProfile());
      Future<void> save(WatchedItem item) => data.saveProgress(
        item,
        position: const Duration(minutes: 5),
        duration: hour,
      );

      await save(episode(1, 1));
      // Die Datenbank speichert Zeiten sekundengenau.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await save(episode(2, 2));
      final entry = (await data.watchContinue().first).single;
      expect(entry.itemId, 2);
      expect(await data.watchSeriesProgress(30).first, hasLength(2));
      await data.removeFromContinue(entry);
      expect(await data.watchContinue().first, isEmpty);
    });
  });

  test('Sitzung folgt Profil und Zugangsdaten, nicht den Kontodaten', () async {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        passwordStoreProvider.overrideWithValue(passwords),
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(sessionProvider, (_, _) {});
    addTearDown(subscription.close);
    Future<ProfileSession?> session() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return container.read(sessionProvider.future);
    }

    expect(await session(), isNull);
    final id = await addProfile();
    final first = await session();
    expect(first?.profileId, id);

    server.responses[''] = {
      'user_info': {'auth': 1, 'status': 'Expired'},
    };
    final profile = (await profiles.watchActive().first)!;
    await profiles.refreshAccount(profile);
    expect((await profiles.watchActive().first)?.isUsable, isFalse);
    expect(await session(), same(first));

    await profiles.update(
      profile,
      name: 'Anders',
      credentials: server.credentials,
    );
    expect(await session(), isNot(same(first)));
    await profiles.signOut();
    expect(await session(), isNull);
  });
}
