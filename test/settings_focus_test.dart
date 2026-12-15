import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

void main() {
  testWidgets('Einstellungen: nach dem Zurückkommen bleibt die Stelle', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, isTv: true);
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == 'AppIconButton' &&
            (w as dynamic).label == 'Einstellungen',
      ),
    );
    await app.waitFor(find.text('KONTO'));

    // Weit nach unten bis zu „Downloads“.
    for (var i = 0; i < 40 && !app.focusedText.startsWith('Downloads'); i++) {
      await app.press(LogicalKeyboardKey.arrowDown);
    }
    expect(app.focusedText, startsWith('Downloads'));
    final before = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(before, greaterThan(100));

    await app.press(LogicalKeyboardKey.enter);
    await app.waitFor(find.text('Neue Downloads speichern auf:'));
    await app.press(LogicalKeyboardKey.escape);
    await app.waitFor(find.text('DOWNLOADS, AUFNAHMEN UND NAS'));

    expect(app.focusedText, startsWith('Downloads'));
    final after = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(after, before);
  });

  testWidgets('Einstellungen: auch nach Klick bleibt die Stelle', (
    tester,
  ) async {
    final app = await AppHarness.create(
      tester,
      size: const Size(1280, 720),
    );
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == 'AppIconButton' &&
            (w as dynamic).label == 'Einstellungen',
      ),
    );
    await app.waitFor(find.text('KONTO'));

    await Scrollable.ensureVisible(
      tester.element(find.text('NAS öffnen')),
      alignment: 0.5,
    );
    await tester.pump(const Duration(milliseconds: 300));
    final before = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(before, greaterThan(100));

    await tester.tap(find.text('NAS öffnen'));
    await app.waitFor(find.text('Server hinzufügen'));
    await app.press(LogicalKeyboardKey.escape);
    await app.waitFor(find.text('DOWNLOADS, AUFNAHMEN UND NAS'));

    final after = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(after, before);
  });
}
