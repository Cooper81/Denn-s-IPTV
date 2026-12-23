import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/data/nas/nas_server.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/data/repositories/user_data_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

void main() {
  testWidgets('Downloads-Seite: Reiter, Kategorien und Ziel', (tester) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    await app.addProfile('Anna');
    // Ein NAS ist schon eingerichtet.
    await app.complete(
      NasRepository(SettingsRepository(app.db), app.passwords).save(
        const NasServer(
          id: 0,
          name: 'Heim-NAS',
          host: 'nas.local',
          username: 'anna',
        ),
      ),
    );
    await app.start();
    await app.waitForCatalog();

    await tester.tap(find.text('Downloads'));
    await app.waitFor(find.text('Lokal'));
    for (final label in ['Lokal', 'NAS', 'Aufnahmen', 'Filme', 'Serien']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    // Das Ziel wird nur noch in den Einstellungen gewählt.
    expect(find.textContaining('speichern auf'), findsNothing);
    expect(find.text('Dieses Gerät'), findsNothing);
    expect(
      find.textContaining('Noch keine Downloads'),
      findsOneWidget,
      reason: 'Lokal, Filme',
    );

    // Reiter NAS zeigt, dass dort noch nichts liegt.
    await tester.tap(find.text('NAS').first);
    await app.waitFor(find.textContaining('Noch nichts auf dem NAS'));
    await tester.tap(find.text('Aufnahmen'));
    await app.waitFor(find.textContaining('Noch keine Aufnahmen'));
  });

  testWidgets('Aufnahmen erscheinen unter ihrem Speicherort', (tester) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    await app.addProfile('Anna');
    String entry(String title, {bool nas = false}) =>
        '{"id":"$title","streamId":1,"channelName":"Sender","title":"$title",'
        '"start":1700000000000,"stop":1700003600000,"fileName":"$title.ts",'
        '"state":"done","bytes":5000'
        '${nas ? ',"nasServerId":1,"nasPath":"/Server/$title.ts"' : ''}}';
    await app.complete(
      SettingsRepository(app.db).write(
        'recordings.1',
        '[${entry('Auf dem Gerät')},${entry('Auf dem NAS', nas: true)}]',
      ),
    );
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('Downloads'));
    await app.waitFor(find.text('Lokal'));
    await tester.tap(find.text('Aufnahmen'));
    await app.waitFor(find.textContaining('Auf dem Gerät'));
    expect(find.textContaining('Auf dem NAS'), findsNothing);

    await tester.tap(find.text('NAS').first);
    await app.waitFor(find.textContaining('Auf dem NAS'));
    expect(find.textContaining('Auf dem Gerät'), findsNothing);
  });

  testWidgets('Downloads erscheinen als Cover mit Titel und Größe', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    await app.addProfile('Anna');
    await app.complete(
      SettingsRepository(app.db).write(
        'downloads.1',
        '[{"kind":"movie","itemId":7,"title":"Der Film","extension":"mkv",'
            '"fileName":"Der Film [7].mkv","received":2097152,"total":2097152,'
            '"state":"done"},'
            '{"kind":"movie","itemId":8,"title":"Halb","extension":"mkv",'
            '"fileName":"Halb [8].mkv","received":50,"total":100,'
            '"state":"paused"}]',
      ),
    );
    await app.start();
    await app.waitForCatalog();

    await tester.tap(find.text('Downloads'));
    await app.waitFor(find.text('Der Film'));
    expect(find.text('2,0 MB'), findsOneWidget);
    expect(find.text('Halb'), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is AppIconButton && w.label == 'Der Film löschen',
      ),
      findsOneWidget,
    );

    // Auf dem Reiter Serien liegt nichts.
    await tester.tap(find.text('Serien').last);
    await app.waitFor(find.textContaining('Noch keine Downloads'));
    expect(find.text('Der Film'), findsNothing);
  });

  testWidgets('Serien liegen in einem Ordner, darin die Staffeln', (
    tester,
  ) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    await app.addProfile('Anna');
    String episode(int id, int season, int number) =>
        '{"kind":"episode","itemId":$id,"title":"Die Serie",'
        '"subtitle":"S$season F$number","extension":"mkv",'
        '"fileName":"$id.mkv","seriesId":3,"season":$season,'
        '"episode":$number,"received":10,"total":10,"state":"paused"}';
    await app.complete(
      SettingsRepository(app.db).write(
        'downloads.1',
        '[${episode(1, 2, 1)},${episode(2, 1, 2)},${episode(3, 1, 1)}]',
      ),
    );
    await app.start();
    await app.waitForCatalog();
    await tester.tap(find.text('Downloads'));
    await app.waitFor(find.text('Lokal'));
    await tester.tap(find.text('Serien').last);
    await app.waitFor(find.text('Die Serie'));
    // Ein Ordner statt dreier Kacheln.
    expect(find.text('Die Serie'), findsOneWidget);
    expect(find.text('0 von 3 Folgen'), findsOneWidget);

    await tester.tap(find.text('0 von 3 Folgen'));
    await app.waitFor(find.text('Staffel 2'));
    expect(find.text('Staffel 1'), findsOneWidget);
    expect(find.text('S1 F1'), findsOneWidget);
    expect(find.text('S1 F2'), findsOneWidget);
    expect(find.text('S2 F1'), findsNothing);
    await tester.tap(find.text('Staffel 2'));
    await app.waitFor(find.text('S2 F1'));
    expect(find.text('S1 F1'), findsNothing);
  });

  testWidgets('Downloads zeigen, was schon gesehen wurde', (tester) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    await app.addProfile('Anna');
    String movie(int id, String title) =>
        '{"kind":"movie","itemId":$id,"title":"$title","extension":"mkv",'
        '"fileName":"$id.mkv","received":1048576,"total":1048576,'
        '"state":"done"}';
    String episode(int id, int number) =>
        '{"kind":"episode","itemId":$id,"title":"Die Serie",'
        '"subtitle":"S1 F$number","extension":"mkv","fileName":"$id.mkv",'
        '"seriesId":3,"season":1,"episode":$number,"received":1048576,'
        '"total":1048576,"state":"done"}';
    await app.complete(
      SettingsRepository(app.db).write(
        'downloads.1',
        '[${movie(1, 'Halb gesehen')},${movie(2, 'Ganz gesehen')},'
            '${movie(3, 'Neu')},${episode(11, 1)},${episode(12, 2)},'
            '${episode(13, 3)},${episode(14, 4)}]',
      ),
    );
    final data = UserDataRepository(app.db, 1);
    for (final (id, title, minutes) in [
      (1, 'Halb gesehen', 20),
      (2, 'Ganz gesehen', 59),
    ]) {
      await app.complete(
        data.saveProgress(
          WatchedItem.movie(itemId: id, title: title, extension: 'mkv'),
          position: Duration(minutes: minutes),
          duration: const Duration(hours: 1),
        ),
      );
    }
    for (final id in [11, 12]) {
      await app.complete(
        data.saveProgress(
          WatchedItem.episode(
            itemId: id,
            seriesId: 3,
            season: 1,
            episode: id - 10,
            title: 'Die Serie',
            subtitle: 'S1 F${id - 10}',
            extension: 'mkv',
          ),
          position: const Duration(minutes: 58),
          duration: const Duration(hours: 1),
        ),
      );
    }
    await app.start();
    await app.waitForCatalog();

    await tester.tap(find.text('Downloads'));
    await app.waitFor(find.text('Halb gesehen'));
    // Ein Drittel der Stunde, ein Haken für das Gesehene, nichts bei Neuem.
    await app.waitFor(find.text('33 %'));
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

    // Von vier Folgen sind zwei gesehen.
    await tester.tap(find.text('Serien').last);
    await app.waitFor(find.text('Die Serie'));
    await app.waitFor(find.text('50 %'));
  });
}
