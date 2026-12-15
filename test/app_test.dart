import 'package:denns_iptv/core/constants/app_info.dart';
import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

const _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft;
const _right = LogicalKeyboardKey.arrowRight;
const _ok = LogicalKeyboardKey.select;

// find.byTooltip kennt nur das alte Tooltip aus package:flutter.
Finder _iconButton(String label) =>
    find.byWidgetPredicate((w) => w is AppIconButton && w.label == label);

void main() {
  testWidgets('LICENSE ist in der App enthalten', (tester) async {
    final text = await rootBundle.loadString('LICENSE');
    expect(text, startsWith('MIT License'));
    expect(text, contains(AppInfo.copyright));
  });

  testWidgets('Anmelden auf dem Fernseher nur mit der Fernbedienung', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, isTv: true);
    await app.start();
    await app.waitFor(find.text('Server-URL'));

    Future<void> fill(String label, String text) async {
      expect(app.focusedText, contains(label));
      expect(tester.testTextInput.isVisible, isFalse, reason: label);
      await app.press(_ok);
      expect(tester.testTextInput.isVisible, isTrue, reason: label);
      tester.testTextInput.enterText(text);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump(const Duration(milliseconds: 400));
    }

    await fill('Profilname', 'Wohnzimmer');
    await fill('Server-URL', app.server.url);
    await fill('Benutzername', 'anna');
    expect(app.focusedText, contains('Passwort'));
    await app.press(_ok);
    tester.testTextInput.enterText('falsch');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await app.waitFor(find.text('Benutzername oder Passwort ist falsch.'));

    tester.testTextInput.enterText('geheim');
    await app.press(_down);
    expect(app.focusedText, 'Passwort zeigen');
    await app.press(_down);
    expect(app.focusedText, 'Anmelden');
    await app.press(_ok);
    await app.waitForCatalog();
    expect(app.focusedText, contains('LIVE-TV'));
    expect(find.text('Wohnzimmer'), findsOneWidget);
  });

  testWidgets('Formular verlangt gültige Angaben', (tester) async {
    final app = await AppHarness.create(tester);
    await app.start();
    await app.waitFor(find.text('Server-URL'));
    await tester.enterText(find.byType(TextFormField).at(1), 'ftp://x');
    await tester.ensureVisible(find.widgetWithText(GestureDetector, 'Anmelden'));
    await tester.tap(find.widgetWithText(GestureDetector, 'Anmelden'));
    await tester.pump();
    expect(find.text('Die Server-Adresse ist ungültig.'), findsOneWidget);
    expect(find.text('Bitte ausfüllen'), findsNWidgets(2));
    expect(app.server.requests, isEmpty);
  });

  testWidgets('Dashboard mit Pfeiltasten', (tester) async {
    final app = await AppHarness.create(tester, isTv: true);
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();

    expect(app.focusedText, contains('LIVE-TV'));
    await app.press(_right);
    expect(app.focusedText, contains('FILME'));
    await app.press(_right);
    expect(app.focusedText, contains('SERIEN'));
    await app.press(_down);
    expect(app.focusedText, 'Suche');
    await app.press(_left);
    expect(app.focusedText, 'Downloads');
    await app.press(_left);
    expect(app.focusedText, 'TV-Guide');
    await app.press(_left);
    expect(app.focusedText, contains('Anna'));
  });

  testWidgets('Langes Drücken auf OK öffnet nur einen Screen', (tester) async {
    final app = await AppHarness.create(tester, isTv: true);
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await app.press(_down);
    await app.press(_right);
    await app.press(_right);
    expect(app.focusedText, 'Downloads');

    await tester.sendKeyDownEvent(_ok);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyRepeatEvent(_ok);
    }
    await tester.sendKeyUpEvent(_ok);
    await tester.pump();
    // Nur ein Downloads-Screen, nicht mehrere übereinander.
    expect(find.text('Neue Downloads speichern auf:'), findsOneWidget);

    await app.press(LogicalKeyboardKey.escape);
    await app.waitForCatalog();
    expect(app.focusedText, 'Downloads');
  });

  testWidgets('Profilkarte unten links öffnet die Profilauswahl', (
    tester,
  ) async {
    final app = await AppHarness.create(tester);
    await app.addProfile('Anna');
    await app.addProfile('Bert');
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.textContaining('Gültig bis'));
    await app.waitFor(find.text('Wer schaut?'));
  });

  testWidgets('Profil wechseln, bearbeiten und löschen', (tester) async {
    final app = await AppHarness.create(tester);
    await app.addProfile('Anna');
    await app.addProfile('Bert');
    await app.start();
    await app.waitForCatalog();

    await tester.tap(_iconButton('Einstellungen'));
    await app.waitFor(find.text('Profil wechseln'));
    expect(find.textContaining('01.01.2100'), findsOneWidget);
    expect(find.textContaining('1 von 2'), findsOneWidget);
    await tester.tap(find.text('Profil wechseln'));
    await app.waitFor(find.text('Wer schaut?'));

    await tester.tap(_iconButton('Anna bearbeiten'));
    await app.waitFor(find.text('Profil bearbeiten'));
    await tester.enterText(find.byType(TextFormField).first, 'Zoe');
    await tester.ensureVisible(find.text('Speichern'));
    await tester.tap(find.text('Speichern'));
    await app.waitFor(_iconButton('Zoe löschen'));
    expect(app.passwords.values[1], 'geheim');

    await tester.tap(_iconButton('Zoe löschen'));
    await app.waitFor(find.text('„Zoe“ löschen?'));
    expect(app.focusedText, 'Abbrechen');
    await tester.tap(find.text('Löschen'));
    await app.waitFor(_iconButton('Bert löschen'));
    expect(find.text('Zoe'), findsNothing);

    await tester.tap(find.text('Bert'));
    await app.waitForCatalog();
  });

  testWidgets('Fehler beim Laden und erneuter Versuch', (tester) async {
    final app = await AppHarness.create(tester);
    await app.addProfile('Anna');
    final channels = app.server.responses['get_live_streams'];
    app.server.responses['get_live_streams'] = '<html>';
    await app.start();
    await app.waitFor(find.textContaining('kein gültiges Xtream-Format'));
    await app.waitForCatalog();

    app.server.responses['get_live_streams'] = channels;
    await tester.tap(_iconButton('Einstellungen'));
    const title = 'Senderliste & Mediathek aktualisieren';
    await app.waitFor(find.text(title));
    // Läuft noch das erste Laden, reagiert die Kachel nicht.
    await app.waitGone(find.textContaining('Lädt'));
    await tester.ensureVisible(find.text(title));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(title));
    await app.waitFor(find.textContaining('Lädt'));
    await app.waitGone(find.textContaining('Lädt'));
    await app.press(LogicalKeyboardKey.escape);
    await app.waitForCatalog();
  });

  testWidgets('Abgelaufenes Konto wird angezeigt', (tester) async {
    final app = await AppHarness.create(tester);
    app.server.responses[''] = {
      'user_info': {'auth': 1, 'status': 'Expired', 'exp_date': '1700000000'},
    };
    await app.addProfile('Anna');
    await app.start();
    await app.waitFor(find.text('Dein Zugang ist am 14.11.2023 abgelaufen.'));
  });

  for (final (name, size) in const [
    ('Handy hochkant', Size(360, 640)),
    ('Handy quer', Size(740, 360)),
    ('Fernseher', Size(960, 540)),
    ('Desktop', Size(1600, 900)),
  ]) {
    testWidgets('Alle Screens passen auf: $name', (tester) async {
      // Überlaufende Layouts lassen den Test von selbst fehlschlagen.
      final app = await AppHarness.create(tester, size: size);
      await app.start();
      await app.waitFor(find.text('Server-URL'));
      await app.addProfile('Ein ziemlich langer Profilname im Wohnzimmer');
      await app.waitForCatalog();
      await tester.tap(_iconButton('Einstellungen'));
      await app.waitFor(find.text('Profil wechseln'));
      await tester.ensureVisible(find.text('Profil wechseln'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Profil wechseln'));
      await app.waitFor(find.text('Wer schaut?'));
    });
  }
}
