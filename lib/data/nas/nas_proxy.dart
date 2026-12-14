import 'dart:async';
import 'dart:io';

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

  Future<Uri> urlFor(int serverId, String path) async {
    if (_server == null) {
      final server = _server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      unawaited(server.forEach(_handle));
    }
    // Der Name am Ende hilft dem Player bei der Dateierkennung.
    final name = path.split('/').last;
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: _server!.port,
      pathSegments: ['nas', '$serverId', name],
      queryParameters: {'p': path},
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
      _ => 'application/octet-stream',
    };
  }

  Future<void> _handle(HttpRequest request) async {
    final segments = request.uri.pathSegments;
    final path = request.uri.queryParameters['p'];
    final serverId = segments.length >= 2 && segments[0] == 'nas'
        ? int.tryParse(segments[1])
        : null;
    if (serverId == null || path == null || !path.startsWith('/')) {
      request.response.statusCode = HttpStatus.notFound;
      return request.response.close();
    }
    try {
      final client = await _clientFor(serverId);
      final size = await client.sizeOf(path);
      var start = 0;
      var end = size;
      final range = RegExp(
        r'bytes=(\d*)-(\d*)',
      ).firstMatch(request.headers.value('range') ?? '');
      final response = request.response
        ..headers.set('accept-ranges', 'bytes')
        ..headers.contentType = ContentType.parse(_type(path));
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
      await response.addStream(client.read(path, start, end));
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
