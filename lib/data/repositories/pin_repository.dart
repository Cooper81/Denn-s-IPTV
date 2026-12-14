import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'settings_repository.dart';

/// PIN für gesperrte Kategorien, gilt für alle Profile des Geräts.
///
/// Gespeichert wird nur ein Prüfwert. Er hält Mitnutzer ab, schützt aber nicht
/// vor jemandem mit Zugriff auf die Datenbank: Vier Ziffern lassen sich immer
/// durchprobieren.
class PinRepository {
  PinRepository(this._db) : _settings = SettingsRepository(_db);

  static const length = 4;
  static const _key = 'parental.pin';

  final AppDatabase _db;
  final SettingsRepository _settings;

  Future<String?> _stored() async => (await _settings.readAll())[_key];

  Future<bool> get isSet async => await _stored() != null;

  Future<bool> verify(String pin) async {
    final stored = await _stored();
    return stored != null && stored == _hash(stored.split(':').first, pin);
  }

  Future<void> set(String pin) {
    final random = Random.secure();
    final salt = base64Url.encode([
      for (var i = 0; i < 16; i++) random.nextInt(256),
    ]);
    return _settings.write(_key, _hash(salt, pin));
  }

  /// Ohne PIN könnte niemand mehr gesperrte Kategorien öffnen, deshalb werden
  /// sie dabei freigegeben.
  Future<void> remove() => _db.transaction(() async {
    await _db
        .update(_db.categorySettings)
        .write(const CategorySettingsCompanion(locked: Value(false)));
    await _settings.write(_key, null);
  });

  static String _hash(String salt, String pin) {
    List<int> bytes = utf8.encode('$salt:$pin');
    for (var i = 0; i < 2000; i++) {
      bytes = sha256.convert(bytes).bytes;
    }
    return '$salt:${base64Url.encode(bytes)}';
  }
}
