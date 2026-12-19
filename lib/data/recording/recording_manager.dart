import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../nas/device_folder.dart';
import '../nas/nas_client.dart';
import '../repositories/settings_repository.dart';

enum RecordingState { scheduled, recording, done, failed }

/// Das NAS und der Ordner darauf, in den neue Aufnahmen gehen.
class NasRecordTarget {
  const NasRecordTarget({required this.serverId, required this.folder});

  final int serverId;
  final String folder;

  Map<String, Object?> toJson() => {'serverId': serverId, 'folder': folder};

  static NasRecordTarget? fromJson(Object? json) {
    if (json is! Map) return null;
    final serverId = json['serverId'];
    final folder = json['folder'];
    if (serverId is! int || folder is! String) return null;
    return NasRecordTarget(serverId: serverId, folder: folder);
  }
}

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
    this.nasServerId,
    this.nasPath,
    this.folder = '',
    this.hasImage = false,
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

  /// Liegt die Aufnahme auf einem NAS, steht hier wo.
  final int? nasServerId;
  final String? nasPath;

  /// Unterordner je Sender. Leer bei Aufnahmen aus früheren Versionen.
  final String folder;

  /// Ob neben dem Video ein Bild daraus liegt.
  final bool hasImage;

  /// Dateiname des Bildes neben dem Video.
  String get imageName =>
      '${fileName.replaceFirst(RegExp(r'\.ts$'), '')}-thumb.jpg';

  String? get imagePath => !isOnNas
      ? null
      : '${nasPath!.substring(0, nasPath!.lastIndexOf('/') + 1)}$imageName';

  bool get isOnNas => nasServerId != null && nasPath != null;

  /// Liegt wirklich auf einem NAS, nicht in einem gewählten Ordner des Geräts.
  bool get isOnServer => isOnNas && !isDeviceFolder(nasServerId);

  Recording onNas(int serverId, String path) => Recording(
    id: id,
    streamId: streamId,
    channelName: channelName,
    title: title,
    start: start,
    stop: stop,
    fileName: fileName,
    state: state,
    bytes: bytes,
    note: note,
    nasServerId: serverId,
    nasPath: path,
    folder: folder,
    hasImage: hasImage,
  );

  Recording copyWith({
    RecordingState? state,
    int? bytes,
    String? note,
    bool? hasImage,
  }) => Recording(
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
    nasServerId: nasServerId,
    nasPath: nasPath,
    folder: folder,
    hasImage: hasImage ?? this.hasImage,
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
    'nasServerId': nasServerId,
    'nasPath': nasPath,
    'folder': folder,
    'hasImage': hasImage,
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
      nasServerId: json['nasServerId'] as int?,
      nasPath: json['nasPath'] as String?,
      folder: json['folder'] as String? ?? '',
      hasImage: json['hasImage'] == true,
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
    this.nasTarget,
    this.nasClient,
    this.grabImage,
    DateTime Function()? clock,
    Dio? dio,
    this.tick = const Duration(seconds: 10),
    this.tail = const Duration(minutes: 1),
    this.reconnectWindow = const Duration(seconds: 30),
    this.retryPause = const Duration(seconds: 2),
    this.stallTimeout = const Duration(seconds: 10),
  }) : _now = clock ?? DateTime.now,
       _dio = dio ?? Dio();

  final SettingsRepository settings;
  final int profileId;
  final Future<Directory> Function() directory;
  final Uri Function(int streamId) resolveUri;

  /// Das NAS-Ziel neuer Aufnahmen, `null` heißt Gerät.
  final Future<NasRecordTarget?> Function()? nasTarget;
  final Future<NasClient> Function(int serverId)? nasClient;
  final Duration tick;

  /// Holt ein Bild aus der fertigen Aufnahme, als JPEG.
  final Future<Uint8List?> Function(Recording recording)? grabImage;

  /// So lange läuft die Aufnahme über das angekündigte Ende hinaus.
  final Duration tail;

  /// Reißt die Verbindung ab, versucht die Aufnahme so lange, sie wieder
  /// aufzubauen. Erst danach hört sie auf.
  final Duration reconnectWindow;

  /// Abstand zwischen zwei Versuchen.
  final Duration retryPause;

  /// Kommt so lange nichts mehr, gilt die Verbindung als abgerissen.
  final Duration stallTimeout;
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

  /// Ordnername: nicht zu lang und ohne Punkte am Ende, die Windows verschluckt.
  static String _folderName(String text) {
    var name = _safe(text);
    if (name.length > 80) name = name.substring(0, 80);
    name = name.replaceFirst(RegExp(r'[. ]+$'), '');
    return name.isEmpty ? 'Aufnahme' : name;
  }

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
    var recording = Recording(
      id: '$streamId-${start.millisecondsSinceEpoch}',
      streamId: streamId,
      channelName: channelName,
      title: title,
      start: start,
      stop: stop,
      fileName: '${_safe('$stamp $channelName - $title')}.ts',
      folder: _folderName(channelName),
    );
    // Das Ziel gilt ab jetzt für diese Aufnahme, spätere Änderungen der
    // Einstellung betreffen nur neue.
    final target = await nasTarget?.call();
    if (target != null) {
      final folder = target.folder.endsWith('/') && target.folder.length > 1
          ? target.folder.substring(0, target.folder.length - 1)
          : target.folder;
      final base = folder == '/' ? '' : folder;
      recording = recording.onNas(
        target.serverId,
        '$base/${recording.folder}/${recording.fileName}',
      );
    }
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

  /// Die laufende oder gleich beginnende Aufnahme eines Senders.
  Recording? activeFor(int streamId) {
    final soon = _now().add(const Duration(seconds: 5));
    return entries.value
        .where(
          (e) =>
              e.streamId == streamId &&
              (e.state == RecordingState.recording ||
                  (e.state == RecordingState.scheduled &&
                      !e.start.isAfter(soon))),
        )
        .firstOrNull;
  }

  /// Beendet eine Aufnahme vorzeitig, das bisher Aufgenommene bleibt. Eine,
  /// die noch nicht begonnen hat, wird verworfen.
  Future<void> stop(String id) async {
    if (_active == id) {
      _cancel?.cancel('end');
    } else {
      await remove(id);
    }
  }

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
        if (entry.isOnNas && nasClient != null) {
          final client = await nasClient!(entry.nasServerId!);
          await client.delete(entry.nasPath!);
          if (entry.hasImage) await client.delete(entry.imagePath!);
        } else {
          final file = await fileOf(entry);
          final image = File(p.join(file.parent.path, entry.imageName));
          if (await file.exists()) await file.delete();
          if (await image.exists()) await image.delete();
          // Den leeren Ordner des Senders mit aufräumen.
          if (entry.folder.isNotEmpty &&
              await file.parent.exists() &&
              await file.parent.list().isEmpty) {
            await file.parent.delete();
          }
        }
      } on Object {
        // Ohne erreichbaren Speicherort gibt es auch nichts zu löschen.
      }
    }
  }

  Future<File> fileOf(Recording recording) async => File(
    p.joinAll([
      (await directory()).path,
      if (recording.folder.isNotEmpty) recording.folder,
      recording.fileName,
    ]),
  );

  /// Das Bild einer Aufnahme auf dem Gerät, `null`, wenn keines da ist.
  Future<File?> imageOf(Recording recording) async {
    if (recording.isOnNas || !recording.hasImage) return null;
    final video = await fileOf(recording);
    final image = File(p.join(video.parent.path, recording.imageName));
    return await image.exists() ? image : null;
  }

  /// Ein Bild nach dem anderen: Jedes braucht kurz einen eigenen Decoder.
  var _images = Future<void>.value();
  final _tried = <String>{};

  /// Legt neben eine fertige Aufnahme ein Bild daraus, falls noch keines da ist.
  Future<void> ensureImage(String id) {
    if (grabImage == null || !_tried.add(id)) return _images;
    return _images = _images.then((_) => _makeImage(id));
  }

  Future<void> _makeImage(String id) async {
    final entry = entries.value.where((e) => e.id == id).firstOrNull;
    if (_disposed ||
        entry == null ||
        entry.hasImage ||
        entry.bytes == 0 ||
        entry.state == RecordingState.recording) {
      return;
    }
    try {
      final data = await grabImage!(entry);
      if (data == null || data.isEmpty || _disposed) return;
      if (entry.isOnNas) {
        final client = await nasClient!(entry.nasServerId!);
        final writer = await client.openWrite(entry.imagePath!, truncate: true);
        await writer.write(data, 0);
        await writer.close();
      } else {
        final video = await fileOf(entry);
        await File(p.join(video.parent.path, entry.imageName))
            .writeAsBytes(data);
      }
      _update(id, (e) => e.copyWith(hasImage: true));
      await _save();
    } on Object {
      // Ohne Bild geht es auch.
    }
  }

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
      unawaited(ensureImage(due.id));
      unawaited(check());
    }
  }

  Future<void> _record(Recording recording) async {
    final id = recording.id;
    final cancel = _cancel = CancelToken();
    File? target;
    NasClient? nas;
    if (recording.isOnNas) {
      try {
        if (nasClient == null) throw StateError('Kein NAS');
        nas = await nasClient!(recording.nasServerId!);
        final path = recording.nasPath!;
        await nas.makeDirectories(path.substring(0, path.lastIndexOf('/')));
      } on Object {
        _update(
          id,
          (e) => e.copyWith(
            state: RecordingState.failed,
            note: isDeviceFolder(recording.nasServerId)
                ? 'Der Ordner ist nicht erreichbar.'
                : 'Das NAS ist nicht erreichbar.',
          ),
        );
        return;
      }
    } else {
      target = await fileOf(recording);
      await target.parent.create(recursive: true);
    }
    _update(id, (e) => e.copyWith(state: RecordingState.recording, bytes: 0));
    // Ende der Aufnahme, auch wenn der Stream weiterläuft.
    final end = recording.stop.add(tail);
    final stopTimer = Timer(end.difference(_now()), () => cancel.cancel('end'));
    IOSink? sink;
    NasWriter? writer;
    final buffer = BytesBuilder(copy: false);
    var written = 0;
    var bytes = 0;
    Future<void> flush() async {
      if (buffer.isEmpty) return;
      final data = buffer.takeBytes();
      try {
        await writer!.write(data, written);
      } on Object {
        // Nicht mit einem Fehler der Verbindung zum Anbieter verwechseln.
        throw const FileSystemException('NAS');
      }
      written += data.length;
    }

    try {
      var last = DateTime.fromMillisecondsSinceEpoch(0);
      // Seit wann nichts mehr ankommt.
      var received = _now();
      while (true) {
        if (cancel.isCancelled) throw cancel.cancelError!;
        // Jeder Versuch lässt sich einzeln abbrechen, die Aufnahme alle.
        final attempt = CancelToken();
        unawaited(cancel.whenCancel.then((_) => attempt.cancel()));
        try {
          final response = await _dio
              .getUri<ResponseBody>(
                resolveUri(recording.streamId),
                cancelToken: attempt,
                options: Options(responseType: ResponseType.stream),
              )
              .timeout(stallTimeout);
          if (nas != null) {
            writer ??= await nas.openWrite(recording.nasPath!, truncate: true);
          } else {
            sink ??= target!.openWrite();
          }
          await for (final chunk in response.data!.stream.timeout(
            stallTimeout,
          )) {
            if (writer != null) {
              buffer.add(chunk);
              if (buffer.length >= _block) await flush();
            } else {
              sink!.add(chunk);
            }
            bytes += chunk.length;
            final now = _now();
            received = now;
            if (now.difference(last) > const Duration(seconds: 1)) {
              last = now;
              final size = bytes;
              _update(id, (e) => e.copyWith(bytes: size));
            }
          }
          // Der Stream ist zu Ende: nach der Sendung ist alles gut.
          if (!_now().isBefore(recording.stop)) break;
        } on DioException {
          if (cancel.isCancelled) rethrow;
        } on TimeoutException {
          attempt.cancel();
        } on SocketException {
          // Abgerissen, gleich noch einmal.
        } on HttpException {
          // Ebenso.
        }
        if (cancel.isCancelled) throw cancel.cancelError!;
        if (_now().difference(received) >= reconnectWindow) {
          throw DioException(requestOptions: RequestOptions());
        }
        await Future.any([Future<void>.delayed(retryPause), cancel.whenCancel]);
        if (cancel.isCancelled) throw cancel.cancelError!;
      }
      if (writer != null) {
        await flush();
        await writer.close();
        writer = null;
      } else {
        await sink!.close();
        sink = null;
      }
      _update(id, (e) => e.copyWith(state: RecordingState.done, bytes: bytes));
    } on DioException catch (error) {
      await _finish(sink, writer, flush);
      final byEnd =
          CancelToken.isCancel(error) && cancel.cancelError?.error == 'end';
      final removed =
          CancelToken.isCancel(error) && cancel.cancelError?.error == 'remove';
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
      await _closeQuietly(sink, writer);
      _update(
        id,
        (e) => e.copyWith(
          state: RecordingState.failed,
          note: nas != null
              ? (isDeviceFolder(recording.nasServerId)
                    ? 'Das Schreiben in den Ordner ist fehlgeschlagen.'
                    : 'Das Schreiben aufs NAS ist fehlgeschlagen.')
              : 'Die Datei konnte nicht geschrieben werden.',
        ),
      );
    } finally {
      stopTimer.cancel();
    }
  }

  static const _block = 1 << 20;

  /// Beendet eine Aufnahme, die durch Abbruch oder Fehler der Verbindung endet:
  /// Was schon im Puffer liegt, wird noch geschrieben.
  Future<void> _finish(
    IOSink? sink,
    NasWriter? writer,
    Future<void> Function() flush,
  ) async {
    try {
      if (writer != null) await flush();
    } on Object {
      // Das NAS ist weg, es bleibt, was schon geschrieben ist.
    }
    await _closeQuietly(sink, writer);
  }

  static Future<void> _closeQuietly(IOSink? sink, NasWriter? writer) async {
    try {
      await sink?.close();
      await writer?.close();
    } on Object {
      // Schon geschlossen oder die Verbindung ist weg.
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _cancel?.cancel('dispose');
    entries.dispose();
  }
}
