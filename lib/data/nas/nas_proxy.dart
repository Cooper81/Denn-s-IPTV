import 'dart:async';
import 'dart:io';

import 'iso_dvd.dart';
import 'nas_client.dart';

/// Reicht Dateien vom NAS als HTTP an den Player weiter.
///
/// libmpv spricht kein SMB, kann aber von HTTP lesen und springen. Der Proxy
/// hört nur auf dem eigenen Gerät und gibt nur Pfade frei, die der Nutzer im
/// Browser des NAS geöffnet hat.
class NasProxy {
  NasProxy(this._clientFor);

  final Future<NasClient> Function(int serverId) _clientFor;
  HttpServer? _server;

  Future<Uri> urlFor(int serverId, String path) =>
      // Der Name am Ende hilft dem Player bei der Dateierkennung.
      _url(serverId, path.split('/').last, [path]);

  /// Mehrere Dateien am Stück, zum Beispiel die Teile eines DVD-Films.
  Future<Uri> urlForParts(int serverId, List<String> paths) =>
      _url(serverId, paths.first.split('/').last, paths);

  /// Stücke einer einzigen Datei am Stück, zum Beispiel der Hauptfilm in einer
  /// DVD-ISO. Der Player sieht eine eigene Datei mit der Länge des Films.
  ///
  /// [audio] nennt die Sprache jeder Tonspur nach ihrer Stream-Nummer. Der
  /// Proxy braucht das nicht, es steht in der Adresse für den Player.
  Future<Uri> urlForSegments(
    int serverId,
    String path,
    List<FileSegment> segments, {
    Map<int, String> audio = const {},
  }) => _url(
    serverId,
    '${path.split('/').last}.vob',
    [path],
    segments: segments,
    audio: audio,
  );

  Future<Uri> _url(
    int serverId,
    String name,
    List<String> paths, {
    List<FileSegment>? segments,
    Map<int, String> audio = const {},
  }) async {
    if (_server == null) {
      final server = _server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      unawaited(server.forEach(_handle));
    }
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: _server!.port,
      pathSegments: ['nas', '$serverId', name],
      queryParameters: {
        'p': paths,
        if (segments != null) 's': [for (final s in segments) '$s'],
        if (audio.isNotEmpty)
          'a': audio.entries.map((e) => '${e.key}:${e.value}').join(','),
      },
    );
  }

  static String _type(String path) {
    final ext = path.split('.').last.toLowerCase();
    return switch (ext) {
      'mp4' || 'm4v' => 'video/mp4',
      'mkv' => 'video/x-matroska',
      'webm' => 'video/webm',
      'avi' => 'video/x-msvideo',
      'mov' => 'video/quicktime',
      'ts' || 'm2ts' => 'video/mp2t',
      'vob' || 'mpg' || 'mpeg' => 'video/mpeg',
      _ => 'application/octet-stream',
    };
  }

  Future<void> _handle(HttpRequest request) async {
    final segments = request.uri.pathSegments;
    final paths = request.uri.queryParametersAll['p'] ?? const [];
    final serverId = segments.length >= 2 && segments[0] == 'nas'
        ? int.tryParse(segments[1])
        : null;
    if (serverId == null ||
        paths.isEmpty ||
        paths.any((p) => !p.startsWith('/'))) {
      request.response.statusCode = HttpStatus.notFound;
      return request.response.close();
    }
    try {
      final client = await _clientFor(serverId);
      final segments = [
        for (final s in request.uri.queryParametersAll['s'] ?? const <String>[])
          if (s.split(':') case [final o, final l])
            ?(int.tryParse(o) != null && int.tryParse(l) != null
                ? FileSegment(int.parse(o), int.parse(l))
                : null),
      ];
      final sizes = segments.isNotEmpty
          ? [for (final s in segments) s.length]
          : [for (final path in paths) await client.sizeOf(path)];
      final size = sizes.fold(0, (sum, s) => sum + s);
      var start = 0;
      var end = size;
      final range = RegExp(r'bytes=(\d*)-(\d*)')
          .firstMatch(request.headers.value('range') ?? '');
      final response = request.response
        ..headers.set('accept-ranges', 'bytes')
        ..headers.contentType = ContentType.parse(
          segments.isEmpty ? _type(paths.first) : 'video/mpeg',
        );
      if (range != null) {
        final from = range.group(1)!;
        final to = range.group(2)!;
        if (from.isEmpty && to.isNotEmpty) {
          // "bytes=-500" sind die letzten 500 Bytes.
          start = (size - int.parse(to)).clamp(0, size);
        } else if (from.isNotEmpty) {
          start = int.parse(from);
          if (to.isNotEmpty) end = (int.parse(to) + 1).clamp(0, size);
        }
        if (start >= size || start >= end) {
          response
            ..statusCode = HttpStatus.requestedRangeNotSatisfiable
            ..headers.set('content-range', 'bytes */$size');
          return await response.close();
        }
        response
          ..statusCode = HttpStatus.partialContent
          ..headers.set('content-range', 'bytes $start-${end - 1}/$size');
      }
      response.contentLength = end - start;
      if (request.method == 'HEAD') return await response.close();
      // Der gewünschte Bereich kann über mehrere Teile reichen.
      var offset = 0;
      for (var i = 0; i < sizes.length; i++) {
        final from = (start - offset).clamp(0, sizes[i]);
        final to = (end - offset).clamp(0, sizes[i]);
        if (to > from) {
          if (segments.isEmpty) {
            await response.addStream(client.read(paths[i], from, to));
          } else {
            final shift = segments[i].offset;
            await response.addStream(
              client.read(paths.first, shift + from, shift + to),
            );
          }
        }
        offset += sizes[i];
      }
      await response.close();
    } on Object {
      // Der Player hat aufgelegt oder das NAS ist nicht mehr erreichbar.
      try {
        await request.response.close();
      } on Object {
        // Schon geschlossen.
      }
    }
  }

  Future<void> close() async {
    await _server?.close(force: true);
    _server = null;
  }
}
