import 'package:denns_iptv/core/constants/app_info.dart';
import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/core/widgets/focus_card.dart';
import 'package:denns_iptv/data/repositories/pin_repository.dart';
import 'package:denns_iptv/data/repositories/user_data_repository.dart';
import 'package:denns_iptv/data/database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';
import 'fake_updates.dart';

const _up = LogicalKeyboardKey.arrowUp;
const _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft;
const _right = LogicalKeyboardKey.arrowRight;
const _ok = LogicalKeyboardKey.select;
const _back = LogicalKeyboardKey.escape;

Finder _iconButton(String label) =>
    find.byWidgetPredicate((w) => w is AppIconButton && w.label == label);

Future<AppHarness> _start(
  WidgetTester tester, {
  bool isTv = false,
  Size size = const Size(960, 540),
  Future<void> Function(AppHarness app)? prepare,
}) async {
  final app = await AppHarness.create(tester, isTv: isTv, size: size);
  app.server.responses.addAll({
    'get_live_categories': [
      {'category_id': '1', 'category_name': 'Nachrichten'},
      {'category_id': '2', 'category_name': 'Erwachsene'},
    ],
    'get_live_streams': [
      {'stream_id': 1, 'name': 'Stern News', 'category_id': '1'},
      {'stream_id': 2, 'name': 'Stern Nacht', 'category_id': '2'},
      {'stream_id': 3, 'name': 'Stern Info', 'category_id': '1'},
    ],
    'get_vod_categories': [
      {'category_id': '5', 'category_name': 'Kino'},
      {'category_id': '6', 'category_name': 'Ab 18'},
    ],
    'get_vod_streams': [
      {'stream_id': 1, 'name': 'Der Stern', 'category_id': '5'},
      {'stream_id': 2, 'name': 'Stern der Nacht', 'category_id': '6'},
    ],
    'get_series_categories': [
      {'category_id': '9', 'category_name': 'Drama'},
    ],
    'get_series': [
      {'series_id': 7, 'name': 'Sternenzeit', 'category_id': '9'},
    ],
  });
  await app.addProfile('Anna');
  await prepare?.call(app);
  await app.start();
  await app.waitForCatalog();
  return app;
}

Future<void> _lock(AppHarness app, MediaKind kind, String category) =>
    app.complete(
      app.db
          .into(app.db.categorySettings)
          .insert(
            CategorySettingsCompanion.insert(
              profileId: 1,
              kind: kind,
              categoryId: category,
              locked: const Value(true),
            ),
          ),
    );

Future<void> _setPin(AppHarness app) =>
    app.complete(PinRepository(app.db).set('1234'));

Future<void> _type(AppHarness app, String digits) async {
  for (final digit in digits.split('')) {
    await app.press(
      LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + int.parse(digit)),
    );
  }
}

/// Text auf der Seite, sonst ein Symbolknopf mit diesem Namen.
Finder _finder(String text) =>
    find.text(text).evaluate().isEmpty &&
        _iconButton(text).evaluate().isNotEmpty
    ? _iconButton(text)
    : find.text(text);

Future<void> _tap(AppHarness app, String text) async {
  if (_finder(text).evaluate().isEmpty) {
    // Auf kleinen Bildschirmen baut die Liste Kacheln erst beim Scrollen.
    await app.tester.scrollUntilVisible(
      _finder(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await app.tester.ensureVisible(_finder(text).first);
  await app.tester.pump(const Duration(milliseconds: 300));
  await app.tester.tap(_finder(text).first);
}

void main() {
  testWidgets('Sperren mit der Fernbedienung, PIN festlegen und abfragen', (
    tester,
  ) async {
    final app = await _start(tester, isTv: true);
    await app.openSettings('KINDERSICHERUNG');
    await app.waitFor(find.text('Kategorien verwalten'));
    await _tap(app, 'Kategorien verwalten');
    await app.waitFor(find.text('Erwachsene'));
    expect(app.focusedText, 'Live-TV');

    for (var i = 0; i < 6 && !app.focusedText.contains('Erwachsene'); i++) {
      await app.press(_down);
    }
    expect(app.focusedText, contains('Erwachsene'));
    await app.press(_right);
    await app.press(_ok);
    await app.waitFor(find.text('Neue PIN festlegen'));

    // Das Ziffernfeld startet auf der 5.
    expect(app.focusedText, '5');
    for (final key in [_ok, _right, _ok, _up, _ok, _left, _ok]) {
      await app.press(key);
    }
    await app.waitFor(find.text('PIN wiederholen'));
    await _type(app, '1111');
    await app.waitFor(find.text('Die Eingaben sind nicht gleich.'));
    await _type(app, '5632');
    await app.waitFor(find.text('PIN wiederholen'));
    await _type(app, '5632');
    await app.waitFor(_iconButton('Erwachsene freigeben'));

    await app.press(_back);
    await app.waitFor(find.text('PIN ändern'));
    await _tap(app, 'Kategorien verwalten');
    await app.waitFor(find.text('PIN eingeben'));
    await app.press(_back);
    expect(find.text('Erwachsene'), findsNothing);

    // Auf den Sender kommt man erst mit der PIN.
    await app.press(_back);
    await app.press(_back);
    await app.waitForCatalog();
    await _tap(app, 'LIVE-TV');
    await app.waitFor(find.text('Stern News'));
    await _tap(app, 'Erwachsene');
    await app.waitFor(find.text('PIN eingeben'));
    await _type(app, '0000');
    await app.waitFor(find.text('Falsche PIN'));
    expect(find.text('Stern Nacht'), findsNothing);
    await _type(app, '5632');
    await app.waitFor(find.text('Stern Nacht'));

    // Nach dem Verlassen der App ist wieder gesperrt.
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await app.waitFor(find.text('Stern News'));
    expect(find.text('Stern Nacht'), findsNothing);
  });

  testWidgets('Nach fünf falschen PINs folgt eine Pause', (tester) async {
    final app = await _start(tester, prepare: _setPin);
    await app.openSettings('KINDERSICHERUNG');
    await app.waitFor(find.text('PIN ändern'));
    await _tap(app, 'PIN ändern');
    await app.waitFor(find.text('PIN eingeben'));
    for (var i = 0; i < 5; i++) {
      await _type(app, '9999');
      await app.waitFor(find.text('Falsche PIN'));
    }
    await _type(app, '1234');
    await app.waitFor(find.text('Zu viele Versuche. Warte 30 Sekunden.'));
  });

  testWidgets('Vergessene PIN mit dem Passwort neu festlegen', (tester) async {
    final app = await _start(tester, prepare: _setPin);
    await app.openSettings('KINDERSICHERUNG');
    await app.waitFor(find.text('PIN entfernen'));
    await _tap(app, 'PIN entfernen');
    await app.waitFor(find.text('PIN vergessen?'));
    await _tap(app, 'PIN vergessen?');
    await app.waitFor(find.text('PIN vergessen'));
    await tester.enterText(find.byType(EditableText), 'falsch');
    await _tap(app, 'Weiter');
    await app.waitFor(find.text('Das Passwort stimmt nicht.'));
    await tester.enterText(find.byType(EditableText), 'geheim');
    await _tap(app, 'Weiter');
    await app.waitFor(find.text('Neue PIN festlegen'));
    await _type(app, '7777');
    await app.waitFor(find.text('PIN wiederholen'));
    await _type(app, '7777');
    await app.waitFor(find.text('PIN entfernen?'));
    await _tap(app, 'Entfernen');
    await app.waitFor(find.text('PIN festlegen'));
  });

  testWidgets('Ausgeblendete Kategorien verschwinden sofort', (tester) async {
    final app = await _start(tester, size: const Size(390, 780));
    await app.openSettings('KINDERSICHERUNG');
    await app.waitFor(find.text('Kategorien verwalten'));
    await _tap(app, 'Kategorien verwalten');
    await app.waitFor(find.text('Erwachsene'));
    await tester.enterText(find.byType(EditableText), 'erw');
    await tester.pump();
    expect(find.text('Nachrichten'), findsNothing);
    await tester.tap(_iconButton('Alle ausblenden'));
    await app.waitFor(find.text('Ausgeblendet'));
    await app.press(_back);
    await app.press(_back);
    await app.press(_back);
    await _tap(app, 'LIVE-TV');
    await app.waitFor(find.text('Stern News'));
    await _tap(app, 'Nachrichten');
    await app.waitFor(find.text('Alle Sender'));
    expect(find.text('Erwachsene'), findsNothing);
  });

  testWidgets('Suche findet alles außer Gesperrtem', (tester) async {
    final app = await _start(
      tester,
      isTv: true,
      prepare: (app) async {
        await _setPin(app);
        await _lock(app, MediaKind.live, '2');
        await _lock(app, MediaKind.movie, '6');
      },
    );
    await app.press(_down);
    await app.press(_right);
    await app.press(_right);
    await _tap(app, 'Suche');
    await app.waitFor(find.text('Gib mindestens zwei Buchstaben ein.'));
    await app.press(_ok);
    tester.testTextInput.enterText('stern');
    await app.waitFor(find.text('Der Stern'));
    expect(find.text('Sternenzeit', skipOffstage: false), findsOneWidget);
    expect(find.text('Stern News'), findsOneWidget);
    expect(find.text('Stern Nacht'), findsNothing);
    expect(find.text('Stern der Nacht'), findsNothing);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(milliseconds: 400));
    expect(app.focusedText, anyOf('Stern Info', 'Stern News'));
    await app.press(_ok);
    // Erst wird die laufende Sendung nachgesehen.
    for (var i = 0; i < 100 && app.played.isEmpty; i++) {
      await app.waitFor(find.text('Stern News'));
    }
    // Gezappt wird durch die Treffer.
    expect(app.played.single.isLive, isTrue);
    expect(app.played.single.zap!(1), isNotNull);

    await tester.enterText(find.byType(EditableText), 'gibtesnicht');
    await app.waitFor(find.textContaining('Nichts gefunden'));
  });

  testWidgets('Weitersehen zeigt keine gesperrten Filme', (tester) async {
    final app = await _start(
      tester,
      prepare: (app) async {
        final data = UserDataRepository(app.db, 1);
        for (final (id, title) in [(1, 'Der Stern'), (2, 'Stern der Nacht')]) {
          await app.complete(
            data.saveProgress(
              WatchedItem.movie(itemId: id, title: title, extension: 'mkv'),
              position: const Duration(minutes: 20),
              duration: const Duration(hours: 1),
            ),
          );
        }
        await _setPin(app);
        await _lock(app, MediaKind.movie, '6');
      },
    );
    await _tap(app, 'Weitersehen');
    await app.waitFor(find.text('Der Stern'));
    expect(find.text('Stern der Nacht'), findsNothing);
  });

  testWidgets('Update beim Start: laden, wiederholen, installieren', (
    tester,
  ) async {
    final app = await _start(
      tester,
      isTv: true,
      prepare: (app) async {
        app.updates
          ..update = FakeUpdates.version('1.1.0')
          ..downloadErrors.add('Der Download wurde unterbrochen.');
      },
    );
    await tester.pump(const Duration(seconds: 5));
    await app.waitFor(find.text('Update auf 1.1.0'));
    expect(find.textContaining('Schneller zappen'), findsOneWidget);
    expect(app.focusedText, 'Jetzt aktualisieren');
    await tester.sendKeyEvent(_ok);
    await tester.pump();
    expect(find.text('Wird geladen … 42 %'), findsOneWidget);
    await app.waitFor(find.text('Der Download wurde unterbrochen.'));
    expect(app.focusedText, 'Jetzt aktualisieren');
    await app.press(_ok);
    expect(app.updates.installed, isNotNull);
    expect(app.hasQuit, isTrue);
  });

  testWidgets('Kiosk mit Hub: Update geht an den Hub, die App bleibt offen', (
    tester,
  ) async {
    final app = await _start(
      tester,
      isTv: true,
      prepare: (app) async {
        app.updates
          ..update = FakeUpdates.version('1.1.0')
          ..hub = true
          ..hubError =
              'Der Hub ist nicht erreichbar. Versuche es später noch einmal.';
      },
    );
    await tester.pump(const Duration(seconds: 5));
    await app.waitFor(find.text('Update auf 1.1.0'));
    await app.press(_ok);
    expect(app.updates.hubRequests, 1);
    expect(
      find.text(
        'Der Hub ist nicht erreichbar. Versuche es später noch einmal.',
      ),
      findsOneWidget,
    );
    expect(app.focusedText, 'Jetzt aktualisieren');

    app.updates.hubError = null;
    await app.press(_ok);
    expect(app.updates.hubRequests, 2);
    expect(
      find.text('Wird aktualisiert, die App startet gleich neu'),
      findsOneWidget,
    );
    // Der Hub schließt die App, sie lädt und beendet sich nicht selbst.
    expect(app.updates.installed, isNull);
    expect(app.hasQuit, isFalse);
    expect(find.text('Jetzt aktualisieren'), findsNothing);
  });

  testWidgets('Übersprungene Version erscheint nur auf Wunsch', (tester) async {
    final app = await _start(
      tester,
      prepare: (app) async => app.updates.update = FakeUpdates.version('1.1.0'),
    );
    await tester.pump(const Duration(seconds: 5));
    await app.waitFor(find.text('Überspringen'));
    await _tap(app, 'Überspringen');
    await tester.pump(const Duration(seconds: 1));

    await app.start();
    await tester.pumpWidget(const SizedBox());
    await app.start();
    await app.waitForCatalog();
    final checks = app.updates.checks;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(app.updates.checks, checks + 1);
    expect(find.text('Update auf 1.1.0'), findsNothing);

    await app.openSettings('INFO');
    await app.waitFor(find.text('Nach Updates suchen'));
    await _tap(app, 'Nach Updates suchen');
    await app.waitFor(find.text('Update auf 1.1.0'));
    expect(find.text('Überspringen'), findsNothing);
    await _tap(app, 'Später');
    app.updates.update = null;
    await tester.pump(const Duration(seconds: 1));
    await _tap(app, 'Nach Updates suchen');
    await app.waitFor(find.textContaining('auf dem neuesten Stand'));
    app.updates.checkError = 'GitHub ist gerade nicht erreichbar.';
    await _tap(app, 'Nach Updates suchen');
    await app.waitFor(find.text('GitHub ist gerade nicht erreichbar.'));
  });

  testWidgets('Über-Seite mit der verwendeten Software', (tester) async {
    final app = await _start(tester, isTv: true);
    await app.openSettings('INFO');
    await app.waitFor(find.text('Über ${AppInfo.name}'));
    await _tap(app, 'Über ${AppInfo.name}');
    await app.waitFor(find.text('Version 1.0.0'));
    expect(find.textContaining(AppInfo.copyright), findsOneWidget);
    expect(find.textContaining('MIT'), findsNothing);
    expect(app.focusedText, 'Verwendete Software');
    await app.press(_ok);
    await app.waitFor(find.byWidgetPredicate((w) => w is FocusCard));
    await app.press(_back);
    expect(app.focusedText, 'Verwendete Software');
  });
}
