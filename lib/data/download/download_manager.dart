import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../nas/nas_client.dart';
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
    this.thumb,
    this.folder = '',
    this.nasServerId,
    this.nasPath,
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

  /// Bild der einzelnen Folge, falls der Anbieter eines nennt.
  final String? thumb;

  /// Unterordner im Download-Ziel, etwa "Film" oder "Serie/Staffel 1". Leer bei
  /// Downloads aus früheren Versionen.
  final String folder;

  /// Liegt die Datei auf einem NAS, sind Server und voller Pfad gesetzt
  /// ("/Freigabe/Ordner/Datei.mkv"). Sonst liegt sie auf dem Gerät.
  final int? nasServerId;
  final String? nasPath;
  final int received;

  /// 0, solange der Server keine Größe nennt.
  final int total;
  final DownloadState state;

  String get key => '${kind.name}:$itemId';

  double? get progress => total <= 0 ? null : (received / total).clamp(0, 1);

  bool get isDone => state == DownloadState.done;

  bool get isOnNas => nasPath != null && nasServerId != null;

  DownloadEntry onNas(int serverId, String path) => DownloadEntry(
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
    thumb: thumb,
    folder: folder,
    nasServerId: serverId,
    nasPath: path,
    received: received,
    total: total,
    state: state,
  );

  DownloadEntry copyWith({
    int? received,
    int? total,
    DownloadState? state,
    String? folder,
  }) => DownloadEntry(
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
    thumb: thumb,
    folder: folder ?? this.folder,
    nasServerId: nasServerId,
    nasPath: nasPath,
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
    'thumb': thumb,
    'folder': folder,
    'nasServerId': nasServerId,
    'nasPath': nasPath,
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
      thumb: json['thumb'] as String?,
      folder: json['folder'] as String? ?? '',
      nasServerId: json['nasServerId'] as int?,
      nasPath: json['nasPath'] as String?,
      received: json['received'] as int? ?? 0,
      total: json['total'] as int? ?? 0,
      state:
          DownloadState.values.asNameMap()[json['state']] ??
          DownloadState.paused,
    );
  }
}

/// Ziel auf einem NAS: Im Filme-Ordner bekommt jeder Film einen eigenen Ordner,
/// im Serien-Ordner jede Serie einen mit Unterordnern je Staffel. Die Pfade
/// beginnen mit der Freigabe.
class NasDownloadTarget {
  const NasDownloadTarget({
    required this.serverId,
    required this.movieFolder,
    required this.seriesFolder,
  });

  final int serverId;
  final String movieFolder;
  final String seriesFolder;

  NasDownloadTarget copyWith({String? movieFolder, String? seriesFolder}) =>
      NasDownloadTarget(
        serverId: serverId,
        movieFolder: movieFolder ?? this.movieFolder,
        seriesFolder: seriesFolder ?? this.seriesFolder,
      );

  Map<String, Object?> toJson() => {
    'serverId': serverId,
    'movies': movieFolder,
    'series': seriesFolder,
  };

  static NasDownloadTarget? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['serverId'];
    final movies = json['movies'];
    final series = json['series'];
    if (id is! int || movies is! String || series is! String) return null;
    return NasDownloadTarget(
      serverId: id,
      movieFolder: movies,
      seriesFolder: series,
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
    this.nasTarget,
    this.nasClient,
    Dio? dio,
  }) : _dio = dio ?? Dio();

  final SettingsRepository _settings;
  final int profileId;

  /// Ordner für die fertigen Dateien.
  final Future<Directory> Function() directory;

  /// Adresse zum Laden. Sie enthält die Zugangsdaten und wird nie gespeichert.
  final Uri Function(DownloadEntry entry) resolveUri;

  /// Das gewählte NAS-Ziel oder `null` für Downloads auf dem Gerät.
  final Future<NasDownloadTarget?> Function()? nasTarget;
  final Future<NasClient> Function(int serverId)? nasClient;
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

  /// Lange Dateinamen machen auf manchen Laufwerken Ärger.
  static String _short(String name) =>
      name.length > 90 ? name.substring(0, 90).trim() : name;

  /// Die Staffel-Ebene am Ende eines Ordners.
  static final _season = RegExp(r'/(Staffel \d+|Specials)/?$');

  /// Ordnername: nicht zu lang und ohne Punkte am Ende, die Windows verschluckt.
  static String _folderName(String text) {
    var name = _safeName(text);
    if (name.length > 80) name = name.substring(0, 80);
    name = name.replaceFirst(RegExp(r'[. ]+$'), '');
    return name.isEmpty ? 'Unbenannt' : name;
  }

  /// Film: ein Ordner mit seinem Namen. Folge: Serie und darin die Staffel.
  static String _subfolder(String title, {int? season, bool episode = false}) {
    final name = _folderName(title);
    if (!episode || season == null) return name;
    return '$name/${season == 0 ? 'Specials' : 'Staffel $season'}';
  }

  /// Reiht den Titel ein. Ein vorhandener Eintrag wird fortgesetzt.
  Future<void> enqueue(DownloadEntry entry) async {
    final existing = find(entry.kind, entry.itemId);
    if (existing != null) {
      if (existing.state != DownloadState.done) await resume(existing.key);
      return;
    }
    entries.value = [...entries.value, await _withTarget(entry)];
    await _save();
    unawaited(_next());
  }

  /// Merkt sich das Ziel beim Einreihen. Spätere Änderungen der Einstellung
  /// betreffen nur neue Downloads.
  Future<DownloadEntry> _withTarget(DownloadEntry entry) async {
    final target = await nasTarget?.call();
    // Auf dem Gerät liegen Filme und Serien getrennt, auf dem NAS gibt es dafür
    // die beiden gewählten Ordner.
    if (target == null) {
      final area = _isSeries(entry) ? 'Serien' : 'Filme';
      return entry.copyWith(folder: '$area/${entry.folder}');
    }
    final base = _trim(
      _isSeries(entry) ? target.seriesFolder : target.movieFolder,
    );
    final folder = entry.folder.isEmpty ? base : '$base/${entry.folder}';
    return entry.onNas(target.serverId, '$folder/${entry.fileName}');
  }

  static bool _isSeries(DownloadEntry entry) =>
      entry.kind != MediaKind.movie || entry.seriesId != null;

  static String _trim(String folder) =>
      folder.endsWith('/') ? folder.substring(0, folder.length - 1) : folder;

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
    String? thumb,
  }) => DownloadEntry(
    kind: kind,
    itemId: itemId,
    title: title,
    subtitle: subtitle,
    extension: extension,
    fileName:
        '${_short(_safeName([title, ?subtitle].join(' - ')))} [$itemId]'
        '.$extension',
    seriesId: seriesId,
    season: season,
    episode: episode,
    image: image,
    thumb: thumb,
    folder: _subfolder(
      title,
      season: season,
      episode: kind != MediaKind.movie || seriesId != null,
    ),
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
    if (entry != null && entry.isOnNas) {
      try {
        final client = await nasClient!(entry.nasServerId!);
        await client.delete(entry.nasPath!);
        await client.delete('${entry.nasPath!}.part');
        // Nur die Bilder mit dem Namen dieser Datei, Ordner bleiben stehen.
        for (final image in _images(entry, entry.nasPath!)) {
          if (image.stem.endsWith('/poster')) continue;
          final path = '${image.stem}.${_imageType(image.url)}';
          if (await client.sizeOrNull(path) != null) await client.delete(path);
        }
      } on Object {
        // Das NAS ist nicht erreichbar: der Eintrag ist trotzdem weg.
      }
    } else if (entry != null) {
      try {
        final file = await fileOf(entry);
        for (final f in [file, File('${file.path}.part')]) {
          if (await f.exists()) await f.delete();
        }
        await _removeExtras(entry);
      } on Object {
        // Ohne erreichbaren Speicherort gibt es auch nichts zu löschen.
      }
    }
  }

  Future<File> fileOf(DownloadEntry entry) async => File(
    p.joinAll([
      (await directory()).path,
      ...entry.folder.split('/').where((part) => part.isNotEmpty),
      entry.fileName,
    ]),
  );

  /// Die Vorschaubilder neben dem Video, ohne Dateiendung: beim Film eines mit
  /// seinem Namen, bei Folgen dazu eines für die Serie in deren Ordner. So
  /// zeigt auch „Meine Videos“ die Bilder.
  List<({String url, String stem})> _images(DownloadEntry entry, String video) {
    final slash = video.lastIndexOf('/');
    final folder = video.substring(0, slash + 1);
    final name = video.substring(slash + 1);
    final dot = name.lastIndexOf('.');
    final base = dot < 0 ? name : name.substring(0, dot);
    final series = _isSeries(entry);
    // Das Serienbild gehört in den Serienordner, nicht in den der Staffel.
    final seriesFolder = folder.replaceFirst(_season, '/');
    final own = series ? entry.thumb ?? entry.image : entry.image;
    return [
      if (series && _isWeb(entry.image))
        (url: entry.image!, stem: '${seriesFolder}poster'),
      if (_isWeb(own))
        (url: own!, stem: '$folder$base-${series ? 'thumb' : 'poster'}'),
    ];
  }

  static bool _isWeb(String? url) => url != null && url.startsWith('http');

  static const _imageTypes = ['jpg', 'jpeg', 'png', 'webp'];

  static String _imageType(String url) {
    final path = url.toLowerCase().split('?').first;
    return _imageTypes.where((t) => path.endsWith('.$t')).firstOrNull ?? 'jpg';
  }

  /// Das gespeicherte Bild eines Downloads auf dem Gerät, `null`, wenn keines
  /// da ist.
  Future<File?> imageOf(DownloadEntry entry) async {
    if (entry.isOnNas || entry.folder.isEmpty) return null;
    final video = (await fileOf(entry)).path.replaceAll('\\', '/');
    for (final image in _images(entry, video).reversed) {
      for (final type in _imageTypes) {
        final file = File('${image.stem}.$type');
        if (await file.exists()) return file;
      }
    }
    return null;
  }

  /// Lädt die Bilder neben das Video. Sie sind nur eine Zugabe, Fehler stören
  /// den Download nicht.
  Future<void> _saveImages(DownloadEntry entry) async {
    try {
      final client = entry.isOnNas
          ? await nasClient!(entry.nasServerId!)
          : null;
      final video = entry.isOnNas
          ? entry.nasPath!
          : (await fileOf(entry)).path.replaceAll('\\', '/');
      for (final image in _images(entry, video)) {
        try {
          final path = '${image.stem}.${_imageType(image.url)}';
          // Ein vorhandenes Bild, gleich in welchem Format, bleibt.
          var exists = false;
          for (final type in _imageTypes) {
            final other = '${image.stem}.$type';
            exists = client != null
                ? await client.sizeOrNull(other) != null
                : await File(other).exists();
            if (exists) break;
          }
          if (exists) continue;
          final response = await _dio.get<List<int>>(
            image.url,
            options: Options(
              responseType: ResponseType.bytes,
              receiveTimeout: const Duration(seconds: 20),
            ),
          );
          final bytes = Uint8List.fromList(response.data ?? const []);
          if (bytes.isEmpty || _disposed) continue;
          if (client != null) {
            final writer = await client.openWrite(path, truncate: true);
            await writer.write(bytes, 0);
            await writer.close();
          } else {
            await File(path).writeAsBytes(bytes);
          }
        } on Object {
          // Dieses Bild fehlt dann.
        }
      }
    } on Object {
      // NAS oder Speicherort nicht erreichbar.
    }
  }

  /// Räumt die Bilder und leere Ordner eines gelöschten Downloads auf dem
  /// Gerät weg. Das Serienbild bleibt, solange noch Folgen da sind.
  Future<void> _removeExtras(DownloadEntry entry) async {
    if (entry.folder.isEmpty) return;
    // Liegen noch andere Folgen derselben Serie hier?
    String show(String folder) => '$folder/'.replaceFirst(_season, '/');
    final others = entries.value.any(
      (e) => !e.isOnNas && show(e.folder) == show(entry.folder),
    );
    final video = (await fileOf(entry)).path.replaceAll('\\', '/');
    for (final image in _images(entry, video)) {
      if (others && image.stem.endsWith('/poster')) continue;
      for (final type in _imageTypes) {
        final file = File('${image.stem}.$type');
        if (await file.exists()) await file.delete();
      }
    }
    // Von innen nach außen, nur leere Ordner.
    var folder = File(video).parent;
    // „Filme“ und „Serien“ selbst bleiben stehen.
    final parts = entry.folder.split('/');
    final own =
        parts.length -
        (parts.first == 'Filme' || parts.first == 'Serien' ? 1 : 0);
    for (var i = 0; i < own; i++) {
      if (!await folder.exists() || !await folder.list().isEmpty) break;
      await folder.delete();
      folder = folder.parent;
    }
  }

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

  Future<void> _download(DownloadEntry entry) =>
      entry.isOnNas ? _downloadToNas(entry) : _downloadToDevice(entry);

  static const _block = 1 << 20;

  /// Lädt direkt auf das NAS, ohne die Datei auf dem Gerät zwischenzuspeichern.
  /// Bis zum Ende heißt die Datei ".part" und lässt sich dort fortsetzen.
  Future<void> _downloadToNas(DownloadEntry entry) async {
    final key = entry.key;
    final target = entry.nasPath!;
    final part = '$target.part';
    NasWriter? writer;
    _update(key, (e) => e.copyWith(state: DownloadState.running));
    final cancel = _cancel = CancelToken();
    try {
      final client = await nasClient!(entry.nasServerId!);
      await client.makeDirectories(
        target.substring(0, target.lastIndexOf('/')),
      );
      // Gleich zu Beginn, so hat der Ordner schon während des Ladens ein Bild.
      await _saveImages(entry);
      var offset = await client.sizeOrNull(part) ?? 0;
      final response = await _dio.getUri<ResponseBody>(
        resolveUri(entry),
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: {if (offset > 0) 'Range': 'bytes=$offset-'},
          validateStatus: (status) => status == 200 || status == 206,
        ),
      );
      final resumed = response.statusCode == 206;
      if (!resumed) offset = 0;
      final length = int.tryParse(
        response.headers.value(Headers.contentLengthHeader) ?? '',
      );
      final total = length == null ? 0 : length + offset;
      writer = await client.openWrite(part, truncate: !resumed);
      var received = offset;
      var written = offset;
      final buffer = BytesBuilder(copy: false);
      _update(key, (e) => e.copyWith(total: total, received: received));
      Future<void> flush() async {
        if (buffer.isEmpty) return;
        final data = buffer.takeBytes();
        await writer!.write(data, written);
        written += data.length;
      }

      await for (final chunk in response.data!.stream) {
        buffer.add(chunk);
        received += chunk.length;
        if (buffer.length >= _block) await flush();
        if (_throttle == null || !_throttle!.isActive) {
          final now = received;
          _update(key, (e) => e.copyWith(received: now));
          _throttle = Timer(const Duration(milliseconds: 300), () {});
        }
      }
      await flush();
      await writer.close();
      writer = null;
      if (total > 0 && received < total) {
        throw const FormatException('Die Verbindung brach vorzeitig ab.');
      }
      await client.rename(part, target);
      _update(
        key,
        (e) => e.copyWith(
          received: received,
          total: total > 0 ? total : received,
          state: DownloadState.done,
        ),
      );
    } on DioException catch (error) {
      await _closeQuietly(writer);
      if (!CancelToken.isCancel(error)) {
        _update(key, (e) => e.copyWith(state: DownloadState.failed));
      }
    } on Object {
      await _closeQuietly(writer);
      _update(key, (e) => e.copyWith(state: DownloadState.failed));
    }
    if (!_disposed) await _save();
  }

  static Future<void> _closeQuietly(NasWriter? writer) async {
    try {
      await writer?.close();
    } on Object {
      // Schon geschlossen oder die Verbindung ist weg.
    }
  }

  Future<void> _downloadToDevice(DownloadEntry entry) async {
    final key = entry.key;
    final target = await fileOf(entry);
    final part = File('${target.path}.part');
    await part.parent.create(recursive: true);
    await _saveImages(entry);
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
