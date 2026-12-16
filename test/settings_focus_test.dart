import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

void main() {
  testWidgets('Einstellungen: nach dem Zurückkommen bleibt die Stelle', (
    tester,
  ) async {
    final app = await AppHarness.create(
      tester,
      size: const Size(960, 360),
      isTv: true,
    );
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await app.openSettings('DOWNLOADS');
    await app.waitFor(find.text('Download-Ziel'));

    // Weit nach unten bis zum letzten Eintrag.
    for (var i = 0; i < 40 && !app.focusedText.startsWith('NAS öffnen'); i++) {
      await app.press(LogicalKeyboardKey.arrowDown);
    }
    expect(app.focusedText, startsWith('NAS öffnen'));
    final before = tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position
        .pixels;
    expect(before, greaterThan(0));

    await app.press(LogicalKeyboardKey.enter);
    await app.waitFor(find.text('Server hinzufügen'));
    await app.press(LogicalKeyboardKey.escape);
    await app.waitFor(find.text('Download-Ziel'));

    expect(app.focusedText, startsWith('NAS öffnen'));
    final after = tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position
        .pixels;
    expect(after, before);
  });

  testWidgets('Einstellungen: auch nach Klick bleibt die Stelle', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 420));
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await app.openSettings('DOWNLOADS');
    await app.waitFor(find.text('Download-Ziel'));

    await Scrollable.ensureVisible(
      tester.element(find.text('NAS öffnen')),
      alignment: 0.5,
    );
    await tester.pump(const Duration(milliseconds: 300));
    final before = tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position
        .pixels;
    expect(before, greaterThan(0));

    await tester.tap(find.text('NAS öffnen'));
    await app.waitFor(find.text('Server hinzufügen'));
    await app.press(LogicalKeyboardKey.escape);
    await app.waitFor(find.text('Download-Ziel'));

    final after = tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position
        .pixels;
    expect(after, before);
  });
}
