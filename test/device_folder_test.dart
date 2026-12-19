import 'dart:async';
import 'dart:io';

import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/download/download_manager.dart';
import 'package:denns_iptv/data/nas/device_folder.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stellt den Android-Teil nach: ein Ordner im Arbeitsspeicher.
class _Folder {
  final files = <String, List<int>>{};
  final folders = <String>{};
  final _open = <int, String>{};

  Future<Object?> call(MethodCall call) async {
    final args = (call.arguments as Map?)?.cast<String, Object?>() ?? {};
    final path = args['path'] as String? ?? '';
    switch (call.method) {
      case 'pick':
        return 'content://tree/x';
      case 'mkdirs':
        var parent = '';
        for (final part in path.split('/').where((p) => p.isNotEmpty)) {
          folders.add(parent = '$parent/$part');
        }
      case 'size':
        return files[path]?.length;
      case 'open':
        if (args['truncate']! as bool || files[path] == null) files[path] = [];
        _open[_open.length + 1] = path;
        return _open.length;
      case 'write':
        final file = files[_open[args['handle']]]!;
        final offset = args['offset']! as int;
        final data = args['data']! as Uint8List;
        if (file.length < offset + data.length) {
          file.addAll(List.filled(offset + data.length - file.length, 0));
        }
        file.setRange(offset, offset + data.length, data);
      case 'read':
        final offset = args['offset']! as int;
        return Uint8List.fromList(
          files[path]!.skip(offset).take(args['length']! as int).toList(),
        );
      case 'rename':
        files[args['to']! as String] = files.remove(path)!;
      case 'delete':
        files.remove(path);
      case 'list':
        final names = <String, bool>{};
        for (final entry in [...files.keys, ...folders]) {
          if (!entry.startsWith('$path/')) continue;
          final rest = entry.substring(path.length + 1);
          final slash = rest.indexOf('/');
          final name = slash < 0 ? rest : rest.substring(0, slash);
          names[name] = slash >= 0 || folders.contains('$path/$name');
        }
        return [
          for (final MapEntry(:key, :value) in names.entries)
            {'name': key, 'dir': value, 'size': 0},
        ];
      case 'deleteEmpty':
        final used = [...files.keys, ...folders];
        if (!used.any((e) => e.startsWith('$path/'))) folders.remove(path);
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('denns/saf');

  test('Download in den gewählten Ordner, lesen und löschen', () async {
    HttpOverrides.global = null;
    final folder = _Folder();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, folder.call);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final folders = DeviceFolders(SettingsRepository(db));
    final id = await folders.add((await DeviceFolders.pick())!);
    expect(id, -1);
    expect(await folders.add('content://tree/x'), -1, reason: 'schon bekannt');
    expect(await folders.add('content://tree/y'), -2);
    expect(await folders.treeOf(-1), 'content://tree/x');

    final bytes = List<int>.generate(3 << 20, (i) => i % 251);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(
      server.forEach((request) async {
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      }),
    );
    final manager = DownloadManager(
      settings: SettingsRepository(db),
      profileId: 1,
      directory: () async => Directory.systemTemp,
      resolveUri: (_) => Uri.parse('http://127.0.0.1:${server.port}/f.mkv'),
      nasTarget: () async => NasDownloadTarget(
        serverId: id,
        movieFolder: '/Filme',
        seriesFolder: '/Serien',
      ),
      nasClient: (_) async => DeviceFolderClient('content://tree/x'),
      // Auch mit mehreren eingestellt: auf dem Gerät reicht eine.
      connections: () async => 4,
    );
    addTearDown(manager.dispose);
    await manager.enqueue(
      DownloadManager.newEntry(
        kind: MediaKind.movie,
        itemId: 7,
        title: 'Der Film',
        extension: 'mkv',
      ),
    );
    for (var i = 0; i < 200; i++) {
      if (manager.find(MediaKind.movie, 7)!.isDone) break;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    final done = manager.find(MediaKind.movie, 7)!;
    expect(done.isDone, isTrue);
    expect(done.isOnServer, isFalse, reason: 'liegt auf dem Gerät');
    const path = '/Filme/Der Film/Der Film [7].mkv';
    expect(folder.files[path], bytes);

    // Die Wiedergabe liest stückweise zurück.
    final client = DeviceFolderClient('content://tree/x');
    final read = await client
        .read(path, 100, 2 << 20)
        .expand((c) => c)
        .toList();
    expect(read, bytes.sublist(100, 2 << 20));

    await manager.remove('movie:7');
    expect(folder.files, isEmpty);
    expect(folder.folders, isNot(contains('/Filme/Der Film')));
  });
}
