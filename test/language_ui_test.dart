import 'package:denns_iptv/core/l10n/l10n.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';

void main() {
  tearDown(() {
    appLanguage = 'de';
    appUse24h = true;
  });

  testWidgets('Sprache schon beim ersten Anmelden wählen', (tester) async {
    final app = await AppHarness.create(tester);
    await app.start();
    await app.waitFor(find.text('Server-URL'));
    await tester.ensureVisible(find.text('English'));
    await tester.tap(find.text('English'));
    await app.waitFor(find.text('User name'));
    expect(find.text('Sign in'), findsWidgets);
    expect(find.text('Benutzername'), findsNothing);
  });

  testWidgets('Sprache in den Einstellungen wechselt die ganze App', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    expect(find.text('1.234 Sender'), findsOneWidget);
    await app.openSettings('ALLGEMEIN');
    await tester.tap(find.text('Sprache'));
    await app.waitFor(find.text('English'));
    await tester.tap(find.text('English').last);
    await app.waitFor(find.text('Language'));
    expect(find.text('General'), findsOneWidget);

    await tester.tap(find.text('Time'));
    await app.waitFor(find.text('12-hour clock (AM/PM)'));
    await tester.tap(find.text('12-hour clock (AM/PM)').last);
    await app.waitFor(find.text('12-hour clock (AM/PM)'));
    expect(appUse24h, isFalse);

    // Zurück über die Kacheln bis zur Startseite.
    await app.press(LogicalKeyboardKey.escape);
    await app.waitFor(find.text('PARENTAL CONTROL'));
    await app.press(LogicalKeyboardKey.escape);
    await app.waitFor(find.text('MOVIES'));
    expect(find.text('1,234 channels'), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'^\d{1,2}:\d\d [AP]M$')),
      findsOneWidget,
    );
  });
}
