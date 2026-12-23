// Gleicht den Seh-Verlauf eines Profils über das NAS ab. So sehen alle Geräte
// im Heimnetz mit demselben Profilnamen, was schon gesehen wurde, auch wenn
// die App auf einem von ihnen gerade nicht läuft: Das NAS ist immer erreichbar.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database/app_database.dart';
import '../../data/nas/device_folder.dart' show isDeviceFolder;
import '../../data/nas/nas_client.dart';
import '../../data/repositories/user_data_repository.dart';
import '../catalog/catalog_providers.dart';
import '../downloads/download_folder.dart';
import '../../data/providers.dart';
import 'nas_library.dart';
import 'nas_providers.dart';

/// Ein Eintrag des Verlaufs in der Datei auf dem NAS.
class _Record {
  const _Record(this.entry);

  final WatchEntry entry;

  String get key => '${entry.kind.name}:${entry.itemId}';

  Map<String, Object?> toJson() => {
    'k': entry.kind.name,
    'i': entry.itemId,
    'sid': entry.seriesId,
    'se': entry.season,
    'ep': entry.episode,
    't': entry.title,
    'st': entry.subtitle,
    'im': entry.image,
    'x': entry.extension,
    'p': entry.positionMs,
    'd': entry.durationMs,
    'c': entry.completed,
    'w': entry.watchedAt.millisecondsSinceEpoch,
  };

  static WatchEntry? fromJson(Object? json, int profileId) {
    if (json is! Map) return null;
    final kind = MediaKind.values.asNameMap()[json['k']];
    final item = json['i'];
    final title = json['t'];
    final extension = json['x'];
    final position = json['p'];
    final duration = json['d'];
    final watched = json['w'];
    if (kind == null ||
        item is! int ||
        title is! String ||
        extension is! String ||
        position is! int ||
        duration is! int ||
        watched is! int) {
      return null;
    }
    int? number(Object? value) => value is int ? value : null;
    String? text(Object? value) => value is String ? value : null;
    return WatchEntry(
      profileId: profileId,
      kind: kind,
      itemId: item,
      seriesId: number(json['sid']),
      season: number(json['se']),
      episode: number(json['ep']),
      title: title,
      subtitle: text(json['st']),
      image: text(json['im']),
      extension: extension,
      positionMs: position,
      durationMs: duration,
      completed: json['c'] == true,
      watchedAt: DateTime.fromMillisecondsSinceEpoch(watched),
    );
  }
}

class WatchHistorySync {
  WatchHistorySync(this._data);

  final UserDataRepository _data;

  static const _limit = 1000;
  static final _running = <String, Future<bool>>{};

  /// Die Datei hängt am Profilnamen und am Konto beim Anbieter: Dieselben
  /// Nummern gelten nur beim selben Anbieter. Sie ist weder Video noch Ordner
  /// und taucht deshalb in keiner Liste auf.
  static String fileName(String profile, {required String account}) {
    final safe = profile
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9äöüß]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    var hash = 0;
    for (final unit in account.toLowerCase().codeUnits) {
      hash = (hash * 31 + unit) & 0xFFFFFF;
    }
    return '.denns-iptv-verlauf-${safe.isEmpty ? 'profil' : safe}-'
        '${hash.toRadixString(16)}.json';
  }

  /// Übernimmt, was auf dem NAS neuer ist, und schreibt zurück, was hier neuer
  /// ist. `true`, wenn sich hier etwas geändert hat. Ohne NAS oder Schreibrecht
  /// bleibt alles beim Alten.
  Future<bool> sync(
    NasClient client, {
    required String root,
    required String profile,
    required String account,
  }) {
    final base = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
    final path = '$base/${fileName(profile, account: account)}';
    return _running[path] ??= _run(client, path).whenComplete(() {
      // Kein Rückgabewert: Sonst wartete whenComplete auf sich selbst.
      _running.remove(path);
    });
  }

  Future<bool> _run(NasClient client, String path) async {
    final Map<String, WatchEntry> remote;
    try {
      remote = await _read(client, path);
    } on Object {
      return false;
    }
    final local = {
      for (final e in await _data.allProgress(limit: _limit)) _Record(e).key: e,
    };
    final newer = [
      for (final e in remote.entries)
        if (local[e.key] == null ||
            e.value.watchedAt.isAfter(local[e.key]!.watchedAt))
          e.value,
    ];
    final older = [
      for (final e in local.entries)
        if (remote[e.key] == null ||
            e.value.watchedAt.isAfter(remote[e.key]!.watchedAt))
          e.value,
    ];
    if (newer.isNotEmpty) await _data.restoreProgress(newer);
    if (older.isNotEmpty) {
      final merged = {
        ...remote,
        for (final e in older) _Record(e).key: e,
      }.values.toList()..sort((a, b) => b.watchedAt.compareTo(a.watchedAt));
      try {
        await _write(client, path, merged.take(_limit).toList());
      } on Object {
        // Kein Schreibrecht: Der Stand bleibt hier, gelesen wurde trotzdem.
      }
    }
    return newer.isNotEmpty;
  }

  Future<Map<String, WatchEntry>> _read(NasClient client, String path) async {
    final size = await client.sizeOrNull(path);
    if (size == null || size <= 0 || size > 8 << 20) return {};
    final bytes = <int>[];
    await client.read(path, 0, size).forEach(bytes.addAll);
    try {
      final json = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      final result = <String, WatchEntry>{};
      if (json is List) {
        for (final item in json) {
          final entry = _Record.fromJson(item, _data.profileId);
          if (entry != null) result[_Record(entry).key] = entry;
        }
      }
      return result;
    } on FormatException {
      return {};
    }
  }

  /// Erst in eine Nebendatei, damit ein anderes Gerät nie eine halbe liest.
  Future<void> _write(
    NasClient client,
    String path,
    List<WatchEntry> all,
  ) async {
    final data = Uint8List.fromList(
      utf8.encode(jsonEncode([for (final e in all) _Record(e).toJson()])),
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

/// Stößt den Abgleich an: beim Start, beim Öffnen der Downloads und nach jedem
/// Abspielen. Das NAS dafür ist das erste der Videoordner, sonst das der
/// Downloads.
final watchSyncProvider = Provider((ref) => WatchSyncRunner(ref));

class WatchSyncRunner {
  WatchSyncRunner(this._ref);

  final Ref _ref;
  DateTime? _last;
  bool _busy = false;

  static const _pause = Duration(seconds: 60);

  /// `force` ignoriert die Pause, etwa direkt nach dem Abspielen.
  Future<void> run({bool force = false}) async {
    final last = _last;
    if (_busy ||
        (!force && last != null && DateTime.now().difference(last) < _pause)) {
      return;
    }
    _busy = true;
    try {
      final profile = await _ref.read(activeProfileProvider.future);
      final data = _ref.read(currentSessionProvider)?.userData;
      if (profile == null || data == null) return;
      final library = _ref.read(nasLibraryFoldersProvider);
      final download = await _ref.read(nasDownloadTargetProvider.future);
      final (int, String)? home = library.isNotEmpty
          ? (library.first.$1.serverId, library.first.$1.path)
          : download != null && !isDeviceFolder(download.serverId)
          ? (download.serverId, download.movieFolder)
          : null;
      if (home == null || home.$1 <= 0) return;
      final client = await _ref.read(nasConnectionsProvider).clientFor(home.$1);
      _last = DateTime.now();
      await WatchHistorySync(data).sync(
        client,
        root: home.$2,
        profile: profile.name,
        account: '${profile.serverUrl}|${profile.username}',
      );
    } on Object {
      // Ohne NAS bleibt der Stand dieses Geräts.
    } finally {
      _busy = false;
    }
  }
}
