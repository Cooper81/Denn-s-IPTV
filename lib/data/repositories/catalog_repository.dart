import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/utils/json_read.dart';
import '../../core/utils/search_text.dart';
import '../database/app_database.dart';
import '../database/tables.dart';
import '../xtream/xtream_client.dart';
import '../xtream/xtream_exception.dart';
import '../xtream/xtream_models.dart';

enum CatalogSort { server, name, newest, rating }

class CategoryEntry {
  const CategoryEntry({
    required this.id,
    required this.name,
    required this.count,
    required this.hidden,
    required this.locked,
  });

  final String id;
  final String name;
  final int count;
  final bool hidden;
  final bool locked;
}

class SearchResults {
  const SearchResults({
    this.channels = const [],
    this.movies = const [],
    this.series = const [],
  });

  final List<Channel> channels;
  final List<Movie> movies;
  final List<SeriesItem> series;

  bool get isEmpty => channels.isEmpty && movies.isEmpty && series.isEmpty;
}

/// Liest den lokal gespeicherten Katalog eines Profils.
///
/// Ohne Kategorie liefern die Abfragen nur Einträge aus Kategorien, die weder
/// ausgeblendet noch gesperrt sind. Wer eine Kategorie ausdrücklich angibt, hat
/// den PIN-Schutz vorher selbst geprüft.
class CatalogRepository {
  CatalogRepository(this._db, this._client, this.profileId);

  final AppDatabase _db;
  final XtreamClient _client;
  final int profileId;

  /// Kategorien in Serverreihenfolge, ausgeblendete nur auf Wunsch.
  Future<List<CategoryEntry>> categories(
    MediaKind kind, {
    bool includeHidden = false,
  }) async {
    final categories = _db.categories;
    final settings = _db.categorySettings;
    final query =
        _db.select(categories).join([
            leftOuterJoin(
              settings,
              settings.profileId.equalsExp(categories.profileId) &
                  settings.kind.equalsExp(categories.kind) &
                  settings.categoryId.equalsExp(categories.categoryId),
            ),
          ])
          ..where(
            categories.profileId.equals(profileId) &
                categories.kind.equalsValue(kind),
          )
          ..orderBy([OrderingTerm.asc(categories.position)]);
    final (rows, counts) = await (query.get(), _countByCategory(kind)).wait;

    final result = <CategoryEntry>[];
    for (final row in rows) {
      final category = row.readTable(categories);
      final setting = row.readTableOrNull(settings);
      final hidden = setting?.hidden ?? false;
      if (hidden && !includeHidden) continue;
      result.add(
        CategoryEntry(
          id: category.categoryId,
          name: category.name,
          count: counts[category.categoryId] ?? 0,
          hidden: hidden,
          locked: setting?.locked ?? false,
        ),
      );
    }
    return result;
  }

  /// Anzahl aller gespeicherten Einträge eines Bereichs.
  Future<int> count(MediaKind kind) async =>
      (await _countByCategory(kind)).values.fold<int>(0, (a, b) => a + b);

  Future<Map<String, int>> _countByCategory(MediaKind kind) {
    final TableInfo<Table, Object?> table = switch (kind) {
      MediaKind.live => _db.channels,
      MediaKind.movie => _db.movies,
      MediaKind.series => _db.seriesItems,
      MediaKind.episode => throw ArgumentError.value(kind, 'kind'),
    };
    return _db
        .customSelect(
          'SELECT category_id, COUNT(*) AS amount '
          'FROM ${table.actualTableName} '
          'WHERE profile_id = ? GROUP BY category_id',
          variables: [Variable(profileId)],
          readsFrom: {table},
        )
        .get()
        .then(
          (rows) => {
            for (final row in rows)
              row.read<String>('category_id'): row.read<int>('amount'),
          },
        );
  }

  /// Nicht angegebene Werte bleiben unverändert.
  Future<void> setCategory(
    MediaKind kind,
    String categoryId, {
    bool? hidden,
    bool? locked,
  }) => _db
      .into(_db.categorySettings)
      .insertOnConflictUpdate(
        CategorySettingsCompanion.insert(
          profileId: profileId,
          kind: kind,
          categoryId: categoryId,
          hidden: Value.absentIfNull(hidden),
          locked: Value.absentIfNull(locked),
        ),
      );

  /// Wie [setCategory] für viele Kategorien auf einmal.
  Future<void> hideCategories(
    MediaKind kind,
    Iterable<String> categoryIds, {
    required bool hidden,
  }) => _db.batch((batch) {
    batch.insertAllOnConflictUpdate(_db.categorySettings, [
      for (final id in categoryIds)
        CategorySettingsCompanion.insert(
          profileId: profileId,
          kind: kind,
          categoryId: id,
          hidden: Value(hidden),
        ),
    ]);
  });

  /// Meldet jede Änderung an ausgeblendeten oder gesperrten Kategorien.
  Stream<void> get categoryChanges =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.categorySettings));

  /// [ids] beschränkt die Auswahl, zum Beispiel auf Favoriten.
  /// Kennung und Name aller Einträge eines Bereichs, auch aus ausgeblendeten
  /// und gesperrten Kategorien. Für die Sicherung der Favoriten.
  Future<Map<int, String>> names(MediaKind kind) async {
    Future<Map<int, String>> read(
      TableInfo<Table, Object?> table,
      Column<int> id,
      Column<String> name,
      Column<int> profile,
    ) async {
      final query = _db.selectOnly(table)
        ..addColumns([id, name])
        ..where(profile.equals(profileId));
      return {
        for (final row in await query.get()) row.read(id)!: row.read(name)!,
      };
    }

    final channels = _db.channels;
    final movies = _db.movies;
    final series = _db.seriesItems;
    return switch (kind) {
      MediaKind.live => read(
        channels,
        channels.streamId,
        channels.name,
        channels.profileId,
      ),
      MediaKind.movie => read(
        movies,
        movies.streamId,
        movies.name,
        movies.profileId,
      ),
      MediaKind.series => read(
        series,
        series.seriesId,
        series.name,
        series.profileId,
      ),
      _ => Future.value(const <int, String>{}),
    };
  }

  Future<List<Channel>> channels({
    Iterable<int>? ids,
    String? categoryId,
    CatalogSort sort = CatalogSort.server,
    int? limit,
    int offset = 0,
  }) => _fetch(
    ids == null
        ? _db.select(_db.channels)
        : (_db.select(_db.channels)..where((t) => t.streamId.isIn(ids))),
    MediaKind.live,
    categoryId: categoryId,
    orderBy: _order(sort),
    limit: limit,
    offset: offset,
  );

  Future<List<Movie>> movies({
    Iterable<int>? ids,
    String? categoryId,
    CatalogSort sort = CatalogSort.server,
    int? limit,
    int offset = 0,
  }) => _fetch(
    ids == null
        ? _db.select(_db.movies)
        : (_db.select(_db.movies)..where((t) => t.streamId.isIn(ids))),
    MediaKind.movie,
    categoryId: categoryId,
    orderBy: _order(
      sort,
      date: ($MoviesTable t) => t.addedAt,
      rating: ($MoviesTable t) => t.rating,
    ),
    limit: limit,
    offset: offset,
  );

  Future<List<SeriesItem>> series({
    Iterable<int>? ids,
    String? categoryId,
    CatalogSort sort = CatalogSort.server,
    int? limit,
    int offset = 0,
  }) => _fetch(
    ids == null
        ? _db.select(_db.seriesItems)
        : (_db.select(_db.seriesItems)..where((t) => t.seriesId.isIn(ids))),
    MediaKind.series,
    categoryId: categoryId,
    orderBy: _order(
      sort,
      date: ($SeriesItemsTable t) => t.updatedAt,
      rating: ($SeriesItemsTable t) => t.rating,
    ),
    limit: limit,
    offset: offset,
  );

  /// Durchsucht alle Bereiche. Alle Wörter müssen vorkommen, Reihenfolge,
  /// Großschreibung und Akzente sind egal.
  Future<SearchResults> search(String query, {int limitPerKind = 50}) async {
    final words = foldForSearch(query)
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return const SearchResults();

    // instr statt LIKE: "%" und "_" in der Eingabe bleiben normale Zeichen.
    Expression<int> positionOf(CategorizedEntry table, String word) =>
        FunctionCallExpression('instr', [table.searchName, Variable(word)]);

    Future<List<D>> find<T extends CategorizedEntry, D>(
      SimpleSelectStatement<T, D> select,
      MediaKind kind,
    ) {
      for (final word in words) {
        select.where((t) => positionOf(t, word).isBiggerThanValue(0));
      }
      return _fetch(
        select,
        kind,
        orderBy: [
          // Treffer weit vorn im Namen zuerst.
          (T t) => OrderingTerm.asc(positionOf(t, words.first)),
          (T t) => OrderingTerm.asc(t.searchName),
        ],
        limit: limitPerKind,
      );
    }

    final (channels, movies, series) = await (
      find(_db.select(_db.channels), MediaKind.live),
      find(_db.select(_db.movies), MediaKind.movie),
      find(_db.select(_db.seriesItems), MediaKind.series),
    ).wait;
    return SearchResults(channels: channels, movies: movies, series: series);
  }

  Future<XtreamMovieDetails> movieDetails(int streamId) async =>
      XtreamMovieDetails.fromJson(
        await _details(
          MediaKind.movie,
          streamId,
          maxAge: const Duration(days: 7),
          fetch: _client.movieInfo,
        ),
      );

  Future<XtreamSeriesDetails> seriesDetails(int seriesId) async =>
      XtreamSeriesDetails.fromJson(
        await _details(
          MediaKind.series,
          seriesId,
          maxAge: const Duration(hours: 6),
          fetch: _client.seriesInfo,
        ),
      );

  /// Frisch aus dem Cache, sonst vom Server. Ist der Server nicht erreichbar,
  /// ist ein veralteter Stand besser als gar keiner.
  Future<Map<String, dynamic>> _details(
    MediaKind kind,
    int itemId, {
    required Duration maxAge,
    required Future<Map<String, dynamic>> Function(int) fetch,
  }) async {
    final cached =
        await (_db.select(_db.detailCache)..where(
              (d) =>
                  d.profileId.equals(profileId) &
                  d.kind.equalsValue(kind) &
                  d.itemId.equals(itemId),
            ))
            .getSingleOrNull();
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt).abs() < maxAge) {
      return readMap(jsonDecode(cached.json));
    }

    final Map<String, dynamic> json;
    try {
      json = await fetch(itemId);
    } on XtreamException {
      if (cached == null) rethrow;
      return readMap(jsonDecode(cached.json));
    }
    if (json.isNotEmpty) {
      await _db
          .into(_db.detailCache)
          .insertOnConflictUpdate(
            DetailCacheCompanion.insert(
              profileId: profileId,
              kind: kind,
              itemId: itemId,
              json: jsonEncode(json),
              fetchedAt: DateTime.now(),
            ),
          );
    }
    return json;
  }

  /// Sender haben weder Datum noch Bewertung, dort gilt die Serverreihenfolge.
  static List<OrderingTerm Function(T)> _order<T extends CategorizedEntry>(
    CatalogSort sort, {
    Expression<DateTime> Function(T)? date,
    Expression<double> Function(T)? rating,
  }) => [
    ...switch (sort) {
      CatalogSort.server => const [],
      CatalogSort.name => [(t) => OrderingTerm.asc(t.searchName)],
      CatalogSort.newest => [
        if (date != null) (t) => OrderingTerm.desc(date(t)),
      ],
      CatalogSort.rating => [
        if (rating != null) (t) => OrderingTerm.desc(rating(t)),
      ],
    },
    (t) => OrderingTerm.asc(t.position),
  ];

  Future<List<D>> _fetch<T extends CategorizedEntry, D>(
    SimpleSelectStatement<T, D> select,
    MediaKind kind, {
    required List<OrderingTerm Function(T)> orderBy,
    String? categoryId,
    int? limit,
    int offset = 0,
  }) {
    select.where((t) => t.profileId.equals(profileId));
    if (categoryId != null) {
      select.where((t) => t.categoryId.equals(categoryId));
    } else {
      final settings = _db.categorySettings;
      final blocked = _db.selectOnly(settings)
        ..addColumns([settings.categoryId])
        ..where(
          settings.profileId.equals(profileId) &
              settings.kind.equalsValue(kind) &
              (settings.hidden | settings.locked),
        );
      select.where((t) => t.categoryId.isNotInQuery(blocked));
    }
    select.orderBy(orderBy);
    if (limit != null) select.limit(limit, offset: offset);
    return select.get();
  }
}
