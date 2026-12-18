import 'dart:io';

import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/data/recording/recording_manager.dart';
import 'package:denns_iptv/features/recordings/recording_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

void main() {
  testWidgets('Sendung im Programm vormerken und wieder entfernen', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    final programs = [
      AppHarness.program('Läuft', -3, 1),
      AppHarness.program('Danach', 1, 4),
    ];
    app.server.responses.addAll({
      'get_live_categories': [
        {'category_id': '1', 'category_name': 'Nachrichten'},
      ],
      'get_live_streams': [
        {
          'stream_id': 1,
          'name': 'Sender 1',
          'category_id': '1',
          'epg_channel_id': 'e1',
        },
      ],
      'get_simple_data_table': {'epg_listings': programs},
      'get_short_epg': {'epg_listings': programs},
    });
    // Ohne eigenen Ordner gäbe es die Aufnahme im Test nirgends zu speichern.
    final folder = Directory.systemTemp.createTempSync('denns_rec_ui');
    addTearDown(() => folder.deleteSync(recursive: true));
    app.overrides.add(
      recordingDirectoryProvider.overrideWithValue(() async => folder),
    );
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('LIVE-TV'));
    await app.waitFor(find.text('Sender 1'));
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is AppIconButton && w.label == 'Programm von Sender 1',
      ),
    );
    await app.waitFor(find.text('Über Danach'));

    final manager = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    ).read(recordingManagerProvider)!;

    await tester.tap(find.text('Danach').last);
    await app.waitFor(find.text('Aufnahme vormerken'));
    await tester.tap(find.text('Aufnahme vormerken'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final planned = manager.entries.value.single;
    expect(planned.title, 'Danach');
    expect(planned.channelName, 'Sender 1');
    expect(planned.state, RecordingState.scheduled);

    // Ein zweites Öffnen bietet das Entfernen an.
    await tester.ensureVisible(find.text('Danach').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Danach').last);
    await app.waitFor(find.text('Aufnahme entfernen'));
    await tester.tap(find.text('Aufnahme entfernen'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(manager.entries.value, isEmpty);

    // Die laufende Sendung lässt sich sofort aufnehmen.
    await tester.tap(find.text('Läuft').last);
    await app.waitFor(find.text('Jetzt aufnehmen'));
    await tester.tap(find.text('Jetzt aufnehmen'));
    await app.waitFor(find.text('30 Minuten'));
    await tester.tap(find.text('30 Minuten'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(manager.entries.value, hasLength(1));

    // Solange sie läuft, beendet derselbe Knopf die Aufnahme.
    await tester.tap(find.text('Läuft').last);
    await app.waitFor(find.text('Aufnahme beenden'));
    expect(find.text('Jetzt aufnehmen'), findsNothing);
    await tester.tap(find.text('Aufnahme beenden'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(seconds: 1));
    }
    expect(
      manager.entries.value.where(
        (e) =>
            e.state == RecordingState.recording ||
            e.state == RecordingState.scheduled,
      ),
      isEmpty,
    );

    // Danach fragt er wieder nach der Länge.
    await tester.ensureVisible(find.text('Läuft').last);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Läuft').last);
    await app.waitFor(find.text('Jetzt aufnehmen'));
    await tester.tap(find.text('Jetzt aufnehmen'));
    await app.waitFor(find.text('30 Minuten'));
  });
}
