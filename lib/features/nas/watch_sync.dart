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
import 'watch_lan.dart';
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
    final result = await merge(remote);
    if (result.toSend.isNotEmpty) {
      final merged = {
        ...remote,
        for (final e in result.toSend) _Record(e).key: e,
      }.values.toList()..sort((a, b) => b.watchedAt.compareTo(a.watchedAt));
      try {
        await _write(client, path, merged.take(_limit).toList());
      } on Object {
        // Kein Schreibrecht: Der Stand bleibt hier, gelesen wurde trotzdem.
      }
    }
    return result.applied > 0;
  }

  /// Übernimmt, was in [remote] neuer ist als hier. Liefert, wie viele Einträge
  /// das waren, und die Einträge, die hier neuer sind und dem anderen fehlen.
  Future<({int applied, List<WatchEntry> toSend})> merge(
    Map<String, WatchEntry> remote,
  ) async {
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
    return (applied: newer.length, toSend: older);
  }

  /// Als Text für die Datei auf dem NAS und für den Austausch im WLAN.
  static String encode(List<WatchEntry> all) =>
      jsonEncode([for (final e in all) _Record(e).toJson()]);

  /// Gegenstück zu [encode]. Unlesbares ergibt eine leere Liste.
  static Map<String, WatchEntry> decode(String text, int profileId) {
    final result = <String, WatchEntry>{};
    try {
      final json = jsonDecode(text);
      if (json is List) {
        for (final item in json) {
          final entry = _Record.fromJson(item, profileId);
          if (entry != null) result[_Record(entry).key] = entry;
        }
      }
    } on FormatException {
      // Kein Verlauf.
    }
    return result;
  }

  Future<Map<String, WatchEntry>> _read(NasClient client, String path) async {
    final size = await client.sizeOrNull(path);
    if (size == null || size <= 0 || size > 8 << 20) return {};
    final bytes = <int>[];
    await client.read(path, 0, size).forEach(bytes.addAll);
    return decode(utf8.decode(bytes, allowMalformed: true), _data.profileId);
  }

  /// Erst in eine Nebendatei, damit ein anderes Gerät nie eine halbe liest.
  Future<void> _write(
    NasClient client,
    String path,
    List<WatchEntry> all,
  ) async {
    final data = Uint8List.fromList(utf8.encode(encode(all)));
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
/// Ob die App im WLAN abgleicht. Im Test aus: Er soll nicht ins echte Netz.
final watchLanEnabledProvider = Provider<bool>((ref) => true);

final watchSyncProvider = Provider((ref) {
  final runner = WatchSyncRunner(ref);
  ref.onDispose(() => unawaited(runner.dispose()));
  return runner;
});

class WatchSyncRunner {
  WatchSyncRunner(this._ref) {
    _lan = WatchLan(_lanContext);
  }

  final Ref _ref;
  late final WatchLan _lan;
  DateTime? _last;
  bool _busy = false;

  static const _pause = Duration(seconds: 60);

  Future<void> dispose() => _lan.stop();

  /// Wer in diesem Augenblick abgleicht, `null` ohne Profil.
  Future<WatchLanContext?> _lanContext() async {
    final profile = await _ref.read(activeProfileProvider.future);
    final session = _ref.read(currentSessionProvider);
    if (profile == null || session == null) return null;
    return WatchLanContext(
      key: WatchHistorySync.fileName(profile.name, account: _account(profile)),
      secret: session.credentials.password,
      data: session.userData,
    );
  }

  static String _account(Profile profile) =>
      '${profile.serverUrl}|${profile.username}';

  /// `force` ignoriert die Pause, etwa direkt nach dem Abspielen.
  Future<void> run({bool force = false}) async {
    final lan = _ref.read(watchLanEnabledProvider);
    // Antworten auf Anfragen anderer Geräte, solange die App läuft.
    if (lan) unawaited(_lan.start());
    final last = _last;
    if (_busy ||
        (!force && last != null && DateTime.now().difference(last) < _pause)) {
      return;
    }
    _busy = true;
    try {
      _last = DateTime.now();
      await _viaNas();
      if (lan) await _lan.sync();
    } on Object {
      // Ohne NAS und ohne andere Geräte bleibt der Stand dieses Geräts.
    } finally {
      _busy = false;
    }
  }

  /// Das NAS ist das erste der Videoordner, sonst das der Downloads.
  Future<void> _viaNas() async {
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
    try {
      final client = await _ref.read(nasConnectionsProvider).clientFor(home.$1);
      final sync = WatchHistorySync(data);
      // Im Wurzelordner der Freigabe, dort findet sie auch Denn's Downloader.
      final share = shareRoot(home.$2);
      await sync.sync(
        client,
        root: share,
        profile: profile.name,
        account: _account(profile),
      );
      // Bis 1.5.20 lag sie im Videoordner selbst. Geräte mit der älteren
      // Fassung gleichen dort weiter ab.
      if (_plain(home.$2) != _plain(share)) {
        await sync.sync(
          client,
          root: home.$2,
          profile: profile.name,
          account: _account(profile),
        );
      }
    } on Object {
      // NAS nicht erreichbar.
    }
  }

  static String _plain(String path) => path.length > 1 && path.endsWith('/')
      ? path.substring(0, path.length - 1)
      : path;

  /// Die Freigabe eines Pfads: "/Medien/Filme/Serien" liegt in "/Medien".
  static String shareRoot(String path) {
    final first = path.split('/').where((p) => p.isNotEmpty).firstOrNull;
    return first == null ? '/' : '/$first';
  }
}
