import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../repositories/settings_repository.dart';

enum RecordingState { scheduled, recording, done, failed }

/// Eine geplante, laufende oder fertige Aufnahme.
class Recording {
  const Recording({
    required this.id,
    required this.streamId,
    required this.channelName,
    required this.title,
    required this.start,
    required this.stop,
    required this.fileName,
    this.state = RecordingState.scheduled,
    this.bytes = 0,
    this.note,
  });

  final String id;
  final int streamId;
  final String channelName;
  final String title;
  final DateTime start;
  final DateTime stop;
  final String fileName;
  final RecordingState state;
  final int bytes;

  /// Grund bei fehlgeschlagenen Aufnahmen.
  final String? note;

  Recording copyWith({RecordingState? state, int? bytes, String? note}) =>
      Recording(
        id: id,
        streamId: streamId,
        channelName: channelName,
        title: title,
        start: start,
        stop: stop,
        fileName: fileName,
        state: state ?? this.state,
        bytes: bytes ?? this.bytes,
        note: note ?? this.note,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'streamId': streamId,
    'channelName': channelName,
    'title': title,
    'start': start.millisecondsSinceEpoch,
    'stop': stop.millisecondsSinceEpoch,
    'fileName': fileName,
    // Was beim Beenden lief, ist unvollständig.
    'state': state == RecordingState.recording
        ? RecordingState.failed.name
        : state.name,
    'bytes': bytes,
    'note': state == RecordingState.recording
        ? 'Die App wurde während der Aufnahme beendet.'
        : note,
  };

  static Recording? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final streamId = json['streamId'];
    final channelName = json['channelName'];
    final title = json['title'];
    final start = json['start'];
    final stop = json['stop'];
    final fileName = json['fileName'];
    if (id is! String ||
        streamId is! int ||
        channelName is! String ||
        title is! String ||
        start is! int ||
        stop is! int ||
        fileName is! String) {
      return null;
    }
    return Recording(
      id: id,
      streamId: streamId,
      channelName: channelName,
      title: title,
      start: DateTime.fromMillisecondsSinceEpoch(start),
      stop: DateTime.fromMillisecondsSinceEpoch(stop),
      fileName: fileName,
      state:
          RecordingState.values.asNameMap()[json['state']] ??
          RecordingState.failed,
      bytes: json['bytes'] as int? ?? 0,
      note: json['note'] as String?,
    );
  }
}

/// Plant Aufnahmen und nimmt zur Sendezeit den Live-Stream in eine Datei auf.
///
/// Das geschieht nur, solange die App läuft. Es nimmt immer nur eine Sendung
/// gleichzeitig auf, denn viele Anbieter erlauben nur eine Verbindung.
class RecordingManager {
  RecordingManager({
    required this.settings,
    required this.profileId,
    required this.directory,
    required this.resolveUri,
    DateTime Function()? clock,
    Dio? dio,
    this.tick = const Duration(seconds: 10),
    this.tail = const Duration(minutes: 1),
  }) : _now = clock ?? DateTime.now,
       _dio = dio ?? Dio();

  final SettingsRepository settings;
  final int profileId;
  final Future<Directory> Function() directory;
  final Uri Function(int streamId) resolveUri;
  final Duration tick;

  /// So lange läuft die Aufnahme über das angekündigte Ende hinaus.
  final Duration tail;
  final DateTime Function() _now;
  final Dio _dio;

  final entries = ValueNotifier<List<Recording>>(const []);
  Timer? _timer;
  CancelToken? _cancel;
  String? _active;
  bool _disposed = false;

  String get _key => 'recordings.$profileId';

  Future<void> load() async {
    final text = (await settings.readAll())[_key];
    if (text != null) {
      try {
        final json = jsonDecode(text);
        entries.value = [
          if (json is List)
            for (final item in json) ?Recording.fromJson(item),
        ];
      } on FormatException {
        entries.value = const [];
      }
    }
    _timer ??= Timer.periodic(tick, (_) => unawaited(check()));
    unawaited(check());
  }

  Future<void> _save() => settings.write(
    _key,
    entries.value.isEmpty
        ? null
        : jsonEncode([for (final e in entries.value) e.toJson()]),
  );

  void _update(String id, Recording Function(Recording) change) {
    if (_disposed) return;
    entries.value = [for (final e in entries.value) e.id == id ? change(e) : e];
  }

  Recording? scheduledFor(int streamId, DateTime start) => entries.value
      .where(
        (e) =>
            e.streamId == streamId &&
            e.start == start &&
            e.state != RecordingState.failed,
      )
      .firstOrNull;

  static String _safe(String text) =>
      text.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), ' ').trim();

  /// Merkt eine Sendung vor. Liefert die vorhandene Aufnahme, wenn es sie
  /// schon gibt.
  Future<Recording> schedule({
    required int streamId,
    required String channelName,
    required String title,
    required DateTime start,
    required DateTime stop,
  }) async {
    final existing = scheduledFor(streamId, start);
    if (existing != null) return existing;
    final stamp =
        '${start.year}-${start.month.toString().padLeft(2, '0')}-'
        '${start.day.toString().padLeft(2, '0')} '
        '${start.hour.toString().padLeft(2, '0')}-'
        '${start.minute.toString().padLeft(2, '0')}';
    final recording = Recording(
      id: '$streamId-${start.millisecondsSinceEpoch}',
      streamId: streamId,
      channelName: channelName,
      title: title,
      start: start,
      stop: stop,
      fileName: '${_safe('$stamp $channelName - $title')}.ts',
    );
    entries.value = [...entries.value, recording];
    await _save();
    unawaited(check());
    return recording;
  }

  /// Nimmt sofort auf, bis [stop].
  Future<Recording> recordNow({
    required int streamId,
    required String channelName,
    required String title,
    required DateTime stop,
  }) => schedule(
    streamId: streamId,
    channelName: channelName,
    title: title,
    start: _now(),
    stop: stop,
  );

  /// Entfernt eine Aufnahme. Läuft sie, endet sie. Die Datei wird gelöscht.
  Future<void> remove(String id) async {
    if (_active == id) _cancel?.cancel('remove');
    final entry = entries.value.where((e) => e.id == id).firstOrNull;
    entries.value = [
      for (final e in entries.value)
        if (e.id != id) e,
    ];
    await _save();
    if (entry != null) {
      try {
        final file = await fileOf(entry);
        if (await file.exists()) await file.delete();
      } on Object {
        // Ohne erreichbaren Speicherort gibt es auch nichts zu löschen.
      }
    }
  }

  Future<File> fileOf(Recording recording) async =>
      File(p.join((await directory()).path, recording.fileName));

  /// Startet die nächste fällige Aufnahme und markiert verpasste.
  Future<void> check() async {
    if (_disposed) return;
    final now = _now();
    for (final entry in entries.value) {
      if (entry.state == RecordingState.scheduled &&
          now.isAfter(entry.stop.add(tail)) &&
          _active != entry.id) {
        _update(
          entry.id,
          (e) => e.copyWith(
            state: RecordingState.failed,
            note: 'Verpasst, die App lief nicht oder war belegt.',
          ),
        );
      }
    }
    if (_active != null) return;
    final due = entries.value
        .where(
          (e) =>
              e.state == RecordingState.scheduled &&
              !e.start.isAfter(now.add(const Duration(seconds: 5))),
        )
        .firstOrNull;
    if (due == null) return;
    _active = due.id;
    try {
      await _record(due);
    } finally {
      _active = null;
    }
    if (!_disposed) {
      await _save();
      unawaited(check());
    }
  }

  Future<void> _record(Recording recording) async {
    final id = recording.id;
    final target = await fileOf(recording);
    await target.parent.create(recursive: true);
    final cancel = _cancel = CancelToken();
    _update(id, (e) => e.copyWith(state: RecordingState.recording, bytes: 0));
    // Ende der Aufnahme, auch wenn der Stream weiterläuft.
    final end = recording.stop.add(tail);
    final stopTimer = Timer(end.difference(_now()), () => cancel.cancel('end'));
    IOSink? sink;
    var bytes = 0;
    try {
      final response = await _dio.getUri<ResponseBody>(
        resolveUri(recording.streamId),
        cancelToken: cancel,
        options: Options(responseType: ResponseType.stream),
      );
      sink = target.openWrite();
      var last = DateTime.fromMillisecondsSinceEpoch(0);
      await for (final chunk in response.data!.stream) {
        sink.add(chunk);
        bytes += chunk.length;
        final now = _now();
        if (now.difference(last) > const Duration(seconds: 1)) {
          last = now;
          final size = bytes;
          _update(id, (e) => e.copyWith(bytes: size));
        }
      }
      await sink.close();
      sink = null;
      // Der Stream endete vor der Zeit: Die Aufnahme ist unvollständig.
      final early = _now().isBefore(recording.stop);
      _update(
        id,
        (e) => e.copyWith(
          state: early ? RecordingState.failed : RecordingState.done,
          bytes: bytes,
          note: early ? 'Der Stream endete vor dem Ende der Sendung.' : null,
        ),
      );
    } on DioException catch (error) {
      await sink?.close();
      final byEnd = CancelToken.isCancel(error) && cancel.cancelError?.error == 'end';
      final removed = CancelToken.isCancel(error) && cancel.cancelError?.error == 'remove';
      if (!removed) {
        _update(
          id,
          (e) => byEnd
              ? e.copyWith(state: RecordingState.done, bytes: bytes)
              : e.copyWith(
                  state: RecordingState.failed,
                  bytes: bytes,
                  note: 'Die Verbindung zum Anbieter schlug fehl.',
                ),
        );
      }
    } on Object {
      await sink?.close();
      _update(
        id,
        (e) => e.copyWith(
          state: RecordingState.failed,
          note: 'Die Datei konnte nicht geschrieben werden.',
        ),
      );
    } finally {
      stopTimer.cancel();
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _cancel?.cancel('dispose');
    entries.dispose();
  }
}
