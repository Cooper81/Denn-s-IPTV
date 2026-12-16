import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';
import 'fake_player.dart';

void main() {
  testWidgets('Multiview: Bilder füllen, Ton wechseln, Layout ändern', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    app.server.responses.addAll({
      'get_live_categories': [
        {'category_id': '1', 'category_name': 'Nachrichten'},
      ],
      'get_live_streams': [
        for (var i = 1; i <= 4; i++)
          {'stream_id': i, 'name': 'Sender $i', 'category_id': '1'},
      ],
    });
    final engines = <FakeEngine>[];
    app.engines = (_) {
      final engine = FakeEngine();
      engines.add(engine);
      return engine;
    };
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('LIVE-TV'));
    await app.waitFor(find.text('Sender 1'));

    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is AppIconButton && w.label == 'Multiview',
      ),
    );
    await app.waitFor(find.text('Multiview'));
    // Das gewählte Bild läuft schon und hat den Ton.
    expect(engines, hasLength(1));
    expect(engines[0].opened.single.path, '/live/anna/geheim/1.ts');
    expect(engines[0].calls, contains('volume 100'));
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);

    // Ein leeres Bild bekommt einen Sender aus der Liste, stumm.
    await tester.tap(find.text('Sender wählen').first);
    await app.waitFor(find.text('Sender 3'));
    await tester.tap(find.text('Sender 3'));
    await app.waitFor(find.byIcon(Icons.volume_off_rounded));
    expect(engines, hasLength(2));
    expect(engines[1].opened.single.path, '/live/anna/geheim/3.ts');
    expect(engines[1].calls, contains('volume 0'));

    // Ton wechselt zum zweiten Bild.
    await tester.tap(find.textContaining('Sender 3').last);
    await app.waitFor(find.text('Ton von diesem Bild'));
    await tester.tap(find.text('Ton von diesem Bild'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(engines[1].calls.last, 'volume 100');
    expect(engines[0].calls.last, 'volume 0');

    // Auf großen Bildschirmen gibt es vier Bilder. Zurück auf zwei beendet
    // die überzähligen Verbindungen.
    expect(find.text('Sender wählen'), findsNWidgets(2));
    await tester.tap(find.text('Sender wählen').first);
    await app.waitFor(find.text('Sender 4'));
    await tester.tap(find.text('Sender 4'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(engines, hasLength(3));
    await tester.tap(find.text('2 Bilder'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(engines[2].disposed, isTrue);
    expect(engines[0].disposed, isFalse);
    expect(find.text('Sender wählen'), findsNothing);

    // Zurück beendet alle Verbindungen.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(engines.every((e) => e.disposed), isTrue);
  });
}
