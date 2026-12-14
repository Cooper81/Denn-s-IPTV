import 'package:drift/drift.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../database/app_database.dart';
import '../xtream/xtream_client.dart';
import '../xtream/xtream_credentials.dart';
import '../xtream/xtream_exception.dart';
import '../xtream/xtream_models.dart';

/// Ablage der Passwörter, getrennt von der Datenbank.
abstract interface class PasswordStore {
  Future<String?> read(int profileId);
  Future<void> write(int profileId, String password);
  Future<void> delete(int profileId);
}

class SecurePasswordStore implements PasswordStore {
  const SecurePasswordStore([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  static String _key(int profileId) => 'profile_password_$profileId';

  @override
  Future<String?> read(int profileId) => _storage.read(key: _key(profileId));

  @override
  Future<void> write(int profileId, String password) =>
      _storage.write(key: _key(profileId), value: password);

  @override
  Future<void> delete(int profileId) => _storage.delete(key: _key(profileId));
}

extension ProfileAccount on Profile {
  bool get isExpired => expiresAt?.isBefore(DateTime.now()) ?? false;

  bool get isUsable => !isExpired && status.toLowerCase() == 'active';
}

class ProfileRepository {
  ProfileRepository(this._db, this._passwords);

  final AppDatabase _db;
  final PasswordStore _passwords;

  Stream<List<Profile>> watchAll() =>
      (_db.select(_db.profiles)..orderBy([
            (p) => OrderingTerm.asc(p.name.lower()),
            (p) => OrderingTerm.asc(p.id),
          ]))
          .watch();

  Stream<Profile?> watchActive() =>
      (_db.select(_db.profiles)
            ..where((p) => p.lastUsedAt.isNotNull())
            ..orderBy([(p) => OrderingTerm.desc(p.lastUsedAt)])
            ..limit(1))
          .watchSingleOrNull();

  /// Meldet sich am Server an und speichert das Profil erst bei Erfolg. Das
  /// neue Profil ist danach aktiv.
  Future<int> add({
    required String name,
    required XtreamCredentials credentials,
  }) async {
    final account = await _authenticate(credentials);
    final id = await _db
        .into(_db.profiles)
        .insert(
          ProfilesCompanion.insert(
            name: _displayName(name, credentials),
            serverUrl: credentials.serverUrl,
            username: credentials.username,
            status: account.status,
            isTrial: account.isTrial,
            activeConnections: account.activeConnections,
            maxConnections: account.maxConnections,
            createdAt: Value(account.createdAt),
            expiresAt: Value(account.expiresAt),
          ),
        );
    try {
      await _passwords.write(id, credentials.password);
    } catch (_) {
      await _deleteRow(id);
      rethrow;
    }
    await activate(id);
    return id;
  }

  /// Ändert Name und Zugangsdaten.
  ///
  /// Favoriten und Abspielpositionen bleiben auch bei neuer Server-Adresse
  /// erhalten, denn Anbieter ziehen oft nur um. Nur der Zwischenspeicher gilt
  /// dann als veraltet, der nächste Abgleich ersetzt den Katalog.
  Future<void> update(
    Profile profile, {
    required String name,
    required XtreamCredentials credentials,
  }) async {
    final account = await _authenticate(credentials);
    await _passwords.write(profile.id, credentials.password);
    await _db.transaction(() async {
      if (credentials.serverUrl != profile.serverUrl ||
          credentials.username != profile.username) {
        await (_db.delete(
          _db.syncStates,
        )..where((t) => t.profileId.equals(profile.id))).go();
        await (_db.delete(
          _db.detailCache,
        )..where((t) => t.profileId.equals(profile.id))).go();
        await (_db.delete(
          _db.epgPrograms,
        )..where((t) => t.profileId.equals(profile.id))).go();
      }
      await _write(
        profile.id,
        _accountColumns(account).copyWith(
          name: Value(_displayName(name, credentials)),
          serverUrl: Value(credentials.serverUrl),
          username: Value(credentials.username),
          credentialsVersion: Value(profile.credentialsVersion + 1),
        ),
      );
    });
  }

  /// Aktualisiert Status, Ablaufdatum und Verbindungen.
  Future<void> refreshAccount(Profile profile) async {
    final account = await _authenticate(await credentialsOf(profile));
    await _write(profile.id, _accountColumns(account));
  }

  /// Macht das Profil zum einzigen aktiven.
  Future<void> activate(int profileId) => _db.transaction(() async {
    await signOut();
    await _write(
      profileId,
      ProfilesCompanion(lastUsedAt: Value(DateTime.now())),
    );
  });

  /// Zurück zur Profilauswahl, Profile und Katalog bleiben erhalten.
  Future<void> signOut() => _db
      .update(_db.profiles)
      .write(const ProfilesCompanion(lastUsedAt: Value(null)));

  /// Löscht das Profil samt Katalog, Favoriten und Abspielpositionen.
  Future<void> delete(int profileId) async {
    await _passwords.delete(profileId);
    await _deleteRow(profileId);
  }

  /// Wirft [XtreamError.unauthorized], wenn kein Passwort mehr hinterlegt ist,
  /// etwa nach dem Übertragen der App-Daten auf ein anderes Gerät.
  Future<XtreamCredentials> credentialsOf(Profile profile) async {
    final password = await _passwords.read(profile.id);
    if (password == null) {
      throw const XtreamException(XtreamError.unauthorized);
    }
    return XtreamCredentials(
      serverUrl: profile.serverUrl,
      username: profile.username,
      password: password,
    );
  }

  Future<XtreamAccount> _authenticate(XtreamCredentials credentials) async {
    final client = XtreamClient(credentials);
    try {
      return await client.authenticate();
    } finally {
      client.close();
    }
  }

  static String _displayName(String name, XtreamCredentials credentials) =>
      name.trim().isEmpty ? credentials.username : name.trim();

  static ProfilesCompanion _accountColumns(XtreamAccount account) =>
      ProfilesCompanion(
        status: Value(account.status),
        isTrial: Value(account.isTrial),
        activeConnections: Value(account.activeConnections),
        maxConnections: Value(account.maxConnections),
        createdAt: Value(account.createdAt),
        expiresAt: Value(account.expiresAt),
      );

  Future<void> _write(int id, ProfilesCompanion values) =>
      (_db.update(_db.profiles)..where((p) => p.id.equals(id))).write(values);

  Future<void> _deleteRow(int id) =>
      (_db.delete(_db.profiles)..where((p) => p.id.equals(id))).go();
}
