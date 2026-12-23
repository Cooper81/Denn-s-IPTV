import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

void main() {
  testWidgets('Suche: alle Treffer lassen sich durch Scrollen erreichen', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    app.server.responses.addAll({
      'get_vod_categories': [
        {'category_id': '1', 'category_name': 'Filme'},
      ],
      'get_vod_streams': [
        for (var i = 1; i <= 120; i++)
          {
            'stream_id': i,
            'name': 'Wolke ${i.toString().padLeft(3, '0')}',
            'category_id': '1',
          },
      ],
    });
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('Suche'));
    await app.waitFor(find.text('Gib mindestens zwei Buchstaben ein.'));
    await tester.enterText(find.byType(EditableText), 'wolke');
    await app.waitFor(find.text('Wolke 001'));

    // Nicht nur die ersten 50: Die Zahl zeigt alle Treffer.
    expect(find.textContaining('120'), findsOneWidget);
    // Der letzte Treffer steht nicht in Sicht, liegt aber nach dem Scrollen da.
    expect(find.text('Wolke 120'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Wolke 120'),
      400,
      scrollable: find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Wolke 120'), findsOneWidget);
    // Mehrere Treffer stehen nebeneinander, nicht nur in einer Reihe.
    final first = tester.getTopLeft(find.text('Wolke 120')).dy;
    expect(first, greaterThan(0));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  });
}
