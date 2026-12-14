import 'package:drift/drift.dart';

import '../../core/utils/search_text.dart';
import '../database/app_database.dart';
import '../xtream/xtream_client.dart';
import '../xtream/xtream_credentials.dart';
import '../xtream/xtream_models.dart';

/// Gleicht Sender, Filme und Serien eines Profils mit dem Server ab.
///
/// Laden, Parsen und Schreiben laufen in einem eigenen Isolate. Geschrieben
/// wird in kleinen Paketen statt in einer großen Transaktion, damit die
/// Oberfläche währenddessen weiter aus der Datenbank lesen kann.
class CatalogSync {
  CatalogSync(this._db);

  /// Reihenfolge für einen vollständigen Abgleich. Nacheinander statt parallel,
  /// damit immer nur eine große Liste im Arbeitsspeicher liegt.
  static const kinds = [MediaKind.live, MediaKind.movie, MediaKind.series];

  final AppDatabase _db;
  final _running = <(int, MediaKind), Future<void>>{};

  /// Läuft derselbe Abgleich bereits, wird auf ihn gewartet.
  Future<void> sync(
    int profileId,
    XtreamCredentials credentials,
    MediaKind kind,
  ) {
    final key = (profileId, kind);
    return _running[key] ??= _runInIsolate(_db, profileId, credentials, kind)
        .whenComplete(() {
          _running.remove(key);
        });
  }

  Future<bool> isStale(
    int profileId,
    MediaKind kind, {
    Duration maxAge = const Duration(hours: 12),
  }) async {
    final state =
        await (_db.select(_db.syncStates)..where(
              (s) => s.profileId.equals(profileId) & s.kind.equalsValue(kind),
            ))
            .getSingleOrNull();
    // abs(): Eine zurückgestellte Uhr darf den Abgleich nicht sperren.
    return state == null ||
        DateTime.now().difference(state.syncedAt).abs() > maxAge;
  }

  // Statisch, damit die Closure nur übertragbare Werte einfängt.
  static Future<void> _runInIsolate(
    AppDatabase db,
    int profileId,
    XtreamCredentials credentials,
    MediaKind kind,
  ) => db.computeWithDatabase(
    connect: AppDatabase.new,
    computation: (db) async {
      final client = XtreamClient(credentials);
      try {
        await _CatalogWriter(db, profileId, kind).run(client);
      } finally {
        client.close();
      }
    },
  );
}

class _CatalogWriter {
  _CatalogWriter(this.db, this.profileId, this.kind);

  static const _chunkSize = 1000;

  final AppDatabase db;
  final int profileId;
  final MediaKind kind;
  final int syncId = DateTime.now().microsecondsSinceEpoch;

  /// Lädt erst alles und schreibt dann: Ein Netzwerkfehler lässt den bisherigen
  /// Katalog unangetastet.
  Future<void> run(XtreamClient client) async {
    switch (kind) {
      case MediaKind.live:
        final categories = await client.liveCategories();
        final items = await client.channels();
        await _writeCategories(categories);
        await _replace(db.channels, items, _channel);
      case MediaKind.movie:
        final categories = await client.movieCategories();
        final items = await client.movies();
        await _writeCategories(categories);
        await _replace(db.movies, items, _movie);
      case MediaKind.series:
        final categories = await client.seriesCategories();
        final items = await client.series();
        await _writeCategories(categories);
        await _replace(db.seriesItems, items, _series);
      case MediaKind.episode:
        throw ArgumentError.value(kind, 'kind', 'hat keinen eigenen Katalog');
    }
    await db
        .into(db.syncStates)
        .insertOnConflictUpdate(
          SyncStatesCompanion.insert(
            profileId: profileId,
            kind: kind,
            syncedAt: DateTime.now(),
          ),
        );
  }

  Future<void> _writeCategories(List<XtreamCategory> categories) async {
    await _upsert(
      db.categories,
      categories,
      (category, position) => CategoriesCompanion.insert(
        profileId: profileId,
        name: category.name,
        position: position,
        syncId: syncId,
        kind: kind,
        categoryId: category.id,
      ),
    );
    await (db.delete(db.categories)..where(
          (c) =>
              c.profileId.equals(profileId) &
              c.kind.equalsValue(kind) &
              c.syncId.equals(syncId).not(),
        ))
        .go();
  }

  Future<void> _replace<T extends Table, D, I>(
    TableInfo<T, D> table,
    List<I> items,
    Insertable<D> Function(I item, int position) toRow,
  ) async {
    await _upsert(table, items, toRow);
    await db.customUpdate(
      'DELETE FROM ${table.actualTableName} '
      'WHERE profile_id = ? AND sync_id <> ?',
      variables: [Variable(profileId), Variable(syncId)],
      updates: {table},
      updateKind: UpdateKind.delete,
    );
  }

  Future<void> _upsert<T extends Table, D, I>(
    TableInfo<T, D> table,
    List<I> items,
    Insertable<D> Function(I item, int position) toRow,
  ) async {
    for (var start = 0; start < items.length; start += _chunkSize) {
      final chunk = items.skip(start).take(_chunkSize).indexed;
      await db.batch(
        (batch) => batch.insertAllOnConflictUpdate(table, [
          for (final (index, item) in chunk) toRow(item, start + index),
        ]),
      );
    }
  }

  ChannelsCompanion _channel(XtreamChannel item, int position) =>
      ChannelsCompanion.insert(
        profileId: profileId,
        name: item.name,
        position: position,
        syncId: syncId,
        categoryId: item.categoryId,
        searchName: foldForSearch(item.name),
        streamId: item.id,
        number: Value(item.number),
        logo: Value(item.logo),
        epgChannelId: Value(item.epgChannelId),
        archiveDays: item.archiveDays,
      );

  MoviesCompanion _movie(XtreamMovie item, int position) =>
      MoviesCompanion.insert(
        profileId: profileId,
        name: item.name,
        position: position,
        syncId: syncId,
        categoryId: item.categoryId,
        searchName: foldForSearch(item.name),
        streamId: item.id,
        extension: item.extension,
        poster: Value(item.poster),
        rating: Value(item.rating),
        addedAt: Value(item.addedAt),
      );

  SeriesItemsCompanion _series(XtreamSeries item, int position) =>
      SeriesItemsCompanion.insert(
        profileId: profileId,
        name: item.name,
        position: position,
        syncId: syncId,
        categoryId: item.categoryId,
        searchName: foldForSearch(item.name),
        seriesId: item.id,
        cover: Value(item.cover),
        rating: Value(item.rating),
        updatedAt: Value(item.updatedAt),
      );
}
