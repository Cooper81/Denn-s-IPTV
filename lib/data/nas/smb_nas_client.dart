import 'dart:typed_data';

import 'package:smb_connect/smb_connect.dart';

import 'nas_client.dart';

/// Echter Zugriff auf ein NAS über SMB.
class SmbNasClient implements NasClient {
  SmbNasClient._(this._connect);

  final SmbConnect _connect;

  static Future<SmbNasClient> open({
    required String host,
    required String username,
    required String password,
  }) async => SmbNasClient._(
    await SmbConnect.connectAuth(
      host: host,
      domain: '',
      username: username.isEmpty ? 'guest' : username,
      password: password,
    ),
  );

  static String _clean(String path) =>
      path.endsWith('/') && path.length > 1
      ? path.substring(0, path.length - 1)
      : path;

  @override
  Future<List<NasEntry>> list(String path) async {
    final folder = _clean(path);
    final files = folder == '/'
        ? await _connect.listShares()
        : await _connect.listFiles(await _connect.file('$folder/'));
    final entries = [
      for (final file in files)
        if (file.name != '.' && file.name != '..' && !file.name.startsWith('.'))
          NasEntry(
            name: file.name,
            path: folder == '/' ? '/${file.name}' : '$folder/${file.name}',
            // Freigaben gelten als Ordner.
            isDirectory: folder == '/' || file.isDirectory(),
            size: file.size,
          ),
    ];
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  @override
  Future<int> sizeOf(String path) async => (await _connect.file(path)).size;

  @override
  Stream<Uint8List> read(String path, int start, int end) async* {
    final file = await _connect.file(path);
    yield* await _connect.openRead(file, start, end);
  }

  @override
  Future<void> close() => _connect.close();
}
