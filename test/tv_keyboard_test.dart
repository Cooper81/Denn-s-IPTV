import 'package:denns_iptv/core/widgets/app_text_field.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

void main() {
  Future<AppHarness> openSearch(WidgetTester tester) async {
    final app = await AppHarness.create(tester, isTv: true);
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('Suche'));
    await app.waitFor(find.byType(AppTextField));
    // OK öffnet die Tastatur.
    await app.press(LogicalKeyboardKey.select);
    await tester.enterText(find.byType(EditableText), 'gibtesnicht');
    await app.waitFor(find.textContaining('Nichts gefunden'));
    expect(tester.testTextInput.isVisible, isTrue);
    return app;
  }

  testWidgets('Suchen ohne Treffer schließt die Tastatur', (tester) async {
    await openSearch(tester);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byType(AppTextField), findsOneWidget);
  });

  testWidgets('Zurück beendet erst das Tippen, dann die Suche', (tester) async {
    final app = await openSearch(tester);
    await app.press(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byType(AppTextField), findsOneWidget);
    await app.press(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(AppTextField), findsNothing);
  });
}
