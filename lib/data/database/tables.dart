import 'package:drift/drift.dart';

/// Die Reihenfolge ist Teil des Datenbankformats, neue Werte nur anhängen.
enum MediaKind { live, movie, series, episode }

/// Das Passwort liegt nicht hier, sondern im sicheren Speicher des Systems.
class Profiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get serverUrl => text()();
  TextColumn get username => text()();
  TextColumn get status => text()();
  BoolColumn get isTrial => boolean()();
  IntColumn get activeConnections => integer()();
  IntColumn get maxConnections => integer()();
  DateTimeColumn get createdAt => dateTime().nullable()();
  DateTimeColumn get expiresAt => dateTime().nullable()();

  /// Das Profil mit dem jüngsten Wert ist das aktive, `null` heißt abgemeldet.
  DateTimeColumn get lastUsedAt => dateTime().nullable()();

  /// Steigt mit jeder Änderung der Zugangsdaten, damit die laufende Sitzung
  /// auch ein neues Passwort bemerkt.
  IntColumn get credentialsVersion =>
      integer().withDefault(const Constant(0))();
}

/// Gemeinsame Spalten aller Tabellen, die zu einem Profil gehören.
mixin ProfileOwned on Table {
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
}

/// Gemeinsame Spalten des Katalogs, der vom Server kommt.
mixin CatalogEntry on ProfileOwned {
  TextColumn get name => text()();

  /// Reihenfolge, in der der Server die Einträge liefert.
  IntColumn get position => integer()();

  /// Kennung des Abgleichs, der die Zeile zuletzt geschrieben hat. Zeilen mit
  /// anderer Kennung gibt es auf dem Server nicht mehr.
  IntColumn get syncId => integer()();
}

mixin CategorizedEntry on CatalogEntry {
  TextColumn get categoryId => text()();

  /// Name in Vergleichsform, siehe `foldForSearch`.
  TextColumn get searchName => text()();
}

@DataClassName('MediaCategory')
class Categories extends Table with ProfileOwned, CatalogEntry {
  IntColumn get kind => intEnum<MediaKind>()();
  TextColumn get categoryId => text()();

  @override
  Set<Column> get primaryKey => {profileId, kind, categoryId};
}

/// Eigene Tabelle, damit ein Abgleich diese Einstellungen nicht überschreibt.
class CategorySettings extends Table with ProfileOwned {
  IntColumn get kind => intEnum<MediaKind>()();
  TextColumn get categoryId => text()();
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();
  BoolColumn get locked => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {profileId, kind, categoryId};
}

@TableIndex(
  name: 'channels_by_category',
  columns: {#profileId, #categoryId, #position},
)
class Channels extends Table with ProfileOwned, CatalogEntry, CategorizedEntry {
  IntColumn get streamId => integer()();
  IntColumn get number => integer().nullable()();
  TextColumn get logo => text().nullable()();
  TextColumn get epgChannelId => text().nullable()();

  /// Verfügbare Catch-up-Tage, 0 ohne Archiv.
  IntColumn get archiveDays => integer()();

  @override
  Set<Column> get primaryKey => {profileId, streamId};
}

@DataClassName('Movie')
@TableIndex(
  name: 'movies_by_category',
  columns: {#profileId, #categoryId, #position},
)
@TableIndex(name: 'movies_by_added', columns: {#profileId, #addedAt})
class Movies extends Table with ProfileOwned, CatalogEntry, CategorizedEntry {
  IntColumn get streamId => integer()();
  TextColumn get extension => text()();
  TextColumn get poster => text().nullable()();
  RealColumn get rating => real().nullable()();
  DateTimeColumn get addedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {profileId, streamId};
}

@DataClassName('SeriesItem')
@TableIndex(
  name: 'series_by_category',
  columns: {#profileId, #categoryId, #position},
)
@TableIndex(name: 'series_by_updated', columns: {#profileId, #updatedAt})
class SeriesItems extends Table
    with ProfileOwned, CatalogEntry, CategorizedEntry {
  IntColumn get seriesId => integer()();
  TextColumn get cover => text().nullable()();
  RealColumn get rating => real().nullable()();
  DateTimeColumn get updatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {profileId, seriesId};
}

/// Rohantworten von `get_vod_info` und `get_series_info`.
class DetailCache extends Table with ProfileOwned {
  IntColumn get kind => intEnum<MediaKind>()();
  IntColumn get itemId => integer()();
  TextColumn get json => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {profileId, kind, itemId};
}

@TableIndex(name: 'epg_by_stop', columns: {#stop})
class EpgPrograms extends Table with ProfileOwned {
  IntColumn get streamId => integer()();
  DateTimeColumn get start => dateTime()();
  DateTimeColumn get stop => dateTime()();
  TextColumn get title => text()();
  TextColumn get description => text().nullable()();
  BoolColumn get hasArchive => boolean()();

  /// "JJJJ-MM-TT:HH-MM" in der Zeitzone des Servers, für Catch-up-Links. Als
  /// Text, weil die Datenbank Zeitpunkte sonst in die Gerätezeit umrechnet.
  TextColumn get serverStart => text().nullable()();

  @override
  Set<Column> get primaryKey => {profileId, streamId, start};
}

class SyncStates extends Table with ProfileOwned {
  IntColumn get kind => intEnum<MediaKind>()();
  DateTimeColumn get syncedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {profileId, kind};
}

class Favorites extends Table with ProfileOwned {
  IntColumn get kind => intEnum<MediaKind>()();
  IntColumn get itemId => integer()();
  DateTimeColumn get addedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {profileId, kind, itemId};
}

/// Abspielpositionen von Filmen und Folgen. Titel und Bild liegen mit in der
/// Zeile, damit "Weitersehen" ohne Serverabfrage angezeigt werden kann.
@DataClassName('WatchEntry')
@TableIndex(name: 'watch_by_time', columns: {#profileId, #watchedAt})
class WatchProgress extends Table with ProfileOwned {
  IntColumn get kind => intEnum<MediaKind>()();
  IntColumn get itemId => integer()();

  /// Nur bei Folgen gesetzt, ebenso [season] und [episode].
  IntColumn get seriesId => integer().nullable()();
  IntColumn get season => integer().nullable()();
  IntColumn get episode => integer().nullable()();
  TextColumn get title => text()();
  TextColumn get subtitle => text().nullable()();
  TextColumn get image => text().nullable()();
  TextColumn get extension => text()();
  IntColumn get positionMs => integer()();
  IntColumn get durationMs => integer()();
  BoolColumn get completed => boolean()();
  DateTimeColumn get watchedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {profileId, kind, itemId};
}

/// Einstellungen des Geräts, unabhängig vom Profil.
@DataClassName('AppSetting')
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}
