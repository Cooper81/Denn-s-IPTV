import 'dart:io';

import 'package:denns_iptv/core/widgets/focus_card.dart';
import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/core/widgets/network_picture.dart';
import 'package:denns_iptv/data/nas/nas_client.dart';
import 'package:denns_iptv/data/nas/nas_proxy.dart';
import 'package:denns_iptv/data/nas/nas_server.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/features/nas/nas_cover.dart';
import 'package:denns_iptv/features/player/playback.dart';
import 'package:denns_iptv/features/nas/nas_library.dart';
import 'package:denns_iptv/features/nas/nas_positions.dart';
import 'package:denns_iptv/features/nas/nas_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

/// Zwei Dateien mit den Bytes 1-3 und 4-5.
class _Parts extends _Nas {
  List<int> _bytes(String path) => path == '/a.vob' ? [1, 2, 3] : [4, 5];

  @override
  Future<int> sizeOf(String path) async => _bytes(path).length;

  @override
  Stream<Uint8List> read(String path, int start, int end) =>
      Stream.value(Uint8List.fromList(_bytes(path).sublist(start, end)));
}

class _Nas implements NasClient {
  static bool offline = false;
  static final texts = <String, String>{};

  @override
  Future<int?> sizeOrNull(String path) async => texts[path]?.length;

  /// Was gelöscht wurde: Dateien und Ordner.
  static final deleted = <String>[];

  @override
  Future<void> delete(String path) async => deleted.add(path);

  @override
  Future<void> deleteEmptyFolder(String path) async => deleted.add('$path/');

  static NasEntry _file(String path) => NasEntry(
    name: path.split('/').last,
    path: path,
    isDirectory: false,
    size: 1000,
  );

  static NasEntry _folder(String path) =>
      NasEntry(name: path.split('/').last, path: path, isDirectory: true);

  @override
  Future<List<NasEntry>> list(String path) async =>
      offline ? Future.error(StateError('NAS aus')) : _list(path);

  Future<List<NasEntry>> _list(String path) async => switch (path) {
    '/Medien/Filme' => [
      _file('/Medien/Filme/Der.Leuchtturm.2019.1080p.mkv'),
      _file('/Medien/Filme/notiz.txt'),
      _folder('/Medien/Filme/Urlaub'),
      _folder('/Medien/Filme/IPTV Download'),
    ],
    '/Medien/Filme/Urlaub' => [_file('/Medien/Filme/Urlaub/Strand.mp4')],
    '/Sammlung' => [
      _folder('/Sammlung/Der Goldene Kompass'),
      _folder('/Sammlung/Kinderserien'),
    ],
    '/Sammlung/Der Goldene Kompass' => [
      _file('/Sammlung/Der Goldene Kompass/Der goldene Kompass.mkv'),
      _folder('/Sammlung/Der Goldene Kompass/Cover'),
    ],
    '/Sammlung/Der Goldene Kompass/Cover' => [
      _file('/Sammlung/Der Goldene Kompass/Cover/back.jpg'),
      _file('/Sammlung/Der Goldene Kompass/Cover/cd.jpg'),
      _file('/Sammlung/Der Goldene Kompass/Cover/front.jpg'),
    ],
    '/Dvds' => [_folder('/Dvds/Die Miami Cops')],
    '/Dvds/Die Miami Cops' => [
      _folder('/Dvds/Die Miami Cops/AUDIO_TS'),
      _folder('/Dvds/Die Miami Cops/VIDEO_TS'),
    ],
    '/Dvds/Die Miami Cops/VIDEO_TS' => [
      for (final (name, size) in const [
        ('VIDEO_TS.VOB', 900),
        ('VTS_01_0.VOB', 800),
        ('VTS_01_1.VOB', 100),
        ('VTS_02_2.VOB', 500),
        ('VTS_02_1.VOB', 700),
        ('VTS_02_0.IFO', 10),
      ])
        NasEntry(
          name: name,
          path: '/Dvds/Die Miami Cops/VIDEO_TS/$name',
          isDirectory: false,
          size: size,
        ),
    ],
    '/Privat/Konzerte' => [_file('/Privat/Konzerte/Sommernacht.mp4')],
    '/Serien' => [_folder('/Serien/Die Serie')],
    '/Serien/Die Serie' => [
      _folder('/Serien/Die Serie/Staffel 2'),
      _folder('/Serien/Die Serie/Staffel 1'),
    ],
    '/Serien/Die Serie/Staffel 1' => [
      _file('/Serien/Die Serie/Staffel 1/S01E10.mkv'),
      _file('/Serien/Die Serie/Staffel 1/S01E01.mkv'),
      _file('/Serien/Die Serie/Staffel 1/S01E02.mkv'),
    ],
    '/Serien/Die Serie/Staffel 2' => [
      _file('/Serien/Die Serie/Staffel 2/S02E01.mkv'),
    ],
    _ => const [],
  };

  @override
  Future<int> sizeOf(String path) async => 1000;

  @override
  Stream<Uint8List> read(String path, int start, int end) => texts[path] == null
      ? const Stream.empty()
      : Stream.value(Uint8List.fromList(texts[path]!.codeUnits));

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Der Knopf mit diesem Hinweistext.
Finder _tip(String text) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == text);

Future<AppHarness> _start(
  WidgetTester tester, {
  bool library = true,
  bool visible = true,
}) async {
  final app = await AppHarness.create(tester, size: const Size(1280, 720));
  app.overrides.add(
    nasClientFactoryProvider.overrideWithValue((_, _) async => _Nas()),
  );
  await app.addProfile('Anna');
  final repository = NasRepository(SettingsRepository(app.db), app.passwords);
  await app.complete(
    repository.save(
      const NasServer(
        id: 0,
        name: 'Heim-NAS',
        host: 'nas.local',
        username: 'anna',
      ),
      password: 'pw',
    ),
  );
  if (library) {
    final settings = SettingsRepository(app.db);
    final server = (await tester.runAsync(repository.read))!.single;
    await app.complete(
      settings.write(
        'nas.library',
        '{"serverId":${server.id},"folder":"/Medien/Filme",'
            '"visible":$visible}',
      ),
    );
    await app.complete(
      settings.write(
        'download.nas',
        '{"serverId":${server.id},'
            '"movies":"/Medien/Filme/IPTV Download",'
            '"series":"/Medien/Filme/IPTV Download"}',
      ),
    );
  }
  await app.start();
  await app.waitForCatalog();
  return app;
}

void main() {
  test('DVD-Abbilder zählen als Videos', () {
    const iso = NasEntry(
      name: 'Die nackte Kanone 1.iso',
      path: '/Filme/Die nackte Kanone 1.iso',
      isDirectory: false,
    );
    expect(iso.isVideo, isTrue);
    expect(libraryTitle(iso.name), 'Die nackte Kanone 1');
  });

  test('Titel aus dem Dateinamen', () {
    expect(
      libraryTitle('Der.Leuchtturm.2019.1080p.BluRay.mkv'),
      'Der Leuchtturm (2019)',
    );
    expect(libraryTitle('Sturm (1998).mp4'), 'Sturm (1998)');
    expect(libraryTitle('Mein_Urlaub.720p.mkv'), 'Mein Urlaub');
    expect(libraryTitle('2012.mkv'), '2012');
    expect(libraryTitle('Kindergeburtstag.mov'), 'Kindergeburtstag');
  });

  test('Folgen zeigen Nummer und Name', () {
    const file = 'Eureka (2006) - S01E01 - Pilot [1877839].mkv';
    expect(videoLabel('/Filme/Eureka (2006)/Staffel 1/$file'), 'S1 F1 · Pilot');
    expect(videoLabel('/Filme/$file'), 'Eureka (2006) · S1 F1 · Pilot');
    expect(videoLabel('/S/Staffel 2/Serie.S02E10.720p.mkv'), 'S2 F10');
    expect(videoLabel('/Filme/Sturm (1998).mp4'), 'Sturm (1998)');
    // So benennt die App selbst ihre Downloads.
    expect(
      videoLabel('/S/Staffel 1/Office (US) - S1 F2 Tag der Vielfalt [7].mkv'),
      'S1 F2 · Tag der Vielfalt',
    );
  });

  testWidgets('Die Kachel folgt der Verbindung zum NAS', (tester) async {
    _Nas.offline = true;
    addTearDown(() => _Nas.offline = false);
    await _start(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('MEINE VIDEOS'), findsNothing);

    Future<void> nextCheck() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(seconds: 4));
      }
    }

    _Nas.offline = false;
    await nextCheck();
    expect(find.text('MEINE VIDEOS'), findsOneWidget);
    _Nas.offline = true;
    await nextCheck();
    expect(find.text('MEINE VIDEOS'), findsNothing);
  });

  testWidgets('Eine Beschreibung kommt vor der Wiedergabe', (tester) async {
    _Nas.texts['/Medien/Filme/Der.Leuchtturm.2019.1080p.nfo'] =
        '<movie><plot>Ein Turm am Meer.</plot><genre>Drama</genre></movie>';
    addTearDown(_Nas.texts.clear);
    final app = await _start(tester);
    await app.waitFor(find.text('MEINE VIDEOS'));
    await tester.tap(find.text('MEINE VIDEOS'));
    await app.waitFor(find.text('Der Leuchtturm (2019)'));
    await tester.tap(
      find.ancestor(
        of: find.text('Der Leuchtturm (2019)'),
        matching: find.byType(FocusCard),
      ),
    );
    await app.waitFor(find.text('Ein Turm am Meer.'));
    expect(app.played, isEmpty);
    await tester.tap(find.text('Abspielen'));
    for (var i = 0; i < 20 && app.played.isEmpty; i++) {
      await app.complete(Future<void>.value());
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(app.played, hasLength(1));
  });

  test('Ein Ordner wird samt Inhalt gelöscht, die Freigabe nie', () async {
    _Nas.deleted.clear();
    addTearDown(_Nas.deleted.clear);
    final nas = _Nas();
    await deleteFolderTree(nas, '/Serien/Die Serie');
    expect(_Nas.deleted, [
      '/Serien/Die Serie/Staffel 2/S02E01.mkv',
      '/Serien/Die Serie/Staffel 2/',
      '/Serien/Die Serie/Staffel 1/S01E10.mkv',
      '/Serien/Die Serie/Staffel 1/S01E01.mkv',
      '/Serien/Die Serie/Staffel 1/S01E02.mkv',
      '/Serien/Die Serie/Staffel 1/',
      '/Serien/Die Serie/',
    ]);
    _Nas.deleted.clear();
    await deleteFolderTree(nas, '/Serien');
    await deleteFolderTree(nas, '/');
    expect(_Nas.deleted, isEmpty);
  });

  testWidgets('Ordner lassen sich nach Rückfrage vom NAS löschen', (
    tester,
  ) async {
    _Nas.deleted.clear();
    addTearDown(_Nas.deleted.clear);
    final app = await _start(tester);
    await app.waitFor(find.text('MEINE VIDEOS'));
    await tester.tap(find.text('MEINE VIDEOS'));
    await app.waitFor(find.text('Urlaub'));
    // Nur Ordner haben den Knopf, Videos nicht.
    expect(_tip('Urlaub löschen'), findsOneWidget);
    expect(_tip('Der Leuchtturm (2019) löschen'), findsNothing);

    await tester.tap(_tip('Urlaub löschen'));
    await app.waitFor(find.text('„Urlaub“ löschen?'));
    await tester.tap(find.text('Abbrechen'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_Nas.deleted, isEmpty);

    await tester.tap(_tip('Urlaub löschen'));
    await app.waitFor(find.text('„Urlaub“ löschen?'));
    await tester.tap(find.widgetWithText(AppButton, 'Löschen'));
    for (var i = 0; i < 20 && _Nas.deleted.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_Nas.deleted, [
      '/Medien/Filme/Urlaub/Strand.mp4',
      '/Medien/Filme/Urlaub/',
    ]);
  });

  testWidgets('Ohne Videoordner gibt es keine vierte Kachel', (tester) async {
    await _start(tester, library: false);
    expect(find.text('MEINE VIDEOS'), findsNothing);
  });

  testWidgets('Die Kachel erscheint erst, wenn man sie einschaltet', (
    tester,
  ) async {
    final app = await _start(tester, visible: false);
    expect(find.text('MEINE VIDEOS'), findsNothing);

    await app.openSettings('DOWNLOADS');
    const title = 'Kachel „Meine Videos“ auf der Startseite';
    await app.waitFor(find.text(title));
    Future<void> toggle() async {
      await tester.ensureVisible(find.text(title));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(title));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> home() async {
      await app.press(LogicalKeyboardKey.escape);
      await app.press(LogicalKeyboardKey.escape);
      await app.waitForCatalog();
    }

    await toggle();
    await home();
    await app.waitFor(find.text('MEINE VIDEOS'));

    await app.openSettings('DOWNLOADS');
    await app.waitFor(find.text(title));
    await toggle();
    await home();
    expect(find.text('MEINE VIDEOS'), findsNothing);
  });

  testWidgets('Vierte Kachel zeigt die eigenen Videos ohne Downloads', (
    tester,
  ) async {
    final app = await _start(tester);
    await app.waitFor(find.text('MEINE VIDEOS'));
    await tester.tap(find.text('MEINE VIDEOS'));
    await app.waitFor(find.text('Der Leuchtturm (2019)'));
    expect(find.text('Urlaub'), findsOneWidget);
    expect(find.text('IPTV Download'), findsNothing);
    expect(find.textContaining('notiz'), findsNothing);

    await tester.tap(find.text('Urlaub'));
    await app.waitFor(find.text('Strand'));
    await tester.tap(find.text('Strand'));
    for (var i = 0; i < 20 && app.played.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(app.played.single.title, 'Strand');
    expect(
      app.played.single.uri.queryParameters['p'],
      '/Medien/Filme/Urlaub/Strand.mp4',
    );
  });

  testWidgets(
    'Mehrere Ordner: oben auswählen, in den Einstellungen entfernen',
    (tester) async {
      final app = await _start(tester);
      final settings = SettingsRepository(app.db);
      await app.complete(
        settings.write(
          'nas.library',
          '{"visible":true,"folders":['
              '{"serverId":1,"folder":"/Medien/Filme","name":"Kino"},'
              '{"serverId":1,"folder":"/Privat/Konzerte"}]}',
        ),
      );
      // Neu starten, damit die geänderte Einstellung gelesen wird.
      await tester.pumpWidget(const SizedBox());
      await app.start();
      await app.waitForCatalog();
      await app.waitFor(find.text('2 Ordner'));

      await tester.tap(find.text('MEINE VIDEOS'));
      await app.waitFor(find.text('Der Leuchtturm (2019)'));
      await tester.tap(find.text('Konzerte'));
      await app.waitFor(find.text('Sommernacht'));
      expect(find.text('Der Leuchtturm (2019)'), findsNothing);
      // Mit eigenem Namen steht dieser in der Auswahl statt des Ordnernamens.
      expect(find.text('Filme'), findsNothing);
      await tester.tap(find.text('Kino'));
      await app.waitFor(find.text('Der Leuchtturm (2019)'));
      await app.press(LogicalKeyboardKey.escape);
      await app.waitForCatalog();

      await app.openSettings('DOWNLOADS');
      await app.waitFor(find.text('Videoordner: Konzerte'));
      Future<void> open(String title) async {
        await tester.ensureVisible(find.text(title));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text(title));
      }

      // Ein eigener Name ersetzt den Ordnernamen, leer kommt er zurück.
      for (final (before, name, shown) in [
        ('Konzerte', 'Live-Musik', 'Live-Musik'),
        ('Live-Musik', '', 'Konzerte'),
      ]) {
        await open('Videoordner: $before');
        await app.waitFor(find.text('Umbenennen'));
        await tester.tap(find.text('Umbenennen'));
        await app.waitFor(find.text('Name für den Ordner'));
        await tester.enterText(find.byType(EditableText), name);
        await tester.tap(find.text('Speichern'));
        await app.waitFor(find.text('Videoordner: $shown'));
      }

      await open('Videoordner: Konzerte');
      await app.waitFor(find.text('Entfernen'));
      await tester.tap(find.text('Entfernen'));
      await app.waitFor(find.textContaining('Die Dateien auf dem NAS bleiben'));
      await tester.tap(find.text('Entfernen').last);
      await app.waitGone(find.text('Videoordner: Konzerte'));
      expect(find.text('Videoordner: Kino'), findsOneWidget);
    },
  );

  test('Cover liegen neben dem Video oder im Unterordner', () async {
    final nas = _Nas();
    Future<String?> find(String folder, {String? video}) async =>
        findNasCover(await nas.list(folder), video: video, list: nas.list);
    const cover = '/Sammlung/Der Goldene Kompass/Cover/front.jpg';
    expect(await find('/Sammlung/Der Goldene Kompass'), cover);
    expect(
      await find(
        '/Sammlung/Der Goldene Kompass',
        video: 'Der goldene Kompass.mkv',
      ),
      cover,
    );
    expect(await find('/Sammlung/Kinderserien'), isNull);

    NasEntry file(String name) => _Nas._file('/x/$name');
    Future<List<NasEntry>> none(String _) async => const [];
    // Bei mehreren Filmen zählt nur das Bild mit dem Namen des Films.
    final many = [
      file('A.mkv'),
      file('B.mkv'),
      file('A-poster.jpg'),
      file('irgendwas.png'),
    ];
    expect(
      await findNasCover(many, video: 'A.mkv', list: none),
      '/x/A-poster.jpg',
    );
    expect(await findNasCover(many, video: 'B.mkv', list: none), isNull);
  });

  testWidgets('Ordner und Film zeigen das Cover vom NAS', (tester) async {
    final app = await _start(tester);
    await app.complete(
      SettingsRepository(app.db).write(
        'nas.library',
        '{"visible":true,"folders":[{"serverId":1,"folder":"/Sammlung"}]}',
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await app.start();
    await app.waitForCatalog();
    Finder cover() => find.byWidgetPredicate(
      (w) => w is NetworkPicture && (w.url ?? '').contains('front.jpg'),
    );

    await tester.tap(find.text('MEINE VIDEOS'));
    await app.waitFor(find.text('Der Goldene Kompass'));
    await app.waitFor(cover());
    expect(find.text('Kinderserien'), findsOneWidget);

    await tester.tap(
      find.ancestor(
        of: find.text('Der Goldene Kompass'),
        matching: find.byType(FocusCard),
      ),
    );
    await app.waitFor(find.text('Der goldene Kompass'));
    await app.waitFor(cover());
    // Der Cover-Ordner selbst ist kein Video.
    expect(find.text('Cover'), findsNothing);
  });

  testWidgets('Kacheln oder Liste, die Liste auch mit Bild und gemerkt', (
    tester,
  ) async {
    final app = await _start(tester);
    await app.complete(
      SettingsRepository(app.db).write(
        'nas.library',
        '{"visible":true,"folders":[{"serverId":1,"folder":"/Sammlung"}]}',
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await app.start();
    await app.waitForCatalog();
    Finder toggle(String label) =>
        find.byWidgetPredicate((w) => w is AppIconButton && w.label == label);
    Finder cover() => find.byWidgetPredicate(
      (w) => w is NetworkPicture && (w.url ?? '').contains('front.jpg'),
    );

    await tester.tap(find.text('MEINE VIDEOS'));
    await app.waitFor(find.text('Der Goldene Kompass'));
    expect(find.byType(GridView), findsOneWidget);
    await tester.tap(toggle('Als Liste anzeigen'));
    await app.waitFor(toggle('Als Kacheln anzeigen'));
    await app.waitFor(cover());
    expect(find.byType(GridView), findsNothing);
    final title = tester.getRect(find.text('Der Goldene Kompass'));
    expect(tester.getRect(cover()).right, lessThan(title.left));
    final saved = await tester.runAsync(SettingsRepository(app.db).readAll);
    expect(saved!['nas.view'], 'list');

    await tester.tap(toggle('Als Kacheln anzeigen'));
    await app.waitFor(toggle('Als Liste anzeigen'));
    expect(find.byType(GridView), findsOneWidget);
  });

  test('Staffelordner machen den Ordner zur Serie, Sammlungen nicht', () async {
    final tree = <String, List<NasEntry>>{
      '/x/Kinderserien': [_Nas._folder('/x/Kinderserien/Michel')],
      '/x/Michel': [
        _Nas._folder('/x/Michel/Staffel 1'),
        _Nas._folder('/x/Michel/Staffel 2'),
      ],
      '/x/Michel/Staffel 1': [
        _Nas._file('/x/Michel/Staffel 1/01.mkv'),
        _Nas._file('/x/Michel/Staffel 1/cover.jpg'),
      ],
      '/x/Folgen': [
        _Nas._file('/x/Folgen/Folge 1.mkv'),
        _Nas._file('/x/Folgen/Folge 2.mkv'),
      ],
      '/x/Film': [_Nas._file('/x/Film/Film.mkv')],
    };
    Future<List<NasEntry>> list(String path) async => tree[path] ?? const [];
    Future<NasKind?> kind(String path) async =>
        (await describeNasFolder(path, list: list)).kind;

    expect(await kind('/x/Film'), NasKind.movie);
    expect(await kind('/x/Folgen'), NasKind.series);
    expect(await kind('/x/Kinderserien'), isNull);
    // Das Bild liegt erst in der Staffel, der Serienordner zeigt es trotzdem.
    final serie = await describeNasFolder('/x/Michel', list: list);
    expect(serie.kind, NasKind.series);
    expect(serie.image, '/x/Michel/Staffel 1/cover.jpg');
    expect(isSeasonFolder('S01', 'Michel'), isTrue);
    expect(isSeasonFolder('Michel 2', 'Michel'), isTrue);
    expect(isSeasonFolder('Nick Knatterton', 'Kinderserien'), isFalse);
  });

  test('Geteilte Filme sind keine Serie', () {
    expect(isEpisodes(['Film CD1.avi', 'Film CD2.avi']), isFalse);
    expect(isEpisodes(['Michel S01E01.avi', 'Michel S01E02.avi']), isTrue);
    expect(isEpisodes(['01 - Anfang.avi', '02 - Ende.avi']), isTrue);
    expect(isEpisodes(['a.avi', 'b.avi', 'c.avi', 'd.avi']), isTrue);
  });

  test('Der Proxy reicht mehrere Teile am Stück weiter', () async {
    HttpOverrides.global = null;
    final proxy = NasProxy((_) async => _Parts());
    addTearDown(proxy.close);
    final url = await proxy.urlForParts(1, ['/a.vob', '/b.vob']);
    final client = HttpClient();
    addTearDown(client.close);
    Future<List<int>> get(String? range) async {
      final request = await client.getUrl(url);
      if (range != null) request.headers.set('range', range);
      final response = await request.close();
      return response.expand((c) => c).toList();
    }

    expect(await get(null), [1, 2, 3, 4, 5]);
    // Ein Bereich über die Grenze zwischen beiden Teilen.
    expect(await get('bytes=2-3'), [3, 4]);
    expect(await get('bytes=4-'), [5]);
  });

  testWidgets('DVD-Ordner startet direkt den Hauptfilm', (tester) async {
    final app = await _start(tester);
    await app.complete(
      SettingsRepository(app.db).write(
        'nas.library',
        '{"visible":true,"folders":[{"serverId":1,"folder":"/Dvds"}]}',
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await app.start();
    await app.waitForCatalog();

    await tester.tap(find.text('MEINE VIDEOS'));
    await app.waitFor(find.text('Die Miami Cops'));
    // Der lange Titel läuft unter dem Löschen-Knopf durch: die Kachel antippen.
    await tester.tap(
      find
          .ancestor(
            of: find.text('Die Miami Cops'),
            matching: find.byType(FocusCard),
          )
          .first,
      warnIfMissed: false,
    );
    for (var i = 0; i < 40 && app.played.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(app.played.single.title, 'Die Miami Cops');
    // Der größte Titel, in der richtigen Reihenfolge und ohne Menü.
    expect(app.played.single.uri.queryParametersAll['p'], [
      '/Dvds/Die Miami Cops/VIDEO_TS/VTS_02_1.VOB',
      '/Dvds/Die Miami Cops/VIDEO_TS/VTS_02_2.VOB',
    ]);
    expect(find.text('VIDEO TS'), findsNothing);
  });

  Future<void> openSeries(AppHarness app, WidgetTester tester) async {
    await app.complete(
      SettingsRepository(app.db).write(
        'nas.library',
        '{"visible":true,"folders":[{"serverId":1,"folder":"/Serien"}]}',
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('MEINE VIDEOS'));
    await app.waitFor(find.text('Die Serie'));
  }

  Future<void> played(AppHarness app, WidgetTester tester) async {
    for (var i = 0; i < 40 && app.played.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
  }

  testWidgets('Mit mehreren Freigaben steht der Fokus auf der ersten', (
    tester,
  ) async {
    final app = await _start(tester);
    await app.complete(
      SettingsRepository(app.db).write(
        'nas.library',
        '{"visible":true,"folders":['
            '{"serverId":1,"folder":"/Medien/Filme","name":"Kino"},'
            '{"serverId":1,"folder":"/Serien"}]}',
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('MEINE VIDEOS'));
    await app.waitFor(find.text('Der Leuchtturm (2019)'));
    expect(app.focusedText, 'Kino');
    // Nach unten geht es in die Videos der Freigabe.
    await app.press(LogicalKeyboardKey.arrowDown);
    expect(app.focusedText, isNot('Kino'));
  });

  testWidgets(
    'Folgen: nächste in Zahlenreihenfolge, dann die nächste Staffel',
    (tester) async {
      final app = await _start(tester);
      await openSeries(app, tester);
      await tester.tap(find.text('Die Serie'));
      await app.waitFor(find.text('Staffel 1'));
      await tester.tap(find.text('Staffel 1'));
      await app.waitFor(find.text('S1 F1'));
      await tester.tap(find.text('S1 F1'));
      await played(app, tester);

      List<String?> path(PlaybackRequest? r) => r!.uri.queryParametersAll['p']!;
      final first = app.played.single;
      expect(path(first), ['/Serien/Die Serie/Staffel 1/S01E01.mkv']);
      final second = first.next!();
      expect(path(second), ['/Serien/Die Serie/Staffel 1/S01E02.mkv']);
      // 2 vor 10, nicht nach dem Alphabet.
      final third = second!.next!();
      expect(path(third), ['/Serien/Die Serie/Staffel 1/S01E10.mkv']);
      final fourth = third!.next!();
      expect(path(fourth), ['/Serien/Die Serie/Staffel 2/S02E01.mkv']);
      expect(fourth!.next, isNull);
    },
  );

  testWidgets('Gesehen: Häkchen, Fortschritt in Prozent, Ordner zählen mit', (
    tester,
  ) async {
    final app = await _start(tester);
    await app.complete(
      SettingsRepository(app.db).write(
        'nas.positions',
        '{"1:/Serien/Die Serie/Staffel 1/S01E01.mkv":[3500,3600],'
            '"1:/Serien/Die Serie/Staffel 1/S01E02.mkv":[1800,3600]}',
      ),
    );
    await openSeries(app, tester);
    // Die Serie hat vier Folgen, eine ist gesehen.
    await app.waitFor(find.text('25 %'));
    await tester.tap(find.text('Die Serie'));
    await app.waitFor(find.text('Staffel 1'));
    // Von drei Folgen der Staffel ist eine gesehen.
    await app.waitFor(find.text('33 %'));
    await tester.tap(find.text('Staffel 1'));
    await app.waitFor(find.text('S1 F1'));
    await app.waitFor(find.text('50 %'));
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
  });

  testWidgets(
    'Angeschaut: Prozent erscheinen sofort und bleiben nach dem Neustart',
    (tester) async {
      final app = await _start(tester);
      await openSeries(app, tester);
      await tester.tap(find.text('Die Serie'));
      await app.waitFor(find.text('Staffel 1'));
      await tester.tap(find.text('Staffel 1'));
      await app.waitFor(find.text('S1 F1'));
      await tester.tap(find.text('S1 F1'));
      await played(app, tester);

      // Zur Hälfte gesehen: Der Player meldet die Stelle.
      app.played.single.onProgress!(
        const Duration(minutes: 23, seconds: 24),
        const Duration(hours: 1),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      // Nach dem Player liest die Liste den Stand neu.
      ProviderScope.containerOf(
        tester.element(find.byType(NasLibraryScreen).last),
      ).invalidate(nasProgressProvider);
      await app.waitFor(find.text('39 %'));

      // Nach dem Neustart steht es noch da.
      await tester.pumpWidget(const SizedBox());
      await app.start();
      await app.waitForCatalog();
      await tester.tap(find.text('MEINE VIDEOS'));
      await app.waitFor(find.text('Die Serie'));
      await tester.tap(find.text('Die Serie'));
      await app.waitFor(find.text('Staffel 1'));
      await tester.tap(find.text('Staffel 1'));
      await app.waitFor(find.text('S1 F1'));
      await app.waitFor(find.text('39 %'));
    },
  );
}
