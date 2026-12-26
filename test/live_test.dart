import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/core/widgets/app_text_field.dart';
import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/features/epg/guide_slots.dart';
import 'package:denns_iptv/features/live/live_preview.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

const _up = LogicalKeyboardKey.arrowUp;
const _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft;
const _right = LogicalKeyboardKey.arrowRight;
const _ok = LogicalKeyboardKey.select;

Finder _iconButton(String label) =>
    find.byWidgetPredicate((w) => w is AppIconButton && w.label == label);

/// Zwei Kategorien: "Nachrichten" mit 100 Sendern, "Sport" mit 2 Sendern.
void _fillServer(AppHarness app) {
  app.server.responses.addAll({
    'get_live_categories': [
      {'category_id': '1', 'category_name': 'Nachrichten'},
      {'category_id': '2', 'category_name': 'Sport'},
    ],
    'get_live_streams': [
      for (var i = 1; i <= 102; i++)
        {
          'stream_id': i,
          'name': 'Sender $i',
          'category_id': i <= 100 ? '1' : '2',
          'epg_channel_id': 'epg$i',
          'tv_archive': 1,
          'tv_archive_duration': 3,
        },
    ],
  });
  final programs = [
    AppHarness.program('Vorhin', -100, -20),
    // Lang genug, damit der sichtbare Teil im Raster auf schmalen Bildschirmen
    // zu jeder Minute breit genug für den Titel bleibt.
    AppHarness.program('Läuft', -20, 40),
    AppHarness.program('Danach', 40, 100),
  ];
  app.server.responses['get_simple_data_table'] = {'epg_listings': programs};
  app.server.responses['get_short_epg'] = {
    'epg_listings': programs.skip(1).toList(),
  };
}

Future<AppHarness> _start(
  WidgetTester tester, {
  Size size = const Size(960, 540),
  bool isTv = false,
}) async {
  final app = await AppHarness.create(tester, size: size, isTv: isTv);
  _fillServer(app);
  await app.addProfile('Anna');
  await app.start();
  await app.waitForCatalog();
  return app;
}

Future<void> _openLive(AppHarness app) async {
  await app.tester.tap(find.text('LIVE-TV'));
  await app.waitFor(find.text('Sender 1'));
  await app.waitFor(find.text('Läuft'));
}

void main() {
  testWidgets('Fernseher: Eine Kategorie lädt nach fünf Sekunden von selbst', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await app.press(_ok);
    await app.waitFor(find.text('Sender 1'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(app.focusedText, contains('Alle Sender'));

    await app.press(_down);
    await app.press(_down);
    expect(app.focusedText, contains('Sport'));
    // Nach vier Sekunden noch nicht.
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Sender 1'), findsWidgets);
    expect(find.text('Sender 101'), findsNothing);
    // Nach fünf lädt die Kategorie, der Fokus bleibt in der Liste der
    // Kategorien.
    await tester.pump(const Duration(seconds: 2));
    await app.waitFor(find.text('Sender 101'));
    expect(find.text('Sender 1'), findsNothing);
    expect(app.focusedText, contains('Sport'));
  });

  testWidgets('Fernseher: Wartezeit und Cursor nach dem Laden einstellbar', (
    tester,
  ) async {
    final app = await AppHarness.create(
      tester,
      size: const Size(960, 540),
      isTv: true,
    );
    _fillServer(app);
    await app.addProfile('Anna');
    await app.complete(
      SettingsRepository(app.db).write('ui.categoryDwellSeconds', '2'),
    );
    await app.complete(
      SettingsRepository(app.db).write('ui.categoryDwellEnters', 'on'),
    );
    await app.start();
    await app.waitForCatalog();
    await app.press(_ok);
    await app.waitFor(find.text('Sender 1'));
    await tester.pump(const Duration(milliseconds: 400));
    await app.press(_down);
    await app.press(_down);
    expect(app.focusedText, contains('Sport'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Sender 101'), findsNothing);
    // Nach zwei Sekunden lädt die Kategorie, und der Fokus springt in die
    // Senderliste.
    await tester.pump(const Duration(seconds: 2));
    await app.waitFor(find.text('Sender 101'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(app.focusedText, contains('Sender 101'));
  });

  testWidgets('Einstellungen: Wartezeit und Cursor wählen', (tester) async {
    final app = await AppHarness.create(
      tester,
      size: const Size(960, 540),
      isTv: true,
    );
    _fillServer(app);
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await app.openSettings('ALLGEMEIN');
    await app.waitFor(find.text('Wartezeit für Kategorien'));
    expect(find.text('5 Sekunden'), findsOneWidget);
    expect(find.text('Bleibt bei den Kategorien'), findsOneWidget);

    await tester.tap(find.text('Wartezeit für Kategorien'));
    await app.waitFor(find.text('10 Sekunden'));
    await tester.tap(find.text('10 Sekunden'));
    await app.waitFor(find.text('10 Sekunden'));
    await tester.tap(find.text('Cursor nach dem Laden'));
    await app.waitFor(find.text('Springt in die Senderliste'));
    await tester.tap(find.text('Springt in die Senderliste'));
    await app.waitFor(find.text('Springt in die Senderliste'));

    final stored = await app.db.select(app.db.appSettings).get();
    final values = {for (final s in stored) s.key: s.value};
    expect(values['ui.categoryDwellSeconds'], '10');
    expect(values['ui.categoryDwellEnters'], 'on');
    // Ausgeschaltet verschwinden beide.
    await tester.tap(find.text('Kategorie automatisch laden'));
    await app.waitGone(find.text('Wartezeit für Kategorien'));
  });

  testWidgets('Fernseher: Das Laden nach fünf Sekunden lässt sich abschalten', (
    tester,
  ) async {
    final app = await AppHarness.create(
      tester,
      size: const Size(960, 540),
      isTv: true,
    );
    _fillServer(app);
    await app.addProfile('Anna');
    await app.complete(
      SettingsRepository(app.db).write('ui.categoryDwell', 'off'),
    );
    await app.start();
    await app.waitForCatalog();
    await app.press(_ok);
    await app.waitFor(find.text('Sender 1'));
    await tester.pump(const Duration(milliseconds: 400));
    await app.press(_down);
    await app.press(_down);
    expect(app.focusedText, contains('Sport'));
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Sender 101'), findsNothing);
    expect(find.text('Sender 1'), findsWidgets);
  });

  testWidgets('Fernseher: Kategorie, Sender, Favorit und Wiedergabe', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await app.press(_ok);
    await app.waitFor(find.text('Sender 1'));
    await app.waitFor(find.text('Läuft'));
    // Am Fernseher beginnt Live-TV in der ersten Spalte bei "Alle Sender".
    await tester.pump(const Duration(milliseconds: 400));
    expect(app.focusedText, contains('Alle Sender'));
    await app.press(_right);
    expect(app.focusedText, contains('Sender 1'));

    await app.press(_down);
    expect(app.focusedText, contains('Sender 2'));
    // Erstes OK startet die Vorschau, zweites das Vollbild.
    await app.press(_ok);
    expect(app.played, isEmpty);
    expect(app.engine.opened.single.path, '/live/anna/geheim/2.ts');
    expect(find.text('Nochmal tippen für Vollbild'), findsOneWidget);
    // Am Fernseher folgt die Kurzinfo dem Fokus, die Vorschau läuft weiter.
    await app.press(_down);
    expect(app.focusedText, contains('Sender 3'));
    expect(
      find.descendant(
        of: find.byType(LiveDetails),
        matching: find.text('Sender 3'),
      ),
      findsOneWidget,
    );
    expect(app.engine.opened, hasLength(1));
    await app.press(_up);
    await app.press(_ok);
    expect(app.engine.disposed, isFalse, reason: 'geht an den Player');
    expect(app.played.single.title, 'Sender 2');
    expect(app.played.single.adopted, same(app.engine));
    expect(app.played.single.subtitle, 'Läuft');
    expect(app.played.single.isLive, isTrue);
    expect(app.played.single.uri.path, '/live/anna/geheim/2.ts');

    // Zurück in der Liste läuft dieselbe Wiedergabe als Vorschau weiter.
    final opened = app.engine.opened.length;
    expect(app.played.single.release!(app.engine), isTrue);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(app.engine.opened, hasLength(opened), reason: 'ohne neu zu öffnen');
    expect(app.engine.disposed, isFalse);
    expect(find.text('Nochmal tippen für Vollbild'), findsOneWidget);

    // Rechts liegen die Aktionen des Senders, zurück geht es zur selben Zeile.
    await app.press(_right);
    // Mit laufender Vorschau steht oben das Bild, darunter die Aktionen.
    if (app.focusedText.isEmpty) await app.press(_down);
    expect(app.focusedText, 'Jetzt aufnehmen');
    await app.press(_down);
    expect(app.focusedText, 'Programm & Archiv');
    await app.press(_down);
    expect(app.focusedText, 'Zu Ordner');
    await app.press(_down);
    expect(app.focusedText, 'Zu Favoriten');
    await app.press(_ok);
    await app.waitFor(find.text('Favorit entfernen'));
    await app.press(_left);
    expect(app.focusedText, contains('Sender 2'));

    // Kategorie wechseln springt in die neue Senderliste.
    await app.press(_left);
    expect(app.focusedText, contains('Alle Sender'));
    await app.press(_down);
    await app.press(_down);
    await app.press(_ok);
    await app.waitFor(find.text('Sender 101'));
    expect(app.focusedText, contains('Sender 101'));
    await app.press(_down);
    await app.press(_down);
    expect(app.focusedText, contains('Sender 102'), reason: 'Listenende');

    await app.press(_left);
    // Über der obersten Kategorie liegt die Kopfzeile, also nur so weit.
    for (var i = 0; i < 3 && !app.focusedText.contains('Favoriten'); i++) {
      await app.press(_up);
    }
    expect(app.focusedText, contains('Favoriten'));
    await app.press(_ok);
    await app.waitFor(find.text('Sender 2'));
    expect(find.text('Sender 1'), findsNothing);
  });

  testWidgets('Ohne Fernseher bleibt die Kurzinfo beim laufenden Sender', (
    tester,
  ) async {
    final app = await _start(tester);
    await _openLive(app);
    String info() =>
        tester.widget<LiveDetails>(find.byType(LiveDetails)).channel.name;
    await tester.tap(find.text('Sender 2'));
    await tester.pump(const Duration(milliseconds: 400));
    await app.press(_down);
    expect(app.focusedText, contains('Sender 3'));
    expect(info(), 'Sender 2');
  });

  testWidgets('Fernseher: nach oben zu Multiview und Suche und zurück', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await app.press(_ok);
    await app.waitFor(find.text('Läuft'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(app.focusedText, contains('Alle Sender'));
    await app.press(_right);
    expect(app.focusedText, contains('Sender 1'));

    bool onMultiview() =>
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<AppIconButton>()
            ?.label ==
        'Multiview';
    bool onSearch() =>
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<AppTextField>() !=
        null;

    await app.press(_up);
    expect(onMultiview() || onSearch(), isTrue, reason: 'Kopfzeile');
    if (onSearch()) await app.press(_left);
    expect(onMultiview(), isTrue);
    await app.press(_right);
    expect(onSearch(), isTrue);
    await app.press(_left);
    expect(onMultiview(), isTrue);
    // Unten geht es in die Spalte zurück, aus der man kam.
    await app.press(_down);
    expect(app.focusedText, contains('Sender 1'));

    // Auch aus der Spalte der Kategorien.
    await app.press(_left);
    await app.press(_up);
    await app.press(_up);
    await app.press(_up);
    expect(onMultiview() || onSearch(), isTrue);
    await app.press(_down);
    expect(app.focusedText, contains('Favoriten'));
  });

  testWidgets('Gehaltene Pfeiltaste bleibt in der Senderliste', (tester) async {
    final app = await _start(tester, isTv: true);
    await app.press(_ok);
    await app.waitFor(find.text('Läuft'));
    await tester.pump(const Duration(milliseconds: 400));
    await app.press(_right);
    await tester.sendKeyDownEvent(_down);
    for (var i = 0; i < 120; i++) {
      await tester.sendKeyRepeatEvent(_down);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.sendKeyUpEvent(_down);
    await tester.pump(const Duration(milliseconds: 400));
    expect(app.focusedText, contains('Sender 102'));
    // Übersprungene Sender lösen keine Anfragen aus.
    expect(app.server.count('get_short_epg'), lessThan(40));
  });

  testWidgets('Programm eines Senders mit Catch-up', (tester) async {
    final app = await _start(tester);
    await _openLive(app);
    await tester.tap(_iconButton('Programm von Sender 1'));
    await app.waitFor(find.text('Über Danach'));
    expect(app.focusedText, contains('Läuft'));
    await app.press(_ok);
    expect(app.focusedText, 'Live ansehen');
    await app.press(LogicalKeyboardKey.escape);

    await app.press(_down);
    await app.press(_ok);
    expect(
      app.focusedText,
      'Schließen',
      reason: 'Zukunft ist nicht abspielbar',
    );
    await app.press(_ok);

    await app.press(_up);
    await app.press(_up);
    if (!app.focusedText.contains('Vorhin')) {
      // Kurz nach Mitternacht liegt die Sendung am Vortag.
      await app.press(_left);
      await app.press(_up);
      await app.press(_ok);
      await app.press(_right);
    }
    await app.press(_ok);
    expect(app.focusedText, 'Aufzeichnung ansehen');
    await app.press(_ok);
    expect(app.played.single.isLive, isFalse);
    expect(app.played.single.title, 'Vorhin');
    expect(
      app.played.single.uri.path,
      '/timeshift/anna/geheim/80/2026-01-02:03-04/1.ts',
    );
  });

  testWidgets('TV-Guide mit der Fernbedienung', (tester) async {
    final app = await _start(tester, isTv: true);
    await app.press(_down);
    await app.press(_right);
    expect(app.focusedText, 'TV-Guide');
    await app.press(_ok);
    await app.waitFor(find.text('Läuft'));

    await app.press(_ok);
    expect(app.focusedText, 'Live ansehen');
    await app.press(LogicalKeyboardKey.escape);

    // Links die vergangene Sendung, eine Zeile tiefer dieselbe Uhrzeit.
    await app.press(_left);
    await app.press(_down);
    await app.press(_ok);
    await app.waitFor(find.text('Aufzeichnung ansehen'));
    expect(find.textContaining('Sender 2 ·'), findsOneWidget);
    await app.press(_ok);
    expect(app.played.single.uri.path, endsWith('/2.ts'));

    // Oben geht es in die Werkzeugleiste und zurück.
    await app.press(_up);
    await app.press(_up);
    expect(FocusManager.instance.primaryFocus!.debugLabel, isNot('TV-Guide'));
    await app.press(_down);
    expect(FocusManager.instance.primaryFocus!.debugLabel, 'TV-Guide');
  });

  testWidgets('TV-Guide: Tage wechseln und zurück zu jetzt', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.text('TV-Guide'));
    await app.waitFor(find.text('Läuft'));
    await tester.tap(_iconButton('Tag vor'));
    await tester.pump();
    expect(find.text('Morgen'), findsOneWidget);
    expect(find.text('Läuft'), findsNothing);
    for (var i = 0; i < 20; i++) {
      await tester.tap(_iconButton('Tag zurück'));
      await tester.pump();
    }
    await tester.tap(find.text('Jetzt'));
    await tester.pump();
    expect(find.text('Heute'), findsOneWidget);
    expect(find.text('Läuft'), findsWidgets);
  });

  testWidgets('Fehler beim Laden des Programms', (tester) async {
    final app = await _start(tester);
    await _openLive(app);
    final epg = app.server.responses['get_simple_data_table'];
    app.server.responses['get_simple_data_table'] = '<html>';
    // Ohne gespeicherte Sendungen bleibt nur die Fehlermeldung.
    await app.complete(app.db.delete(app.db.epgPrograms).go());
    await tester.tap(_iconButton('Programm von Sender 1'));
    await app.waitFor(find.text('Erneut versuchen'));
    app.server.responses['get_simple_data_table'] = epg;
    await app.press(_ok);
    await app.waitFor(find.text('Läuft'));
  });

  for (final (name, size) in const [
    ('Handy hochkant', Size(360, 640)),
    ('Handy quer', Size(740, 360)),
    ('Desktop', Size(1600, 900)),
  ]) {
    testWidgets('Live-Screens passen auf: $name', (tester) async {
      final app = await _start(tester, size: size);
      await _openLive(app);
      await tester.tap(_iconButton('Programm von Sender 1'));
      await app.waitFor(find.text('Über Danach'));
      await tester.tap(find.text('Läuft').last);
      await app.waitFor(find.text('Live ansehen'));
      for (var i = 0; i < 3; i++) {
        await app.press(LogicalKeyboardKey.escape);
      }
      await tester.ensureVisible(find.text('TV-Guide'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('TV-Guide'));
      await app.waitFor(find.text('Läuft'));
      await tester.tap(find.text('Nachrichten'));
      await app.waitFor(find.text('Sport'));
      await tester.tap(find.text('Sport'));
      await app.waitFor(find.text('Läuft'));
    });
  }

  test('guideSlots füllt Lücken und entfernt Überschneidungen', () {
    final day = DateTime(2026, 1, 2);
    EpgProgram program(String title, int from, int to) => EpgProgram(
      profileId: 1,
      streamId: 1,
      start: day.add(Duration(hours: from)),
      stop: day.add(Duration(hours: to)),
      title: title,
      hasArchive: false,
    );
    final slots = guideSlots(
      [program('A', -1, 2), program('B', 1, 3), program('C', 5, 30)],
      day,
      day.add(const Duration(hours: 24)),
    );
    expect(
      [for (final s in slots) (s.program?.title, s.start.hour)],
      [('A', 0), ('B', 2), (null, 3), ('C', 5)],
    );
    expect(slots.last.stop, day.add(const Duration(hours: 24)));
  });
}
