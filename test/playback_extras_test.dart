import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/features/dashboard/dashboard_screen.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/features/nas/nas_positions.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';

void main() {
  test('NAS-Videos merken die Stelle bis kurz vor dem Ende', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final positions = NasPositions(SettingsRepository(db));
    final record = positions.recorder('1:/a.mkv');
    const hour = Duration(hours: 1);

    record(const Duration(seconds: 5), hour);
    expect(await positions.of('1:/a.mkv'), Duration.zero);
    record(const Duration(minutes: 10), hour);
    expect(await positions.of('1:/a.mkv'), const Duration(minutes: 10));
    final partly = (await positions.all())['1:/a.mkv']!;
    expect(partly.percent, 17);
    expect(partly.watched, isFalse);
    record(const Duration(minutes: 59), hour);
    expect(await positions.of('1:/a.mkv'), Duration.zero);
    // Gesehen bleibt vermerkt, es startet aber wieder am Anfang.
    final done = (await positions.all())['1:/a.mkv']!;
    expect(done.watched, isTrue);
  });

  testWidgets('Erst das zweite Zurück beendet die App', (tester) async {
    final app = await AppHarness.create(tester, isTv: true);
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();

    await app.press(LogicalKeyboardKey.escape);
    expect(app.hasQuit, isFalse);
    expect(find.textContaining('Noch einmal Zurück'), findsOneWidget);
    await app.press(LogicalKeyboardKey.escape);
    expect(app.hasQuit, isTrue);
  });

  testWidgets('Linux: Beenden-Knopf mit Rückfrage', (tester) async {
    final app = await AppHarness.create(tester, size: const Size(800, 480));
    app.overrides.add(showCloseButtonProvider.overrideWithValue(true));
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();

    Finder close() => find.byWidgetPredicate(
      (w) => w is AppIconButton && w.label == 'App beenden',
    );
    await tester.tap(close());
    await app.waitFor(find.text('App beenden?'));
    // Abbrechen lässt die App offen.
    await tester.tap(find.text('Abbrechen'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(app.hasQuit, isFalse);

    await tester.tap(close());
    await app.waitFor(find.text('App beenden?'));
    await tester.tap(find.text('Beenden'));
    await tester.pump();
    expect(app.hasQuit, isTrue);
  });

  testWidgets('Ohne Linux gibt es den Knopf nicht', (tester) async {
    final app = await AppHarness.create(tester);
    // Der Test läuft auch auf Linux-Rechnern, deshalb ausdrücklich ausschalten.
    app.overrides.add(showCloseButtonProvider.overrideWithValue(false));
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    expect(
      find.byWidgetPredicate(
        (w) => w is AppIconButton && w.label == 'App beenden',
      ),
      findsNothing,
    );
  });
}
