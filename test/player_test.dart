import 'package:denns_iptv/core/platform/device.dart';
import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/data/repositories/user_data_repository.dart';
import 'package:denns_iptv/features/player/media_tracks.dart';
import 'package:denns_iptv/features/player/player_screen.dart';
import 'package:denns_iptv/features/player/player_settings.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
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

const _hour = Duration(hours: 1);

Duration _min(int minutes) => Duration(minutes: minutes);

Future<AppHarness> _start(
  WidgetTester tester, {
  Size size = const Size(960, 540),
  bool isTv = false,
  bool isDesktop = false,
}) async {
  final app = await AppHarness.create(
    tester,
    size: size,
    isTv: isTv,
    isDesktop: isDesktop,
    usePlayer: true,
  );
  app.server.responses.addAll({
    'get_live_categories': [
      {'category_id': '1', 'category_name': 'Vollprogramm'},
    ],
    'get_live_streams': [
      for (var i = 1; i <= 5; i++)
        {
          'stream_id': i,
          'num': i,
          'name': 'Sender $i',
          'category_id': '1',
          'epg_channel_id': 'epg$i',
        },
    ],
    'get_series': [
      {'series_id': 7, 'name': 'Die Serie', 'category_id': '9'},
    ],
    'get_series_info': {
      'episodes': {
        '1': [
          for (var i = 1; i <= 2; i++)
            {
              'id': '${100 + i}',
              'episode_num': i,
              'title': 'Teil $i',
              'container_extension': 'mkv',
            },
        ],
      },
    },
    'get_vod_info': <String, Object>{},
    'get_short_epg': {
      'epg_listings': [
        AppHarness.program('Nachrichten', -10, 20),
        AppHarness.program('Wetter', 20, 40),
      ],
    },
  });
  await app.addProfile('Anna');
  await app.start();
  // Auf kleinen Displays sind nicht alle Kacheln sichtbar.
  await app.waitForCatalog();
  return app;
}

Future<void> _settle(AppHarness app) async {
  // Öffnen geschieht asynchron, beim Zappen zusätzlich verzögert.
  await app.tester.pump(const Duration(milliseconds: 400));
  await app.tester.pump();
}

Future<void> _openLive(AppHarness app) async {
  await app.tester.tap(find.text('LIVE-TV'));
  await app.waitFor(find.text('Sender 2'));
  await app.tester.tap(find.text('Sender 2').first);
  if (app.tester.view.physicalSize.width >= 820) {
    // Erst tippen startet die Vorschau, nochmal tippen das Vollbild.
    await app.tester.pump();
    expect(app.engine.opened, hasLength(1));
    await app.tester.tap(find.text('Sender 2').first);
  }
  await app.waitFor(find.byType(PlayerScreen));
  await app.waitFor(find.byKey(const ValueKey('video')));
}

Future<void> _openMovie(AppHarness app) async {
  await app.tester.tap(find.text('FILME'));
  await app.waitFor(find.text('Film'));
  await app.tester.tap(find.text('Film'));
  await app.waitFor(find.text('Abspielen'));
  await app.tester.tap(find.text('Abspielen'));
  await app.waitFor(find.byKey(const ValueKey('video')));
}

double _opacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find
          .ancestor(
            of: find.byIcon(Icons.aspect_ratio_rounded),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    )
    .opacity;

Finder _icon(String label) =>
    find.byWidgetPredicate((w) => w is AppIconButton && w.label == label);

void main() {
  testWidgets('Live: zappen, Leiste, Favorit und zurück', (tester) async {
    final app = await _start(tester, isTv: true);
    await _openLive(app);
    final engine = app.engine;
    expect(engine.opened.single.path, '/live/anna/geheim/2.ts');
    engine.playTo(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await app.waitFor(find.text('Nachrichten'));

    // Schnelles Zappen öffnet nur den letzten Sender.
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(_up);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('4  Sender 4'), findsOneWidget);
    expect(engine.opened, hasLength(1));
    // Der alte Stream läuft noch kurz weiter und zählt nicht.
    engine.playTo(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await _settle(app);
    expect(engine.opened.last.path, '/live/anna/geheim/4.ts');
    expect(engine.opened, hasLength(2));

    // Von vorn nach hinten herum.
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(_down);
    }
    await _settle(app);
    expect(engine.opened.last.path, '/live/anna/geheim/5.ts');
    await tester.sendKeyEvent(LogicalKeyboardKey.channelUp);
    await _settle(app);
    expect(engine.opened.last.path, '/live/anna/geheim/1.ts');
    engine.playTo(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_opacity(tester), 0);

    // OK öffnet die Leiste, Zurück schließt sie, erst dann den Player.
    await app.press(_ok);
    await tester.pump();
    expect(_opacity(tester), 1);
    expect(app.focusedText, 'Pause');
    for (var i = 0; i < 2; i++) {
      await app.press(_right);
    }
    expect(app.focusedText, 'Aufnehmen');
    await app.press(_right);
    expect(app.focusedText, 'Favorit');
    await app.press(_ok);
    await app.waitFor(find.byIcon(Icons.favorite_rounded));
    // Auch Ordner erreicht man im Vollbild.
    await app.press(_right);
    expect(app.focusedText, 'Zu Ordner');
    await app.press(_ok);
    await app.waitFor(find.text('Zu Ordner hinzufügen'));
    await app.press(_back);
    await app.waitGone(find.text('Zu Ordner hinzufügen'));
    await app.press(_back);
    expect(_opacity(tester), 0);
    expect(find.byType(PlayerScreen), findsOneWidget);
    // Zurück in der Liste läuft dieselbe Wiedergabe als Vorschau weiter, ohne
    // neu zu öffnen.
    final opened = engine.opened.length;
    await app.press(_back);
    expect(find.byType(PlayerScreen), findsNothing);
    expect(engine.disposed, isFalse);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.opened, hasLength(opened));
    // Es ist der Sender, auf den zuletzt geschaltet wurde.
    expect(engine.opened.last.path, '/live/anna/geheim/1.ts');
    // Auch die Markierung steht auf ihm, nicht auf dem, mit dem es losging.
    expect(app.focusedText, contains('Sender 1'));
    // Das Bild steht wieder als Vorschau in der Liste.
    expect(find.byKey(const ValueKey('video')), findsOneWidget);
  });

  testWidgets('Live: Verbindung wird von selbst wiederhergestellt', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await _openLive(app);
    final engine = app.engine;
    engine.playTo(const Duration(seconds: 1));
    engine.drop();
    await tester.pump();
    expect(find.textContaining('wiederhergestellt'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(engine.opened, hasLength(2));
    engine.playTo(const Duration(seconds: 1));
    await tester.pump();
    expect(find.textContaining('wiederhergestellt'), findsNothing);

    // Bleibt das Bild stehen, wird ebenfalls neu verbunden.
    for (var i = 0; i < 23; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(engine.opened, hasLength(3));

    // Reißt die Verbindung immer wieder ab, ist irgendwann Schluss.
    for (var i = 0; i < 4; i++) {
      engine.playTo(const Duration(seconds: 1));
      engine.drop();
      await tester.pump(const Duration(seconds: 9));
      await tester.pump();
    }
    expect(find.textContaining('nicht abspielen'), findsOneWidget);
    expect(engine.calls, contains('stop'));
    expect(app.focusedText, 'Erneut versuchen');
    final count = engine.opened.length;
    await app.press(_ok);
    expect(engine.opened, hasLength(count + 1));

    // Ein toter Sender: wenige Versuche, dann weiterzappen.
    engine.fail();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    engine.fail();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    await app.press(_up);
    await _settle(app);
    expect(engine.opened.last.path, '/live/anna/geheim/3.ts');
    engine.playTo(const Duration(seconds: 1));
    await app.press(_ok);
    await tester.pump();
    expect(app.focusedText, 'Pause');
  });

  testWidgets('Live: Pause setzt in der Gegenwart fort, Hintergrund trennt', (
    tester,
  ) async {
    final app = await _start(tester);
    await _openLive(app);
    final engine = app.engine;
    engine.playTo(const Duration(seconds: 1));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(engine.calls.last, 'pause');
    expect(find.text('Weiter'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlay);
    await tester.pump();
    expect(engine.opened, hasLength(2));

    engine.playTo(const Duration(seconds: 1));
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(engine.calls.last, 'stop');
    for (final state in const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(engine.opened, hasLength(3));
  });

  testWidgets('Film: spulen, anhalten, Spuren und Bildformat merken', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await _openMovie(app);
    final engine = app.engine;
    // Voreinstellung: deutscher Ton, keine Untertitel.
    expect(engine.opened.single.settings.audioLanguage, 'de');
    expect(engine.opened.single.settings.subtitleLanguage, isNull);
    engine
      ..playTo(_min(10), total: _hour)
      ..tracks.value = const MediaTracks(
        audio: [
          MediaTrack('1', language: 'ger', channels: 6),
          MediaTrack('2', language: 'eng'),
        ],
        subtitles: [MediaTrack('1', language: 'ger', title: 'Forced')],
        audioId: '1',
      );
    await tester.pump();
    expect(find.text('10:00'), findsOneWidget);
    expect(find.text('1:00:00'), findsOneWidget);

    // Mehrfaches Drücken spult nur einmal.
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(_right);
    }
    await tester.sendKeyEvent(_left);
    await tester.pump();
    expect(find.text('10:20'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.calls.where((call) => call.startsWith('seek')), ['seek 620']);
    // Verspätete Meldungen lassen die Anzeige nicht zurückspringen.
    engine.playTo(const Duration(minutes: 10, seconds: 1));
    await tester.pump();
    expect(find.text('10:20'), findsOneWidget);
    engine.playTo(const Duration(minutes: 10, seconds: 21));
    await tester.pump();
    expect(find.text('10:21'), findsOneWidget);

    await app.press(_ok);
    expect(engine.calls.last, 'pause');
    // Angehalten bleibt die Leiste stehen.
    await tester.pump(const Duration(seconds: 12));
    expect(_opacity(tester), 1);
    await app.press(_ok);
    expect(engine.calls.last, 'play');

    await app.press(_down);
    await tester.pump();
    expect(app.focusedText, 'Pause');
    // Von den Knöpfen führt „hoch“ zurück zur Zeitleiste, dort spult links.
    await app.press(_up);
    await app.press(_down);
    expect(app.focusedText, 'Pause');
    await app.press(_right);
    expect(app.focusedText, 'Stopp');
    await app.press(_right);
    expect(app.focusedText, 'Von Anfang an');
    await app.press(_right);
    expect(app.focusedText, 'Ton');
    await app.press(_ok);
    expect(app.focusedText, 'Deutsch · 5.1');
    await app.press(_down);
    expect(app.focusedText, 'Englisch');
    await app.press(_ok);
    expect(engine.calls.last, 'audio 2');
    expect(app.focusedText, 'Ton');
    await app.press(_right);
    expect(app.focusedText, 'Ton-Versatz');
    await app.press(_ok);
    expect(app.focusedText, 'Ohne Versatz');
    await app.press(_down);
    await app.press(_ok);
    expect(engine.audioDelay, const Duration(milliseconds: 100));
    await app.press(_right);
    await app.press(_ok);
    expect(app.focusedText, 'Aus');
    await app.press(_down);
    expect(app.focusedText, 'Deutsch · Forced');
    await app.press(_ok);
    expect(engine.calls.last, 'subtitle 1');

    await app.press(_right);
    expect(engine.fit, BoxFit.contain);
    await app.press(_ok);
    await app.press(_down);
    await app.press(_down);
    await app.press(_ok);
    expect(engine.fit, BoxFit.cover);

    Map<String, String>? stored;
    Future<void> read() async =>
        stored = await SettingsRepository(app.db).readAll();
    await app.complete(Future<void>.delayed(const Duration(milliseconds: 100)));
    await app.complete(read());
    final settings = PlayerSettings.fromMap(stored!);
    expect(settings.audioLanguage, 'eng');
    expect(settings.subtitleLanguage, 'ger');
    expect(settings.format, PictureFormat.zoom);

    // Verlassen speichert die Stelle.
    await app.press(_back);
    await app.press(_back);
    await app.waitFor(find.text('Fortsetzen ab 10:21'));
  });

  testWidgets('Serie: Abbruch setzt fort, danach kommt die nächste Folge', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await app.complete(
      UserDataRepository(app.db, 1).saveProgress(
        const WatchedItem.episode(
          itemId: 101,
          seriesId: 7,
          season: 1,
          episode: 1,
          title: 'Die Serie',
          subtitle: 'Teil 1',
          extension: 'mkv',
        ),
        position: _min(20),
        duration: _hour,
      ),
    );
    await tester.tap(find.text('SERIEN'));
    await app.waitFor(find.text('Die Serie'));
    await tester.tap(find.text('Die Serie'));
    await app.waitFor(find.text('S1 F1 weitersehen'));
    await tester.tap(find.text('S1 F1 weitersehen'));
    // Bei einem angefangenen Titel fragt die App, wo es weitergeht.
    await app.waitFor(find.text('Wo möchtest du weitermachen?'));
    await tester.tap(find.text('Fortsetzen ab 20:00'));
    await app.waitFor(find.byKey(const ValueKey('video')));
    final engine = app.engine;
    expect(engine.opened.single.startAt, _min(20));
    engine.playTo(_min(30), total: _hour);
    await tester.pump();

    engine.drop();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(engine.opened.last.startAt, _min(30));

    engine.playTo(_min(59), total: _hour);
    engine.drop();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Nächste Folge in 8 s'), findsOneWidget);
    expect(app.focusedText, 'Jetzt abspielen');
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump();
    expect(engine.opened.last.path, '/series/anna/geheim/102.mkv');
    expect(engine.opened.last.startAt, Duration.zero);
    expect(find.text('S1 F2 · Teil 2'), findsOneWidget);
    expect(find.text('Nächste'), findsNothing);

    engine.playTo(_min(60), total: _hour);
    engine.drop();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Du hast alles gesehen.'), findsOneWidget);
    await app.press(_ok);
    expect(engine.opened.last.path, '/series/anna/geheim/102.mkv');
  });

  testWidgets('Kiosk: kein Vollbild-Knopf, das Vollbild bleibt', (
    tester,
  ) async {
    final app = await _start(tester, isDesktop: true);
    app.overrides.add(kioskProvider.overrideWithValue(true));
    await app.tester.pumpWidget(const SizedBox());
    await app.start();
    await app.waitForCatalog();
    await _openMovie(app);
    final engine = app.engine;
    engine.playTo(_min(10), total: _hour);
    await tester.pump();

    // Weder Taste F noch Doppeltippen schalten das Vollbild um.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(app.window.active, isFalse);
    await tester.tapAt(const Offset(480, 200));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(480, 200));
    await tester.pump();
    expect(app.window.active, isFalse);

    // Die Leiste zeigt den Knopf nicht, die Lautstärke bleibt.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 200));
    await mouse.moveTo(const Offset(310, 210));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_icon('Vollbild'), findsNothing);
    expect(find.byType(Slider), findsWidgets);
  });

  testWidgets('Desktop: Tastatur, Maus, Vollbild und Lautstärke', (
    tester,
  ) async {
    final app = await _start(tester, isDesktop: true);
    await _openMovie(app);
    final engine = app.engine;
    engine.playTo(_min(10), total: _hour);
    await tester.pump();

    await app.press(_down);
    expect(engine.calls.last, 'volume 95');
    expect(find.text('95 %'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    expect(engine.calls.last, 'volume 0');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    expect(engine.calls.last, 'volume 95');
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(480, 200),
        scrollDelta: Offset(0, -20),
      ),
    );
    expect(engine.calls.last, 'volume 100');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(engine.calls.last, 'pause');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(engine.calls.last, 'play');
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(app.window.active, isTrue);
    // Esc beendet erst das Vollbild, dann den Player.
    await app.press(_back);
    expect(app.window.active, isFalse);
    expect(find.byType(PlayerScreen), findsOneWidget);
    await tester.tapAt(const Offset(480, 200));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(480, 200));
    await tester.pump();
    expect(app.window.active, isTrue);

    // Mausbewegung blendet ein, der Balken spult.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_opacity(tester), 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 200));
    await mouse.moveTo(const Offset(310, 210));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_opacity(tester), 1);
    await tester.tap(find.byType(Slider).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.calls.last, 'seek 1800');

    await tester.tap(_icon('Zurück').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlayerScreen), findsNothing);
    expect(app.window.active, isFalse);
    await mouse.removePointer();
  });

  testWidgets('Smartphone: wischen, doppelt tippen, antippen', (tester) async {
    final app = await _start(tester, size: const Size(800, 360));
    await _openMovie(app);
    final engine = app.engine;
    engine.playTo(_min(10), total: _hour);
    await tester.pump();

    Future<void> swipe(double x, double distance) async {
      final finger = await tester.startGesture(Offset(x, 180));
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(Offset(0, distance / 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await tester.pump();
    }

    await swipe(700, -100);
    expect(app.levels.currentVolume, greaterThan(0.6));
    expect(app.levels.currentBrightness, 0.5);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    await swipe(100, 100);
    expect(app.levels.currentBrightness, lessThan(0.4));
    expect(find.byIcon(Icons.brightness_6_rounded), findsOneWidget);

    Future<void> doubleTap(double x) async {
      await tester.tapAt(Offset(x, 180));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(Offset(x, 180));
      await tester.pump(const Duration(milliseconds: 500));
    }

    await doubleTap(700);
    expect(engine.calls.last, 'seek 610');
    await doubleTap(100);
    expect(engine.calls.last, 'seek 600');

    await tester.tapAt(const Offset(400, 180));
    await tester.pump(const Duration(milliseconds: 600));
    expect(_opacity(tester), 0);
    await tester.tapAt(const Offset(400, 180));
    await tester.pump(const Duration(milliseconds: 600));
    expect(_opacity(tester), 1);

    // Am Ende der Wischleiste gilt wieder die Helligkeit des Geräts.
    await tester.tap(_icon('Zurück').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(app.levels.wasReset, isTrue);
  });

  for (final (name, size) in const [
    ('hochkant', Size(360, 640)),
    ('klein quer', Size(568, 320)),
  ]) {
    testWidgets('Player passt auf: $name', (tester) async {
      final app = await _start(tester, size: size);
      await _openLive(app);
      app.engine.playTo(const Duration(seconds: 1));
      await app.waitFor(find.text('Nachrichten'));
      app.engine.drop();
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        app.engine.drop();
        await tester.pump(const Duration(seconds: 9));
        await tester.pump();
      }
      expect(find.textContaining('nicht abspielen'), findsOneWidget);
    });
  }

  test('Neue Einstellungen werden gespeichert und begrenzt', () {
    final settings = PlayerSettings.fromMap(
      const PlayerSettings(
            liveFormat: LiveFormat.hls,
            autoNext: false,
            introSkipSeconds: 60,
            backdropBrightness: 4,
          )
          .toMap()
          .entries
          .where((e) => e.value != null)
          .fold(<String, String>{}, (map, e) => map..[e.key] = e.value!),
    );
    expect(settings.liveFormat, LiveFormat.hls);
    expect(settings.autoNext, isFalse);
    expect(settings.introSkipSeconds, 60);
    expect(settings.backdropBrightness, 4);
    final broken = PlayerSettings.fromMap(const {
      'player.intro_skip': '9999',
      'ui.backdrop_brightness': '-3',
    });
    expect(broken.introSkipSeconds, 300);
    expect(broken.backdropBrightness, 0);
    expect(broken.autoNext, isTrue);
  });

  testWidgets('Fernseher: Zurück blendet die offene Leiste erst aus', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await _openMovie(app);
    final engine = app.engine;
    engine.playTo(_min(1), total: _hour);
    await tester.pump();
    // Gleich nach dem Start steht die Leiste noch, ohne dass man sie wählte.
    expect(_opacity(tester), 1);
    // Filme lassen sich im Vollbild in einen Ordner legen.
    expect(find.text('Zu Ordner'), findsOneWidget);
    await app.press(_back);
    expect(_opacity(tester), 0);
    expect(find.byType(PlayerScreen), findsOneWidget);
    await app.press(_back);
    expect(find.byType(PlayerScreen), findsNothing);
  });

  testWidgets('Fernseher: Die mit Zurück ausgeblendete Leiste bleibt weg', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await _openMovie(app);
    final engine = app.engine;
    // Der Stream läuft noch nicht, die Leiste steht schon.
    expect(_opacity(tester), 1);
    await app.press(_back);
    expect(_opacity(tester), 0);
    // Beginnt er erst jetzt, kommt sie nicht wieder.
    engine.playTo(_min(1), total: _hour);
    await tester.pump(const Duration(milliseconds: 600));
    expect(_opacity(tester), 0);
    expect(find.byType(PlayerScreen), findsOneWidget);
    // OK holt sie zurück.
    await app.press(_ok);
    await tester.pump();
    expect(_opacity(tester), 1);
  });

  testWidgets('Film: Intro überspringen und von Anfang an', (tester) async {
    final app = await _start(tester, isTv: true);
    await _openMovie(app);
    final engine = app.engine;
    engine.playTo(_min(10), total: _hour);
    await tester.pump();
    await app.press(_down);
    expect(app.focusedText, 'Pause');
    for (var i = 0; i < 5; i++) {
      await app.press(_right);
    }
    expect(app.focusedText, 'Intro');
    await app.press(_ok);
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.calls.last, 'seek ${10 * 60 + 85}');
    // Tempo und Decoder stehen nicht mehr in der Leiste.
    expect(find.text('Tempo'), findsNothing);
    expect(find.text('Decoder'), findsNothing);
    // Von Anfang an öffnet den Titel neu.
    for (var i = 0; i < 3; i++) {
      await app.press(_left);
    }
    expect(app.focusedText, 'Von Anfang an');
    final opened = engine.opened.length;
    await app.press(_ok);
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.opened, hasLength(opened + 1));
    expect(engine.opened.last.startAt ?? Duration.zero, Duration.zero);
  });

  test('Spuren verständlich benannt', () {
    String label(MediaTrack track) => trackLabel(track, 3);
    expect(label(const MediaTrack('1', language: 'deu')), 'Deutsch');
    expect(label(const MediaTrack('1', language: 'de-AT')), 'Deutsch');
    expect(label(const MediaTrack('1', language: 'und')), 'Spur 3');
    expect(label(const MediaTrack('1', language: 'xyz')), 'XYZ');
    expect(label(const MediaTrack('1', title: 'Kommentar')), 'Kommentar');
    expect(
      label(const MediaTrack('1', language: 'en', title: 'SDH', channels: 2)),
      'Englisch · Stereo · SDH',
    );
    expect(languageCodes('ger'), ['de', 'deu', 'ger']);
  });

  testWidgets('Datenbank einer älteren Version wird erweitert', (tester) async {
    await tester.runAsync(() async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) => raw.execute('PRAGMA user_version = 1'),
        ),
      );
      final settings = SettingsRepository(db);
      await settings.write('a', '1');
      await settings.write('a', '2');
      expect(await settings.readAll(), {'a': '2'});
      await settings.write('a', null);
      expect(await settings.readAll(), isEmpty);
      await db.close();
    });
  });
}
