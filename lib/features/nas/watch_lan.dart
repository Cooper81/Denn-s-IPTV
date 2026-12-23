// Gleicht den Seh-Verlauf direkt zwischen Geräten im WLAN ab, wenn es kein NAS
// gibt. Jedes Gerät, auf dem die App läuft, antwortet auf Anfragen anderer
// Geräte mit demselben Profilnamen und demselben Konto. Der Austausch ist
// durch das Passwort des Kontos gesichert: Wer es nicht kennt, bekommt keine
// Antwort.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../data/repositories/user_data_repository.dart';
import '../favorites/favorites_lan.dart';
import 'watch_sync.dart';

/// Wer gerade abgleicht: Profil, Geheimnis und Verlauf.
class WatchLanContext {
  const WatchLanContext({
    required this.key,
    required this.secret,
    required this.data,
  });

  /// Profilname und Konto, siehe [WatchHistorySync.fileName].
  final String key;

  /// Das Passwort des Kontos, das alle Geräte desselben Profils kennen.
  final String secret;
  final UserDataRepository data;
}

String _mac(String secret, String message) =>
    Hmac(sha256, utf8.encode(secret)).convert(utf8.encode(message)).toString();

String _random() {
  final random = Random.secure();
  return List.generate(
    8,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class WatchLan {
  WatchLan(
    this._context, {
    this.port = 47816,
    this.window = const Duration(minutes: 2),
  });

  final Future<WatchLanContext?> Function() _context;

  /// UDP-Port, auf dem Geräte auf Anfragen warten.
  final int port;

  /// So alt darf eine Anfrage höchstens sein, damit sie niemand wiederholt.
  final Duration window;

  final String _id = _random();
  RawDatagramSocket? _socket;
  HttpServer? _server;
  bool _starting = false;

  static const _limit = 8 << 20;

  /// Beginnt zu antworten. Schlägt das fehl, etwa weil der Port belegt ist,
  /// läuft die App ohne.
  Future<void> start() async {
    if (_socket != null || _starting) return;
    _starting = true;
    try {
      final server = _server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        0,
      );
      server.listen(
        (request) => unawaited(_serve(request)),
        onError: (Object _) {},
      );
      final socket = _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = socket.receive();
        if (packet != null) unawaited(_answer(socket, packet));
      }, onError: (Object _) {});
    } on Object {
      await stop();
    } finally {
      _starting = false;
    }
  }

  Future<void> stop() async {
    _socket?.close();
    _socket = null;
    await _server?.close(force: true);
    _server = null;
  }

  bool _fresh(String nonce) {
    final time = int.tryParse(nonce.split('-').first);
    if (time == null) return false;
    return (DateTime.now().millisecondsSinceEpoch - time).abs() <
        window.inMilliseconds;
  }

  Future<void> _answer(RawDatagramSocket socket, Datagram packet) async {
    try {
      final parts = utf8.decode(packet.data, allowMalformed: true).split(' ');
      if (parts.length != 6 || parts[0] != 'V1' || parts[1] != 'q') return;
      final (asker, key, nonce, mac) = (parts[2], parts[3], parts[4], parts[5]);
      if (asker == _id) return;
      final context = await _context();
      final server = _server;
      if (context == null || server == null || context.key != key) return;
      if (!_fresh(nonce) ||
          mac != _mac(context.secret, 'q $asker $key $nonce')) {
        return;
      }
      final answer = _mac(context.secret, 'a $asker $nonce ${server.port}');
      socket.send(
        utf8.encode('V1 a $_id ${server.port} $answer'),
        packet.address,
        packet.port,
      );
    } on Object {
      // Fremde oder kaputte Pakete werden ignoriert.
    }
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      final parts = request.uri.pathSegments;
      final context = await _context();
      if (context == null ||
          parts.length != 3 ||
          parts[0] != 'verlauf' ||
          !_fresh(parts[1]) ||
          parts[2] != _mac(context.secret, 'h ${request.method} ${parts[1]}')) {
        response.statusCode = HttpStatus.forbidden;
      } else if (request.method == 'GET') {
        response.headers.contentType = ContentType.json;
        response.write(
          WatchHistorySync.encode(await context.data.allProgress()),
        );
      } else if (request.method == 'POST') {
        final body = await utf8.decoder.bind(request).join();
        if (body.length > _limit) {
          response.statusCode = HttpStatus.requestEntityTooLarge;
        } else {
          await WatchHistorySync(context.data)
              .merge(WatchHistorySync.decode(body, context.data.profileId));
          response.statusCode = HttpStatus.noContent;
        }
      } else {
        response.statusCode = HttpStatus.methodNotAllowed;
      }
    } on Object {
      response.statusCode = HttpStatus.internalServerError;
    }
    await response.close();
  }

  /// Fragt im WLAN nach Geräten mit demselben Profil und gleicht mit ihnen ab.
  /// `true`, wenn hier etwas dazukam.
  Future<bool> sync({
    Iterable<InternetAddress>? targets,
    Duration wait = const Duration(seconds: 3),
  }) async {
    final context = await _context();
    if (context == null) return false;
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final nonce = '${DateTime.now().millisecondsSinceEpoch}-${_random()}';
      final peers = <String, ({InternetAddress address, int port})>{};
      final own = socket;
      own.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = own.receive();
        if (packet == null) return;
        final parts = utf8.decode(packet.data, allowMalformed: true).split(' ');
        if (parts.length != 5 || parts[0] != 'V1' || parts[1] != 'a') return;
        final answered = int.tryParse(parts[3]);
        if (answered == null || parts[2] == _id) return;
        if (parts[4] != _mac(context.secret, 'a $_id $nonce $answered')) return;
        peers['${packet.address.address}:$answered'] = (
          address: packet.address,
          port: answered,
        );
      }, onError: (Object _) {});
      final question = utf8.encode(
        'V1 q $_id ${context.key} $nonce '
        '${_mac(context.secret, 'q $_id ${context.key} $nonce')}',
      );
      final addresses = (targets ?? await FavoritesLan.neighbours()).toList();
      for (var i = 0; i < addresses.length; i++) {
        try {
          own.send(question, addresses[i], port);
        } on SocketException {
          // Diese Adresse ist nicht erreichbar.
        }
        // In Häppchen, sonst verwirft das Netz Pakete.
        if (i % 32 == 31) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }
      await Future<void>.delayed(wait);
      var changed = false;
      for (final peer in peers.values.take(5)) {
        changed = await _exchange(context, peer, nonce) || changed;
      }
      return changed;
    } on Object {
      return false;
    } finally {
      socket?.close();
    }
  }

  Future<bool> _exchange(
    WatchLanContext context,
    ({InternetAddress address, int port}) peer,
    String nonce,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      Future<HttpClientRequest> open(String method) => client.openUrl(
        method,
        Uri(
          scheme: 'http',
          host: peer.address.address,
          port: peer.port,
          pathSegments: [
            'verlauf',
            nonce,
            _mac(context.secret, 'h $method $nonce'),
          ],
        ),
      );
      final get = await (await open('GET'))
          .close()
          .timeout(const Duration(seconds: 10));
      if (get.statusCode != HttpStatus.ok) return false;
      final body = await utf8.decoder.bind(get).join();
      if (body.length > _limit) return false;
      final result = await WatchHistorySync(context.data)
          .merge(WatchHistorySync.decode(body, context.data.profileId));
      if (result.toSend.isNotEmpty) {
        final post = await open('POST');
        post.write(WatchHistorySync.encode(result.toSend));
        await (await post.close()).drain<void>();
      }
      return result.applied > 0;
    } on Object {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
