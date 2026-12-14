import 'dart:convert';
import 'dart:io';

import 'package:denns_iptv/data/repositories/profile_repository.dart';
import 'package:denns_iptv/data/xtream/xtream_credentials.dart';

/// Echter HTTP-Server, der sich wie ein Xtream-Panel verhält.
class FakeXtreamServer {
  FakeXtreamServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<FakeXtreamServer> start() async => FakeXtreamServer._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
  );

  final HttpServer _server;

  /// Antworten je Aktion, '' steht für die Anmeldung. Text wird unverändert
  /// gesendet, alles andere als JSON.
  final responses = <String, Object?>{
    '': {
      'user_info': {
        'auth': 1,
        'status': 'Active',
        'exp_date': '4102444800',
        'is_trial': '0',
        'active_cons': '1',
        'max_connections': '2',
        'created_at': '1700000000',
      },
    },
  };

  /// Statuscodes, die vor der eigentlichen Antwort geliefert werden.
  final failures = <int>[];
  final requests = <String>[];
  Duration delay = Duration.zero;
  int _parallel = 0;
  int maxParallel = 0;

  String get url => 'http://127.0.0.1:${_server.port}';

  XtreamCredentials get credentials =>
      XtreamCredentials(serverUrl: url, username: 'anna', password: 'geheim');

  int count(String action) => requests.where((r) => r == action).length;

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final query = request.uri.queryParameters;
    final action = query['action'] ?? '';
    requests.add(action);
    _parallel++;
    if (_parallel > maxParallel) maxParallel = _parallel;
    await Future<void>.delayed(delay);
    _parallel--;

    final response = request.response;
    if (failures.isNotEmpty) {
      response.statusCode = failures.removeAt(0);
    } else if (query['password'] != 'geheim') {
      response.write('{"user_info":{"auth":0}}');
    } else {
      final body = responses[action];
      response.add(utf8.encode(body is String ? body : jsonEncode(body)));
    }
    await response.close();
  }
}

class MemoryPasswordStore implements PasswordStore {
  final values = <int, String>{};
  bool failing = false;

  @override
  Future<String?> read(int profileId) async => values[profileId];

  @override
  Future<void> write(int profileId, String password) async {
    if (failing) throw StateError('Speicher gesperrt');
    values[profileId] = password;
  }

  @override
  Future<void> delete(int profileId) async => values.remove(profileId);
}
