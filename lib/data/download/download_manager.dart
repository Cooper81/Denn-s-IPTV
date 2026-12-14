import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../repositories/settings_repository.dart';

enum DownloadState { waiting, running, paused, done, failed }

/// Ein Film oder eine Folge zum Offline-Ansehen.
class DownloadEntry {
  const DownloadEntry({
    required this.kind,
    required this.itemId,
    required this.title,
    required this.extension,
    required this.fileName,
    this.subtitle,
    this.seriesId,
    this.season,
    this.episode,
    this.image,
    this.received = 0,
    this.total = 0,
    this.state = DownloadState.waiting,
  });

  final MediaKind kind;
  final int itemId;
  final String title;
  final String? subtitle;
  final String extension;
  final String fileName;
  final int? seriesId;
  final int? season;
  final int? episode;
  final String? image;
  final int received;

  /// 0, solange der Server keine Größe nennt.
  final int total;
  final DownloadState state;

  String get key => '${kind.name}:$itemId';

  double? get progress => total <= 0 ? null : (received / total).clamp(0, 1);

  bool get isDone => state == DownloadState.done;

  DownloadEntry copyWith({int? received, int? total, DownloadState? state}) =>
      DownloadEntry(
        kind: kind,
        itemId: itemId,
        title: title,
        extension: extension,
        fileName: fileName,
        subtitle: subtitle,
        seriesId: seriesId,
        season: season,
        episode: episode,
        image: image,
        received: received ?? this.received,
        total: total ?? this.total,
        state: state ?? this.state,
      );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'itemId': itemId,
    'title': title,
    'subtitle': subtitle,
    'extension': extension,
    'fileName': fileName,
    'seriesId': seriesId,
    'season': season,
    'episode': episode,
    'image': image,
    'received': received,
    'total': total,
    // Was beim Beenden lief, ist danach angehalten.
    'state': state == DownloadState.running || state == DownloadState.waiting
        ? DownloadState.paused.name
        : state.name,
  };

  static DownloadEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = MediaKind.values.asNameMap()[json['kind']];
    final itemId = json['itemId'];
    final title = json['title'];
    final extension = json['extension'];
    final fileName = json['fileName'];
    if (kind == null ||
        itemId is! int ||
        title is! String ||
        extension is! String ||
        fileName is! String) {
      return null;
    }
    return DownloadEntry(
      kind: kind,
      itemId: itemId,
      title: title,
      subtitle: json['subtitle'] as String?,
      extension: extension,
      fileName: fileName,
      seriesId: json['seriesId'] as int?,
      season: json['season'] as int?,
      episode: json['episode'] as int?,
      image: json['image'] as String?,
      received: json['received'] as int? ?? 0,
      total: json['total'] as int? ?? 0,
      state:
          DownloadState.values.asNameMap()[json['state']] ??
          DownloadState.paused,
    );
  }
}

/// Lädt nacheinander, damit Anbieter mit einer Verbindung nicht blockieren, und
/// setzt abgebrochene Downloads dort fort, wo sie endeten.
class DownloadManager {
  DownloadManager({
    required this._settings,
    required this.profileId,
    required this.directory,
    required this.resolveUri,
    Dio? dio,
  }) : _dio = dio ?? Dio();

  final SettingsRepository _settings;
  final int profileId;

  /// Ordner für die fertigen Dateien.
  final Future<Directory> Function() directory;

  /// Adresse zum Laden. Sie enthält die Zugangsdaten und wird nie gespeichert.
  final Uri Function(DownloadEntry entry) resolveUri;
  final Dio _dio;

  final entries = ValueNotifier<List<DownloadEntry>>(const []);
  CancelToken? _cancel;
  String? _active;
  bool _disposed = false;
  Timer? _throttle;

  String get _key => 'downloads.$profileId';

  Future<void> load() async {
    final text = (await _settings.readAll())[_key];
    if (text == null) return;
    try {
      final json = jsonDecode(text);
      entries.value = [
        if (json is List)
          for (final item in json) ?DownloadEntry.fromJson(item),
      ];
    } on FormatException {
      entries.value = const [];
    }
  }

  Future<void> _save() => _settings.write(
    _key,
    entries.value.isEmpty
        ? null
        : jsonEncode([for (final e in entries.value) e.toJson()]),
  );

  DownloadEntry? find(MediaKind kind, int itemId) => entries.value
      .where((e) => e.kind == kind && e.itemId == itemId)
      .firstOrNull;

  void _update(String key, DownloadEntry Function(DownloadEntry) change) {
    if (_disposed) return;
    entries.value = [
      for (final e in entries.value) e.key == key ? change(e) : e,
    ];
  }

  static String _safeName(String text) =>
      text.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), ' ').trim();

  /// Reiht den Titel ein. Ein vorhandener Eintrag wird fortgesetzt.
  Future<void> enqueue(DownloadEntry entry) async {
    final existing = find(entry.kind, entry.itemId);
    if (existing != null) {
      if (existing.state != DownloadState.done) await resume(existing.key);
      return;
    }
    entries.value = [...entries.value, entry];
    await _save();
    unawaited(_next());
  }

  static DownloadEntry newEntry({
    required MediaKind kind,
    required int itemId,
    required String title,
    required String extension,
    String? subtitle,
    int? seriesId,
    int? season,
    int? episode,
    String? image,
  }) => DownloadEntry(
    kind: kind,
    itemId: itemId,
    title: title,
    subtitle: subtitle,
    extension: extension,
    fileName: '${_safeName([title, ?subtitle].join(' - '))} [$itemId]'
        '.$extension',
    seriesId: seriesId,
    season: season,
    episode: episode,
    image: image,
  );

  Future<void> pause(String key) async {
    if (_active == key) _cancel?.cancel('pause');
    _update(
      key,
      (e) => e.state == DownloadState.done
          ? e
          : e.copyWith(state: DownloadState.paused),
    );
    await _save();
  }

  Future<void> resume(String key) async {
    _update(
      key,
      (e) => e.state == DownloadState.done
          ? e
          : e.copyWith(state: DownloadState.waiting),
    );
    await _save();
    unawaited(_next());
  }

  /// Entfernt den Eintrag samt Datei.
  Future<void> remove(String key) async {
    if (_active == key) _cancel?.cancel('remove');
    final entry = entries.value.where((e) => e.key == key).firstOrNull;
    entries.value = [
      for (final e in entries.value)
        if (e.key != key) e,
    ];
    await _save();
    if (entry != null) {
      try {
        final file = await fileOf(entry);
        for (final f in [file, File('${file.path}.part')]) {
          if (await f.exists()) await f.delete();
        }
      } on Object {
        // Ohne erreichbaren Speicherort gibt es auch nichts zu löschen.
      }
    }
  }

  Future<File> fileOf(DownloadEntry entry) async =>
      File(p.join((await directory()).path, entry.fileName));

  Future<void> _next() async {
    if (_active != null || _disposed) return;
    final entry = entries.value
        .where((e) => e.state == DownloadState.waiting)
        .firstOrNull;
    if (entry == null) return;
    _active = entry.key;
    try {
      await _download(entry);
    } on Object {
      // Zum Beispiel ein nicht beschreibbarer Speicherort.
      _update(entry.key, (e) => e.copyWith(state: DownloadState.failed));
    } finally {
      _active = null;
    }
    unawaited(_next());
  }

  Future<void> _download(DownloadEntry entry) async {
    final key = entry.key;
    final target = await fileOf(entry);
    final part = File('${target.path}.part');
    await part.parent.create(recursive: true);
    var offset = await part.exists() ? await part.length() : 0;
    _update(key, (e) => e.copyWith(state: DownloadState.running));
    final cancel = _cancel = CancelToken();
    IOSink? sink;
    try {
      final response = await _dio.getUri<ResponseBody>(
        resolveUri(entry),
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: {if (offset > 0) 'Range': 'bytes=$offset-'},
          validateStatus: (status) => status == 200 || status == 206,
        ),
      );
      // Antwortet der Server mit allem, beginnt die Datei von vorn.
      final resumed = response.statusCode == 206;
      if (!resumed) offset = 0;
      final length = int.tryParse(
        response.headers.value(Headers.contentLengthHeader) ?? '',
      );
      final total = length == null ? 0 : length + offset;
      sink = part.openWrite(mode: resumed ? FileMode.append : FileMode.write);
      var received = offset;
      _update(key, (e) => e.copyWith(total: total, received: received));
      await for (final chunk in response.data!.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (_throttle == null || !_throttle!.isActive) {
          final now = received;
          _update(key, (e) => e.copyWith(received: now));
          _throttle = Timer(const Duration(milliseconds: 300), () {});
        }
      }
      await sink.close();
      sink = null;
      if (total > 0 && received < total) {
        throw const FormatException('Die Verbindung brach vorzeitig ab.');
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      _update(
        key,
        (e) => e.copyWith(
          received: received,
          total: total > 0 ? total : received,
          state: DownloadState.done,
        ),
      );
    } on DioException catch (error) {
      await sink?.close();
      // Pausieren und Entfernen setzen den Zustand selbst.
      if (!CancelToken.isCancel(error)) {
        _update(key, (e) => e.copyWith(state: DownloadState.failed));
      }
    } on Object {
      await sink?.close();
      _update(key, (e) => e.copyWith(state: DownloadState.failed));
    }
    if (!_disposed) await _save();
  }

  void dispose() {
    _disposed = true;
    _cancel?.cancel('dispose');
    _throttle?.cancel();
    entries.dispose();
  }
}
