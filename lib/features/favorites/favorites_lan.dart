import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reicht eine Sicherung der Favoriten an andere Geräte im selben WLAN weiter.
///
/// Die Zwischenablage gilt nur auf dem eigenen Gerät. Deshalb gibt das Gerät,
/// auf dem kopiert wurde, die Sicherung für eine Weile frei, und die anderen
/// suchen sie beim Einspielen. Sie enthält Favoriten, Ordner und Namen, keine
/// Zugangsdaten.
class FavoritesLan {
  FavoritesLan({
    this.port = 47815,
    this.duration = const Duration(minutes: 10),
  });

  /// UDP-Port, auf dem freigebende Geräte auf Anfragen warten.
  final int port;

  /// So lange bleibt eine Sicherung freigegeben.
  final Duration duration;

  static const _question = 'DENNS-IPTV-FAVORITEN?';
  static const _answer = 'DENNS-IPTV-FAVORITEN!';
  static const _limit = 4 << 20;

  HttpServer? _server;
  RawDatagramSocket? _listener;
  Timer? _end;

  /// Gibt [text] frei. Eine frühere Freigabe endet damit.
  Future<void> share(String text) async {
    await stop();
    final server = _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    final body = utf8.encode(text);
    server.listen((request) async {
      final response = request.response;
      if (request.method == 'GET' && request.uri.path == '/favoriten') {
        response.headers.contentType = ContentType.json;
        response.add(body);
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    }, onError: (Object _) {});
    final since = DateTime.now().millisecondsSinceEpoch;
    final listener = _listener = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
    );
    listener.listen((event) {
      if (event != RawSocketEvent.read) return;
      final packet = listener.receive();
      if (packet == null || _text(packet.data) != _question) return;
      listener.send(
        utf8.encode('$_answer ${server.port} $since'),
        packet.address,
        packet.port,
      );
    }, onError: (Object _) {});
    _end = Timer(duration, () => unawaited(stop()));
  }

  Future<void> stop() async {
    _end?.cancel();
    _listener?.close();
    _listener = null;
    await _server?.close(force: true);
    _server = null;
  }

  static String _text(List<int> data) =>
      utf8.decode(data, allowMalformed: true);

  /// Sucht ein freigebendes Gerät und holt dessen Sicherung, bei mehreren die
  /// zuletzt freigegebene. `null`, wenn keines antwortet.
  Future<String?> fetch({
    Iterable<InternetAddress>? targets,
    Duration wait = const Duration(seconds: 3),
  }) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      ({InternetAddress address, int port, int since})? best;
      final own = socket;
      own.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = own.receive();
        if (packet == null) return;
        final parts = _text(packet.data).split(' ');
        if (parts.length != 3 || parts[0] != _answer) return;
        final port = int.tryParse(parts[1]);
        final since = int.tryParse(parts[2]);
        if (port == null || since == null) return;
        if (best == null || since > best!.since) {
          best = (address: packet.address, port: port, since: since);
        }
      }, onError: (Object _) {});
      final addresses = (targets ?? await _neighbours()).toList();
      final question = utf8.encode(_question);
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
      final found = best;
      return found == null ? null : await _download(found.address, found.port);
    } on Object {
      return null;
    } finally {
      socket?.close();
    }
  }

  static Future<String?> _download(InternetAddress address, int port) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.get(address.address, port, '/favoriten');
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (response.statusCode != HttpStatus.ok) return null;
      final data = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        data.addAll(chunk);
        if (data.length > _limit) return null;
      }
      return utf8.decode(data);
    } finally {
      client.close(force: true);
    }
  }

  /// Alle Adressen im eigenen Heimnetz. Manche Geräte hören nicht auf Rundrufe,
  /// deshalb wird auch jede einzeln gefragt.
  static Future<List<InternetAddress>> _neighbours() async {
    final result = <String>{'255.255.255.255'};
    for (final interface in await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    )) {
      for (final address in interface.addresses) {
        final parts = address.address.split('.');
        final first = int.parse(parts[0]);
        final second = int.parse(parts[1]);
        final home =
            first == 10 ||
            (first == 192 && second == 168) ||
            (first == 172 && second >= 16 && second < 32);
        if (!home) continue;
        final net = '${parts[0]}.${parts[1]}.${parts[2]}';
        result.addAll([for (var host = 1; host < 255; host++) '$net.$host']);
        result.add('$net.255');
      }
    }
    return [for (final text in result) InternetAddress(text)];
  }
}

final favoritesLanProvider = Provider((ref) {
  final lan = FavoritesLan();
  ref.onDispose(() => unawaited(lan.stop()));
  return lan;
});
