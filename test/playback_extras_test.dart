import 'package:denns_iptv/data/database/app_database.dart';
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
    record(const Duration(minutes: 59), hour);
    expect(await positions.of('1:/a.mkv'), Duration.zero);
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
}
