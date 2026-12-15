import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/core/widgets/network_picture.dart';
import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/download/size_lookup.dart';
import 'package:denns_iptv/data/repositories/user_data_repository.dart';
import 'package:denns_iptv/features/player/progress_tracker.dart';
import 'package:denns_iptv/features/vod/episode_title.dart';
import 'package:denns_iptv/features/vod/vod_info.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

const _up = LogicalKeyboardKey.arrowUp;
const _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft;
const _right = LogicalKeyboardKey.arrowRight;
const _ok = LogicalKeyboardKey.select;
const _back = LogicalKeyboardKey.escape;

void _fillServer(AppHarness app) {
  app.server.responses.addAll({
    'get_vod_categories': [
      {'category_id': '1', 'category_name': 'Action'},
      {'category_id': '2', 'category_name': 'Komödie'},
    ],
    'get_vod_streams': [
      for (var i = 1; i <= 300; i++)
        {
          'stream_id': i,
          'name': 'Film $i',
          'category_id': i <= 290 ? '1' : '2',
          'container_extension': 'mkv',
          'rating': '${i % 10}',
          'added': '${1700000000 + i}',
        },
    ],
    'get_series_categories': [
      {'category_id': '9', 'category_name': 'Drama'},
    ],
    'get_series': [
      {'series_id': 7, 'name': 'Die Serie', 'category_id': '9'},
    ],
    'get_vod_info': {
      'info': {
        'plot': 'Ein spannender Film.',
        'genre': 'Action',
        'releasedate': '2024-05-01',
        'duration_secs': '6720',
        'cast': 'Anna Beispiel',
      },
      'movie_data': {'container_extension': 'mp4'},
    },
    'get_series_info': {
      'info': {'plot': 'Eine lange Serie.'},
      'episodes': {
        for (final season in [1, 2])
          '$season': [
            for (var i = 1; i <= 12; i++)
              {
                'id': '${season * 100 + i}',
                'episode_num': i,
                'season': season,
                'title': 'Die Serie - S0${season}E$i - Teil $i',
                'container_extension': 'mkv',
              },
          ],
      },
    },
  });
}

Future<AppHarness> _start(
  WidgetTester tester, {
  Size size = const Size(960, 540),
  bool isTv = false,
  void Function(AppHarness app)? prepare,
}) async {
  final app = await AppHarness.create(tester, size: size, isTv: isTv);
  _fillServer(app);
  prepare?.call(app);
  await app.addProfile('Anna');
  await app.start();
  await app.waitForCatalog();
  return app;
}

/// Text auf der Seite, sonst ein Symbolknopf mit diesem Namen.
Finder _finder(String text) =>
    find.text(text).evaluate().isEmpty &&
        _iconButton(text).evaluate().isNotEmpty
    ? _iconButton(text)
    : find.text(text);

Future<void> _tap(AppHarness app, String text) async {
  await app.tester.ensureVisible(_finder(text).first);
  await app.tester.pump(const Duration(milliseconds: 300));
  await app.tester.tap(_finder(text).first);
}

WatchedItem _episode(int season, int number) => WatchedItem.episode(
  itemId: season * 100 + number,
  seriesId: 7,
  season: season,
  episode: number,
  title: 'Die Serie',
  subtitle: 'Teil $number',
  extension: 'mkv',
);

const _hour = Duration(hours: 1);

// find.byTooltip kennt nur das alte Tooltip aus package:flutter.
Finder _iconButton(String label) =>
    find.byWidgetPredicate((w) => w is AppIconButton && w.label == label);

void main() {
  testWidgets('Filme mit der Fernbedienung: Gitter, Details, Fortsetzen', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await app.press(_right);
    await app.press(_ok);
    // Neueste zuerst.
    await app.waitFor(find.text('Film 300'));
    expect(app.focusedText, contains('Film 300'));
    await app.press(_right);
    expect(app.focusedText, contains('Film 299'));
    await app.press(_ok);
    await app.waitFor(find.text('Ein spannender Film.'));
    expect(find.textContaining('2024  ·  1 Std. 52 Min.'), findsOneWidget);
    expect(app.focusedText, 'Abspielen');
    await app.press(_ok);
    // Die Detailabfrage kennt die richtige Dateiendung.
    expect(app.played.single.uri.path, '/movie/anna/geheim/299.mp4');
    expect(app.played.single.startAt, Duration.zero);

    await app.complete(
      UserDataRepository(app.db, 1).saveProgress(
        app.played.single.watched!,
        position: const Duration(minutes: 12, seconds: 3),
        duration: _hour,
      ),
    );
    await app.waitFor(find.text('Fortsetzen ab 12:03'));
    await app.press(_ok);
    expect(app.played.last.startAt, const Duration(minutes: 12, seconds: 3));

    // Die Beschreibung lässt sich auch mit der Fernbedienung ganz lesen.
    for (var i = 0; i < 4 && !app.focusedText.contains('spannend'); i++) {
      await app.press(_down);
    }
    await app.press(_ok);
    expect(app.focusedText, 'Schließen');
    expect(find.textContaining('Anna Beispiel'), findsNWidgets(2));
    await app.press(_ok);

    await app.press(_back);
    await app.press(_back);
    await app.press(_down);
    expect(app.focusedText, 'TV-Guide');
    await app.press(_right);
    expect(app.focusedText, 'Downloads');
    await app.tester.tap(_iconButton('Weitersehen'));
    await app.waitFor(find.text('Noch 47 Min.'));
    await app.press(_ok);
    await app.press(_ok);
    await app.waitFor(find.text('Film 299'));
    expect(app.played, hasLength(3));
  });

  testWidgets('Filme: Kategorie, Sortierung, Favoriten und Nachladen', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await tester.tap(find.text('FILME'));
    await app.waitFor(find.text('Film 300'));

    // Gehaltene Taste lädt weitere Seiten nach.
    for (var i = 0; i < 90; i++) {
      await app.press(_down);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    await app.waitFor(find.text('Film 1'));

    await app.press(_left);
    expect(app.focusedText, contains('Alle Filme'));
    await app.press(_down);
    await app.press(_down);
    await app.press(_ok);
    // Die Kategorie ist breiter, das Raster hat weniger Spalten: nur der
    // Anfang ist sichtbar.
    await app.waitFor(find.text('Film 299'));
    expect(find.text('Film 290'), findsNothing);
    expect(app.focusedText, contains('Film 300'));

    await app.press(_left);
    for (var i = 0; i < 4; i++) {
      await app.press(_up);
    }
    expect(app.focusedText, 'Neueste');
    await app.press(_ok);
    await app.press(_down);
    expect(app.focusedText, 'A bis Z');
    await app.press(_ok);
    await app.waitFor(find.text('A bis Z'));
    await app.waitFor(find.text('Film 291'));

    await tester.tap(find.text('Film 291'));
    await app.waitFor(find.text('Zu Favoriten'));
    await tester.tap(find.text('Zu Favoriten'));
    await app.waitFor(find.text('Favorit entfernen'));
    await app.press(_back);
    await tester.tap(find.text('Favoriten'));
    await app.waitFor(find.text('Film 291'));
    expect(find.text('Film 292'), findsNothing);
  });

  testWidgets('Serie: Staffeln, Folgen und nächste Folge', (tester) async {
    final app = await _start(tester, isTv: true);
    await tester.tap(find.text('SERIEN'));
    await app.waitFor(find.text('Die Serie'));
    await app.press(_ok);
    await app.waitFor(find.text('S1 F1 abspielen'));
    expect(app.focusedText, 'S1 F1 abspielen');
    expect(find.text('1. Teil 1'), findsOneWidget);

    await app.press(_right);
    expect(app.focusedText, contains('1. Teil 1'));
    await app.press(_up);
    expect(app.focusedText, contains('Staffel'));
    await app.press(_right);
    expect(app.focusedText, 'Staffel 2');
    await app.press(_ok);
    await app.press(_down);
    await app.press(_ok);
    expect(app.played.single.uri.path, '/series/anna/geheim/201.mkv');
    expect(app.played.single.subtitle, 'S2 F1 · Teil 1');
    expect(app.played.single.next!()!.subtitle, 'S2 F2 · Teil 2');

    // Staffel 1 zu Ende: Es geht mit Staffel 2 weiter.
    final userData = UserDataRepository(app.db, 1);
    await app.complete(
      userData.saveProgress(_episode(1, 12), position: _hour, duration: _hour),
    );
    await app.waitFor(find.text('S2 F1 weitersehen'));
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    await tester.tap(find.text('Staffel 1'));
    await tester.pump();
    await tester.drag(find.text('3. Teil 3'), const Offset(0, -900));
    await app.waitFor(find.byIcon(Icons.check_circle_rounded));
  });

  testWidgets('Weitersehen: fortsetzen, Serie öffnen, entfernen', (
    tester,
  ) async {
    final app = await _start(tester);
    final userData = UserDataRepository(app.db, 1);
    await app.complete(
      userData.saveProgress(
        _episode(1, 3),
        position: const Duration(minutes: 20),
        duration: _hour,
      ),
    );
    await tester.tap(_iconButton('Weitersehen'));
    await app.waitFor(find.text('S1 F3 · Teil 3'));

    await app.press(_ok);
    expect(app.focusedText, 'Fortsetzen ab 20:00');
    await app.press(_ok);
    for (var i = 0; i < 100 && app.played.isEmpty; i++) {
      await app.waitFor(find.text('Weitersehen'));
    }
    expect(app.played.single.startAt, const Duration(minutes: 20));
    expect(app.played.single.next!()!.subtitle, 'S1 F4 · Teil 4');

    await app.press(_ok);
    await tester.tap(find.text('Zur Serie'));
    await app.waitFor(find.text('S1 F3 weitersehen'));
    await app.press(_back);

    await app.press(_ok);
    await tester.tap(find.text('Aus Liste entfernen'));
    await app.waitFor(find.textContaining('Hier erscheinen'));
  });

  testWidgets('Details nicht erreichbar: Film läuft, Serie meldet Fehler', (
    tester,
  ) async {
    final app = await _start(tester);
    final series = app.server.responses['get_series_info'];
    app.server.responses['get_vod_info'] = '<html>';
    app.server.responses['get_series_info'] = '<html>';
    await tester.tap(find.text('FILME'));
    await app.waitFor(find.text('Film 300'));
    await tester.tap(find.text('Film 300'));
    await app.waitFor(find.textContaining('nicht verfügbar'));
    await tester.tap(find.text('Abspielen'));
    expect(app.played.single.uri.path, '/movie/anna/geheim/300.mkv');
    await app.press(_back);
    await app.press(_back);

    await tester.tap(find.text('SERIEN'));
    await app.waitFor(find.text('Die Serie'));
    await tester.tap(find.text('Die Serie'));
    await app.waitFor(find.text('Erneut versuchen'));
    app.server.responses['get_series_info'] = series;
    await tester.tap(find.text('Erneut versuchen'));
    await app.waitFor(find.text('1. Teil 1'));
  });

  for (final (name, size) in const [
    ('Handy hochkant', Size(360, 640)),
    ('Handy quer', Size(740, 360)),
    ('Desktop', Size(1600, 900)),
  ]) {
    testWidgets('Film- und Serien-Screens passen auf: $name', (tester) async {
      final app = await _start(tester, size: size);
      await app.complete(
        UserDataRepository(app.db, 1).saveProgress(
          _episode(2, 3),
          position: const Duration(minutes: 20),
          duration: _hour,
        ),
      );
      await _tap(app, 'FILME');
      await app.waitFor(find.text('Film 300'));
      if (size.width < 600) {
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is AppIconButton && w.label == 'Sortieren',
          ),
        );
        await app.waitFor(find.text('Bewertung'));
        await app.press(_back);
      }
      await _tap(app, 'Film 300');
      await app.waitFor(find.text('Ein spannender Film.'));
      await app.press(_back);
      await app.press(_back);
      await _tap(app, 'SERIEN');
      await app.waitFor(find.text('Die Serie'));
      await _tap(app, 'Die Serie');
      await app.waitFor(find.text('S2 F3 weitersehen'));
      await app.press(_back);
      await app.press(_back);
      await _tap(app, 'Weitersehen');
      await app.waitFor(find.text('Noch 40 Min.'));
      await _tap(app, 'Die Serie');
      await app.waitFor(find.text('Aus Liste entfernen'));
    });
  }

  testWidgets('Fortschritt: nächste Folge rückt in Weitersehen nach', (
    tester,
  ) async {
    final app = await AppHarness.create(tester);
    await app.addProfile('Anna');
    final userData = UserDataRepository(app.db, 1);
    late List<WatchEntry> entries;
    Future<void> load() async => entries = await userData.watchContinue().first;

    final tracker = ProgressTracker(
      userData,
      _episode(1, 1),
      upNext: _episode(1, 2),
    );
    tracker.update(const Duration(minutes: 10), _hour);
    // Kleine Schritte werden gesammelt, beim Verlassen zählt der letzte Stand.
    tracker.update(const Duration(minutes: 10, seconds: 4), _hour);
    await app.complete(Future<void>.delayed(const Duration(milliseconds: 200)));
    await app.complete(load());
    expect(entries.single.position, const Duration(minutes: 10));
    await app.complete(tracker.save());
    await app.complete(load());
    expect(entries.single.position, const Duration(minutes: 10, seconds: 4));

    // Im Abspann beendet.
    tracker.update(const Duration(minutes: 58), _hour);
    await app.complete(tracker.save());
    await app.complete(load());
    expect(entries.single.itemId, 102);
    expect(entries.single.isStarted, isFalse);

    // Der Stand einer schon begonnenen nächsten Folge bleibt erhalten.
    await app.complete(
      userData.saveProgress(
        _episode(1, 2),
        position: const Duration(minutes: 5),
        duration: _hour,
      ),
    );
    await app.complete(userData.markUpNext(_episode(1, 2)));
    await app.complete(load());
    expect(entries.single.position, const Duration(minutes: 5));
  });

  test('Folgentitel ohne Serienname und Nummer', () {
    expect(episodeTitle('Meine Serie - S01E03 - Anfang', number: 3), 'Anfang');
    expect(episodeTitle('DE| Serie s1 e3', number: 3), 'Folge 3');
    expect(episodeTitle('Der Plan', number: 3), 'Der Plan');
  });

  test('Laufzeiten', () {
    expect(durationText(const Duration(minutes: 45)), '45 Min.');
    expect(durationText(const Duration(minutes: 120)), '2 Std.');
    expect(positionText(const Duration(seconds: 3723)), '1:02:03');
  });

  test('TMDB-Bilder in passender Größe', () {
    expect(
      sizedImageUrl(
        'https://image.tmdb.org/t/p/w600_and_h900_bestv2/a.jpg',
        240,
      ),
      'https://image.tmdb.org/t/p/w300/a.jpg',
    );
    expect(sizedImageUrl('http://x.de/a.jpg', 240), 'http://x.de/a.jpg');
  });

  testWidgets('Film und Folge zeigen die Download-Größe', (tester) async {
    final app = await _start(
      tester,
      size: const Size(1280, 720),
      prepare: (app) => app.sizes = _FixedSizes(3900000000),
    );
    await tester.tap(find.text('FILME'));
    await app.waitFor(find.text('Film 300'));
    await tester.tap(find.text('Film 300'));
    await app.waitFor(find.text('Herunterladen · 3,6 GB'));
  });

  testWidgets('Staffel zeigt die geschätzte Größe', (tester) async {
    final app = await _start(
      tester,
      size: const Size(1280, 720),
      prepare: (app) => app.sizes = _FixedSizes(3900000000),
    );
    await tester.tap(find.text('SERIEN'));
    await app.waitFor(find.text('Die Serie'));
    await tester.tap(find.text('Die Serie'));
    // Zwölf Folgen zu je 3,6 GB, nach Anzahl hochgerechnet.
    await app.waitFor(
      find.text('Staffel 1 herunterladen · ca. 43,6 GB'),
    );
  });
}

class _FixedSizes extends SizeLookup {
  _FixedSizes(this.bytes);

  final int bytes;

  @override
  Future<int?> sizeOf(String key, Uri uri) async => bytes;
}
