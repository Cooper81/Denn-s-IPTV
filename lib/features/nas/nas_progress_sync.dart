// Gleicht den Fortschritt eigener Videos über eine Datei auf dem NAS ab. So
// sehen alle Geräte, die mit demselben Profilnamen zum NAS verbunden sind,
// was schon gesehen wurde.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../data/nas/nas_client.dart';
import 'nas_positions.dart';

class NasProgressSync {
  NasProgressSync(this._positions);

  final NasPositions _positions;

  static const _limit = 2000;
  static final _running = <String, Future<bool>>{};

  /// Die Datei im Videoordner: Sie ist weder Video noch Ordner und taucht
  /// deshalb in der Liste nicht auf.
  static String fileName(String profile) {
    final safe = profile
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9äöüß]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return '.denns-iptv-fortschritt-${safe.isEmpty ? 'profil' : safe}.json';
  }

  /// Liest die Datei von [root], übernimmt was dort neuer ist und schreibt
  /// zurück, was hier neuer ist. `true`, wenn sich hier etwas geändert hat.
  /// Ohne NAS oder ohne Schreibrecht bleibt alles beim Alten.
  Future<bool> sync(
    NasClient client, {
    required int serverId,
    required String root,
    required String profile,
  }) {
    final base = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
    final path = '$base/${fileName(profile)}';
    final key = '$serverId:$path';
    // Gleichzeitige Aufrufe teilen sich einen Durchlauf.
    return _running[key] ??= _run(client, serverId, base, path).whenComplete(
      () {
        // Kein Rückgabewert: Sonst wartete whenComplete auf sich selbst.
        _running.remove(key);
      },
    );
  }

  Future<bool> _run(
    NasClient client,
    int serverId,
    String base,
    String path,
  ) async {
    final Map<String, NasProgress> remote;
    try {
      remote = await _read(client, path);
    } on Object {
      return false;
    }
    final local = await _positions.forServer(
      serverId,
      under: base.isEmpty ? '/' : base,
    );
    final newer = <String, NasProgress>{
      for (final e in remote.entries)
        if (e.value.updated > (local[e.key]?.updated ?? -1)) e.key: e.value,
    };
    final toWrite = <String, NasProgress>{
      for (final e in local.entries)
        if (e.value.updated > (remote[e.key]?.updated ?? -1)) e.key: e.value,
    };
    if (newer.isNotEmpty) await _positions.apply(serverId, newer);
    if (toWrite.isNotEmpty) {
      final merged = {...remote, ...toWrite};
      final keep = merged.entries.toList()
        ..sort((a, b) => b.value.updated.compareTo(a.value.updated));
      try {
        await _write(client, path, {
          for (final e in keep.take(_limit)) e.key: e.value,
        });
      } on Object {
        // Kein Schreibrecht: Der Stand bleibt hier, gelesen wurde trotzdem.
      }
    }
    return newer.isNotEmpty;
  }

  Future<Map<String, NasProgress>> _read(NasClient client, String path) async {
    final size = await client.sizeOrNull(path);
    if (size == null || size <= 0 || size > 4 << 20) return {};
    final bytes = <int>[];
    await client.read(path, 0, size).forEach(bytes.addAll);
    try {
      final json = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      return {
        if (json is Map)
          for (final e in json.entries)
            '${e.key}': ?NasProgress.fromJson(e.value),
      };
    } on FormatException {
      return {};
    }
  }

  /// Erst in eine Nebendatei, damit ein anderes Gerät nie eine halbe liest.
  Future<void> _write(
    NasClient client,
    String path,
    Map<String, NasProgress> all,
  ) async {
    final data = Uint8List.fromList(
      utf8.encode(
        jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
      ),
    );
    final temp = '$path.tmp';
    final writer = await client.openWrite(temp, truncate: true);
    try {
      await writer.write(data, 0);
    } finally {
      await writer.close();
    }
    await client.rename(temp, path);
  }
}
