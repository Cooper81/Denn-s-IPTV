import 'dart:convert';

import '../repositories/profile_repository.dart';
import '../repositories/settings_repository.dart';

/// Ein NAS oder PC im Heimnetz, der Dateien per SMB freigibt.
class NasServer {
  const NasServer({
    required this.id,
    required this.name,
    required this.host,
    required this.username,
    this.share = '',
  });

  final int id;
  final String name;
  final String host;
  final String username;

  /// Freigabe, in der gestartet wird. Leer zeigt alle Freigaben.
  final String share;

  /// Passwörter liegen im sicheren Speicher, unter einer negativen Kennung, um
  /// nicht mit Profilen zu kollidieren.
  int get passwordId => -id;

  NasServer copyWith({
    String? name,
    String? host,
    String? username,
    String? share,
  }) => NasServer(
    id: id,
    name: name ?? this.name,
    host: host ?? this.host,
    username: username ?? this.username,
    share: share ?? this.share,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'username': username,
    'share': share,
  };

  static NasServer? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final host = json['host'];
    if (id is! int || name is! String || host is! String || host.isEmpty) {
      return null;
    }
    return NasServer(
      id: id,
      name: name,
      host: host,
      username: json['username'] as String? ?? '',
      share: json['share'] as String? ?? '',
    );
  }
}

class NasRepository {
  NasRepository(this._settings, this._passwords);

  static const _key = 'nas.servers';

  final SettingsRepository _settings;
  final PasswordStore _passwords;

  Future<List<NasServer>> read() async {
    final text = (await _settings.readAll())[_key];
    if (text == null) return const [];
    try {
      final json = jsonDecode(text);
      return [
        if (json is List)
          for (final item in json) ?NasServer.fromJson(item),
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> _write(List<NasServer> servers) => _settings.write(
    _key,
    servers.isEmpty
        ? null
        : jsonEncode([for (final s in servers) s.toJson()]),
  );

  /// Speichert einen neuen oder geänderten Server. Ein leeres [password]
  /// lässt das vorhandene unverändert.
  Future<NasServer> save(NasServer server, {String password = ''}) async {
    final servers = await read();
    var saved = server;
    if (server.id == 0) {
      final next = servers.fold(0, (m, s) => s.id > m ? s.id : m) + 1;
      saved = NasServer(
        id: next,
        name: server.name,
        host: server.host,
        username: server.username,
        share: server.share,
      );
      await _write([...servers, saved]);
    } else {
      await _write([
        for (final s in servers) s.id == server.id ? server : s,
      ]);
    }
    if (password.isNotEmpty) {
      await _passwords.write(saved.passwordId, password);
    }
    return saved;
  }

  Future<String> passwordOf(NasServer server) async =>
      await _passwords.read(server.passwordId) ?? '';

  Future<void> delete(NasServer server) async {
    await _passwords.delete(server.passwordId);
    await _write([
      for (final s in await read())
        if (s.id != server.id) s,
    ]);
  }
}
