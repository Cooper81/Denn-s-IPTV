import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'remote_page.dart';

/// Webserver im Heimnetz, über den ein Handy die App steuert.
///
/// Ohne PIN geht nichts. Wer sie dreimal falsch eingibt, muss eine Minute
/// warten. Der Server läuft nur, solange der Nutzer ihn eingeschaltet hat.
class RemoteServer {
  RemoteServer({
    required this.onKey,
    required this.onText,
    String? pin,
    this.lockTime = const Duration(minutes: 1),
  }) : pin = pin ?? _newPin();

  /// Taste wie "up", "ok" oder "back". Liefert `false` bei unbekannter Taste.
  final bool Function(String key) onKey;

  /// Liefert `false`, wenn gerade kein Textfeld aktiv ist.
  final bool Function(String text) onText;
  final String pin;
  final Duration lockTime;

  HttpServer? _server;
  final _tokens = <String>{};
  int _failures = 0;
  DateTime? _lockedUntil;

  int? get port => _server?.port;

  static String _newPin() => (1000 + Random.secure().nextInt(9000)).toString();

  static String _newToken() {
    final random = Random.secure();
    return List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<void> start({int port = 0, InternetAddress? address}) async {
    _server = await HttpServer.bind(
      address ?? InternetAddress.anyIPv4,
      port,
    );
    unawaited(_server!.forEach(_handle));
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _tokens.clear();
  }

  bool _authorized(HttpRequest request) {
    final cookie = request.cookies.where((c) => c.name == 'remote').firstOrNull;
    return cookie != null && _tokens.contains(cookie.value);
  }

  Future<void> _reply(
    HttpRequest request,
    int status,
    String body, {
    String type = 'text/plain; charset=utf-8',
  }) async {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.parse(type)
      ..headers.set('cache-control', 'no-store')
      ..write(body);
    await request.response.close();
  }

  Future<Map<String, Object?>> _json(HttpRequest request) async {
    try {
      final text = await utf8.decoder.bind(request).join();
      final json = jsonDecode(text);
      return json is Map<String, Object?> ? json : const {};
    } on Object {
      return const {};
    }
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/') {
        return await _reply(request, 200, remotePage, type: 'text/html; charset=utf-8');
      }
      if (request.method != 'POST') {
        return await _reply(request, 404, 'Nicht gefunden');
      }

      if (path == '/api/login') {
        return await _login(request);
      }
      if (!_authorized(request)) {
        return await _reply(request, 401, 'Nicht angemeldet');
      }

      final body = await _json(request);
      switch (path) {
        case '/api/ping':
          return await _reply(request, 200, 'ok');
        case '/api/key':
          final key = body['key'];
          final handled = key is String && onKey(key);
          return await _reply(request, handled ? 200 : 400, handled ? 'ok' : 'Taste?');
        case '/api/text':
          final text = body['text'];
          final handled = text is String && text.length <= 500 && onText(text);
          return await _reply(request, handled ? 200 : 409, handled ? 'ok' : 'Kein Feld');
      }
      return await _reply(request, 404, 'Nicht gefunden');
    } on Object {
      try {
        await request.response.close();
      } on Object {
        // Verbindung ist schon weg.
      }
    }
  }

  Future<void> _login(HttpRequest request) async {
    final locked = _lockedUntil;
    if (locked != null && DateTime.now().isBefore(locked)) {
      return _reply(request, 429, 'Zu viele Versuche');
    }
    final body = await _json(request);
    if (body['pin'] != pin) {
      if (++_failures >= 3) {
        _failures = 0;
        _lockedUntil = DateTime.now().add(lockTime);
      }
      return _reply(request, 403, 'Falsche PIN');
    }
    _failures = 0;
    final token = _newToken();
    _tokens.add(token);
    request.response.cookies.add(
      Cookie('remote', token)
        ..httpOnly = true
        ..path = '/'
        ..sameSite = SameSite.strict,
    );
    await _reply(request, 200, 'ok');
  }
}
