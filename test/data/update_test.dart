import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:denns_iptv/data/update/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stellt GitHub auf dem eigenen Rechner nach.
void main() {
  late HttpServer server;
  late Directory cache;
  late String base;
  var status = 200;
  Object release = const <String, Object>{};
  final payload = utf8.encode('neue App');
  var sums = '';
  var hubStatus = 202;
  final hubCalls = <HttpRequest>[];
  final hubBodies = <List<int>>[];

  Map<String, Object> asset(String name, {String? url}) => {
    'name': name,
    'size': payload.length,
    'browser_download_url': url ?? '$base/dl/v1.2.0/$name',
  };

  Map<String, Object> releaseOf(String tag, List<String> files) => {
    'tag_name': tag,
    'body':
        "## What's Changed\n* Neue **Suche** by @cooper in https://x/pull/1\n"
        '\n**Full Changelog**: https://x',
    'assets': files.map(asset).toList(),
  };

  UpdateService service({
    UpdateTarget target = UpdateTarget.androidTv,
    String current = '1.0.0',
    Map<String, String> environment = const {},
  }) => UpdateService(
    target: target,
    releaseApi: '$base/latest',
    downloadBase: '$base/dl/',
    currentVersion: () async => current,
    cacheDirectory: () async => cache,
    environment: environment,
  );

  const apk = 'denns-iptv-1.2.0-android-armeabi-v7a.apk';
  const files = [
    'denns-iptv-1.2.0-android-arm64-v8a.apk',
    apk,
    'denns-iptv-1.2.0-windows-x64-setup.exe',
    'denns-iptv-1.2.0-linux-x86_64.AppImage',
    'denns-iptv-1.2.0-linux-arm64.AppImage',
    'SHA256SUMS.txt',
  ];

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    cache = await Directory.systemTemp.createTemp('denns_update_test');
    status = 200;
    hubStatus = 202;
    hubCalls.clear();
    hubBodies.clear();
    release = releaseOf('v1.2.0', files);
    sums = '${sha256.convert(payload)}  $apk\n';
    server.listen((request) async {
      final response = request.response;
      if (request.uri.path == '/hub/api/apps/iptv/update') {
        hubCalls.add(request);
        hubBodies.add(await request.fold<List<int>>([], (a, b) => a + b));
        response.statusCode = hubStatus;
      } else if (request.uri.path == '/latest') {
        response
          ..statusCode = status
          ..write(release is String ? release : jsonEncode(release));
      } else if (request.uri.path.endsWith('SHA256SUMS.txt')) {
        response.write(sums);
      } else {
        response.add(payload);
      }
      await response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await cache.delete(recursive: true);
  });

  test('wählt die Datei für das Gerät', () async {
    for (final (target, file) in [
      (UpdateTarget.androidTv, files[1]),
      (UpdateTarget.androidPhone, files[0]),
      (UpdateTarget.windowsSetup, files[2]),
      (UpdateTarget.linuxAppImage, files[3]),
      (UpdateTarget.linuxAppImageArm64, files[4]),
    ]) {
      final updates = service(target: target);
      final update = (await updates.check())!;
      expect(update.fileName, file);
      expect('${update.version}', '1.2.0');
      expect(update.notes, '• Neue Suche');
      expect(updates.canInstall(update), isTrue);
    }
    final manual = service(target: UpdateTarget.manual);
    expect(manual.canInstall((await manual.check())!), isFalse);
  });

  test('Kiosk mit Hub: Update per POST ohne Inhalt und ohne Token', () async {
    final updates = service(
      target: UpdateTarget.manual,
      environment: {'DENNS_KIOSK': '1', 'DENNS_HUB_URL': '$base/hub/'},
    );
    final update = (await updates.check())!;
    expect(updates.usesHub, isTrue);
    expect(updates.canInstall(update), isTrue);
    await updates.requestHubUpdate();
    expect(hubCalls, hasLength(1));
    final call = hubCalls.single;
    expect(call.method, 'POST');
    expect(hubBodies.single, isEmpty);
    expect(call.headers.value('authorization'), isNull);
    expect(call.headers.value('cookie'), isNull);
  });

  test('Hub: Fehlerantwort und unerreichbarer Hub', () async {
    final environment = {'DENNS_KIOSK': '1', 'DENNS_HUB_URL': '$base/hub'};
    hubStatus = 500;
    await expectLater(
      service(environment: environment).requestHubUpdate(),
      throwsA(isA<UpdateException>()),
    );
    final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close();
    await expectLater(
      service(
        environment: {
          'DENNS_KIOSK': '1',
          'DENNS_HUB_URL': 'http://127.0.0.1:$port',
        },
      ).requestHubUpdate(),
      throwsA(isA<UpdateException>()),
    );
  });

  test('Ohne Kiosk, ohne Adresse oder mit falscher Adresse kein Hub', () async {
    for (final environment in <Map<String, String>>[
      {'DENNS_HUB_URL': '$base/hub'},
      {'DENNS_KIOSK': '0', 'DENNS_HUB_URL': '$base/hub'},
      {'DENNS_KIOSK': '1'},
      {'DENNS_KIOSK': '1', 'DENNS_HUB_URL': ''},
      {'DENNS_KIOSK': '1', 'DENNS_HUB_URL': 'ftp://127.0.0.1/hub'},
      {'DENNS_KIOSK': '1', 'DENNS_HUB_URL': 'nicht-gueltig'},
    ]) {
      final updates = service(
        target: UpdateTarget.manual,
        environment: environment,
      );
      expect(updates.usesHub, isFalse, reason: '$environment');
      expect(updates.canInstall((await updates.check())!), isFalse);
      await expectLater(
        updates.requestHubUpdate(),
        throwsA(isA<UpdateException>()),
      );
    }
    expect(hubCalls, isEmpty);
  });

  test('meldet nur neuere Versionen', () async {
    expect(await service(current: '1.2.0').check(), isNull);
    expect(await service(current: '1.10.0').check(), isNull);
    expect(await service(current: '1.1.9').check(), isNotNull);
    release = releaseOf('test', files);
    expect(await service().check(), isNull);
  });

  test('kein Release, Serverfehler und unlesbare Antwort', () async {
    status = 404;
    expect(await service().check(), isNull);
    status = 500;
    await expectLater(service().check(), throwsA(isA<UpdateException>()));
    status = 200;
    release = '<html>';
    await expectLater(service().check(), throwsA(isA<UpdateException>()));
  });

  test('installiert nichts von fremden Adressen', () async {
    release = {
      'tag_name': 'v1.2.0',
      'assets': [
        asset(apk, url: 'http://boese.example/dl/$apk'),
        asset('SHA256SUMS.txt'),
      ],
    };
    final updates = service();
    expect(updates.canInstall((await updates.check())!), isFalse);

    release = {
      'tag_name': 'v1.2.0',
      'assets': [
        asset(apk, url: '$base/dl/../fremd/$apk'),
        asset('SHA256SUMS.txt'),
      ],
    };
    expect(updates.canInstall((await updates.check())!), isFalse);
  });

  test('lädt, prüft und räumt alte Dateien weg', () async {
    final old = File('${cache.path}/updates/alt.apk');
    await old.create(recursive: true);
    final updates = service();
    final progress = <double>[];
    final file = await updates.download(
      (await updates.check())!,
      onProgress: progress.add,
    );
    expect(await file.readAsBytes(), payload);
    expect(progress.last, 1);
    expect(old.existsSync(), isFalse);
  });

  test('verwirft falsche und fehlende Prüfsummen', () async {
    final updates = service();
    final update = (await updates.check())!;
    sums = '${'0' * 64}  $apk\n';
    await expectLater(
      updates.download(update, onProgress: (_) {}),
      throwsA(
        isA<UpdateException>().having(
          (e) => e.message,
          'message',
          contains('beschädigt'),
        ),
      ),
    );
    expect(File('${cache.path}/updates/$apk').existsSync(), isFalse);

    sums = '${sha256.convert(payload)}  andere.apk\n';
    await expectLater(
      updates.download(update, onProgress: (_) {}),
      throwsA(isA<UpdateException>()),
    );
  });
}
