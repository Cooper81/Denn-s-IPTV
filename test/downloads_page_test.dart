import 'package:denns_iptv/data/nas/nas_server.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

void main() {
  testWidgets('Downloads-Seite: Reiter, Kategorien und Ziel', (tester) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    await app.addProfile('Anna');
    // Ein NAS ist schon eingerichtet.
    await app.complete(
      NasRepository(
        SettingsRepository(app.db),
        app.passwords,
      ).save(const NasServer(
          id: 0,
          name: 'Heim-NAS',
          host: 'nas.local',
          username: 'anna',
        )),
    );
    await app.start();
    await app.waitForCatalog();

    await tester.tap(find.text('Downloads'));
    await app.waitFor(find.text('Neue Downloads speichern auf:'));
    for (final label in ['Lokal', 'NAS', 'Aufnahmen', 'Filme', 'Serien']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('Dieses Gerät'), findsOneWidget);
    expect(find.text('Heim-NAS'), findsOneWidget);
    expect(
      find.textContaining('Noch keine Downloads'),
      findsOneWidget,
      reason: 'Lokal, Filme',
    );

    // Reiter NAS zeigt, dass dort noch nichts liegt.
    await tester.tap(find.text('NAS').first);
    await app.waitFor(find.textContaining('Noch nichts auf dem NAS'));
    await tester.tap(find.text('Aufnahmen'));
    await app.waitFor(
      find.text('Aufnahmen werden auf dem Gerät gespeichert.'),
    );
  });
}
