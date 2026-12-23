import 'dart:io';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/repositories/user_data_repository.dart';
import 'package:denns_iptv/features/nas/watch_lan.dart';
import 'package:denns_iptv/features/nas/watch_sync.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase dbA;
  late AppDatabase dbB;
  setUp(() {
    dbA = AppDatabase(NativeDatabase.memory());
    dbB = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await dbA.close();
    await dbB.close();
  });

  Future<UserDataRepository> device(AppDatabase db, int profileId) async {
    await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: Value(profileId),
            name: 'Anna',
            serverUrl: 'http://anbieter.example',
            username: 'anna',
            status: 'Active',
            isTrial: false,
            activeConnections: 0,
            maxConnections: 1,
          ),
        );
    return UserDataRepository(db, profileId);
  }

  final key = WatchHistorySync.fileName('Anna', account: 'x|anna');
  const hour = Duration(hours: 1);
  final loopback = [InternetAddress.loopbackIPv4];

  WatchLan lan(
    UserDataRepository data, {
    String secret = 'geheim',
    String? as,
    int port = 47990,
  }) => WatchLan(
    () async => WatchLanContext(key: as ?? key, secret: secret, data: data),
    port: port,
  );

  Future<void> watch(UserDataRepository data, int id, int minutes) =>
      data.saveProgress(
        WatchedItem.movie(itemId: id, title: 'Film $id', extension: 'mkv'),
        position: Duration(minutes: minutes),
        duration: hour,
      );

  test('Zwei Geräte gleichen den Verlauf direkt im WLAN ab', () async {
    final a = await device(dbA, 1);
    final b = await device(dbB, 4);
    await watch(a, 1, 20);
    await watch(b, 2, 30);
    final listening = lan(a);
    await listening.start();
    addTearDown(listening.stop);

    final asking = lan(b);
    expect(
      await asking.sync(
        targets: loopback,
        wait: const Duration(milliseconds: 400),
      ),
      isTrue,
    );
    // Beide kennen jetzt beide Filme.
    expect((await b.progressOf(MediaKind.movie, 1))!.positionMs, 20 * 60000);
    expect((await a.progressOf(MediaKind.movie, 2))!.positionMs, 30 * 60000);
  });

  test('Ohne das Passwort des Kontos antwortet niemand', () async {
    final a = await device(dbA, 1);
    final b = await device(dbB, 4);
    await watch(a, 1, 20);
    final listening = lan(a);
    await listening.start();
    addTearDown(listening.stop);

    final stranger = lan(b, secret: 'falsch');
    expect(
      await stranger.sync(
        targets: loopback,
        wait: const Duration(milliseconds: 400),
      ),
      isFalse,
    );
    expect(await b.progressOf(MediaKind.movie, 1), isNull);
    // Auch ein anderes Profil bekommt nichts.
    final other = lan(
      b,
      as: WatchHistorySync.fileName('Ben', account: 'x|anna'),
    );
    expect(
      await other.sync(
        targets: loopback,
        wait: const Duration(milliseconds: 400),
      ),
      isFalse,
    );
    expect(await b.progressOf(MediaKind.movie, 1), isNull);
  });

  test('Ohne ein anderes Gerät passiert nichts', () async {
    final b = await device(dbB, 4);
    await watch(b, 2, 30);
    expect(
      await lan(
        b,
        port: 47991,
      ).sync(targets: loopback, wait: const Duration(milliseconds: 200)),
      isFalse,
    );
    expect(await b.progressOf(MediaKind.movie, 2), isNotNull);
  });
}
