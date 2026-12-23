import 'package:drift/drift.dart';

import '../database/app_database.dart';

/// Was gerade läuft, unabhängig von der Abspielposition.
class WatchedItem {
  const WatchedItem.movie({
    required this.itemId,
    required this.title,
    required this.extension,
    this.image,
  }) : kind = MediaKind.movie,
       seriesId = null,
       season = null,
       episode = null,
       subtitle = null;

  /// [title] ist der Name der Serie, [subtitle] der Name der Folge.
  const WatchedItem.episode({
    required this.itemId,
    required int this.seriesId,
    required int this.season,
    required int this.episode,
    required this.title,
    required this.subtitle,
    required this.extension,
    this.image,
  }) : kind = MediaKind.episode;

  WatchedItem.fromEntry(WatchEntry entry)
    : kind = entry.kind,
      itemId = entry.itemId,
      seriesId = entry.seriesId,
      season = entry.season,
      episode = entry.episode,
      title = entry.title,
      subtitle = entry.subtitle,
      image = entry.image,
      extension = entry.extension;

  final MediaKind kind;
  final int itemId;
  final int? seriesId;
  final int? season;
  final int? episode;
  final String title;
  final String? subtitle;
  final String? image;
  final String extension;

  /// "S2 F5 · Name der Folge", bei Filmen `null`.
  String? get label => season == null ? null : 'S$season F$episode · $subtitle';
}

/// Favoriten und Abspielpositionen eines Profils.
class UserDataRepository {
  UserDataRepository(this._db, this.profileId);

  /// Wer nur kurz hineinschaut, soll den Titel nicht unter "Weitersehen" finden.
  static const _minimumPosition = Duration(seconds: 30);

  /// Ab hier läuft in der Regel der Abspann.
  static const _completedFrom = 0.95;

  final AppDatabase _db;
  final int profileId;

  /// Kennungen aller Favoriten eines Bereichs, zuletzt hinzugefügte zuerst.
  Stream<List<int>> watchFavoriteIds(MediaKind kind) =>
      _favoriteIds(kind).watch();

  /// Einmalig, für die Sicherung.
  Future<List<int>> favoriteIds(MediaKind kind) => _favoriteIds(kind).get();

  Selectable<int> _favoriteIds(MediaKind kind) =>
      (_db.select(_db.favorites)
            ..where(
              (f) => f.profileId.equals(profileId) & f.kind.equalsValue(kind),
            )
            ..orderBy([(f) => OrderingTerm.desc(f.addedAt)]))
          .map((favorite) => favorite.itemId);

  Future<void> setFavorite(
    MediaKind kind,
    int itemId, {
    required bool favorite,
  }) async {
    if (favorite) {
      await _db
          .into(_db.favorites)
          .insert(
            FavoritesCompanion.insert(
              profileId: profileId,
              kind: kind,
              itemId: itemId,
              addedAt: DateTime.now(),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    } else {
      await (_db.delete(_db.favorites)..where(
            (f) =>
                f.profileId.equals(profileId) &
                f.kind.equalsValue(kind) &
                f.itemId.equals(itemId),
          ))
          .go();
    }
  }

  /// Speichert die Abspielposition. Ohne bekannte Laufzeit lässt sich weder
  /// Fortschritt noch Ende bestimmen, dann passiert nichts. Liefert, ob der
  /// Titel damit als gesehen gilt.
  Future<bool> saveProgress(
    WatchedItem item, {
    required Duration position,
    required Duration duration,
  }) async {
    if (duration <= Duration.zero || position < _minimumPosition) {
      return false;
    }
    final completed =
        position.inMilliseconds >= duration.inMilliseconds * _completedFrom;
    await _db
        .into(_db.watchProgress)
        .insertOnConflictUpdate(
          WatchProgressCompanion.insert(
            profileId: profileId,
            kind: item.kind,
            itemId: item.itemId,
            seriesId: Value(item.seriesId),
            season: Value(item.season),
            episode: Value(item.episode),
            title: item.title,
            subtitle: Value(item.subtitle),
            image: Value(item.image),
            extension: item.extension,
            positionMs: position.inMilliseconds,
            durationMs: duration.inMilliseconds,
            completed: completed,
            watchedAt: DateTime.now(),
          ),
        );
    return completed;
  }

  /// Merkt die nächste Folge für "Weitersehen" vor. Ihr eigener Fortschritt
  /// bleibt erhalten, bereits gesehene Folgen bleiben gesehen.
  Future<void> markUpNext(WatchedItem item) async {
    // Muss jünger sein als die eben beendete Folge, gespeichert wird in Sekunden.
    final time = DateTime.now().add(const Duration(seconds: 1));
    final known = await progressOf(item.kind, item.itemId);
    if (known == null) {
      await _db
          .into(_db.watchProgress)
          .insert(
            WatchProgressCompanion.insert(
              profileId: profileId,
              kind: item.kind,
              itemId: item.itemId,
              seriesId: Value(item.seriesId),
              season: Value(item.season),
              episode: Value(item.episode),
              title: item.title,
              subtitle: Value(item.subtitle),
              image: Value(item.image),
              extension: item.extension,
              positionMs: 0,
              durationMs: 0,
              completed: false,
              watchedAt: time,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    } else if (!known.completed) {
      await _update(known, WatchProgressCompanion(watchedAt: Value(time)));
    }
  }

  Future<void> _update(WatchEntry entry, WatchProgressCompanion values) =>
      (_db.update(_db.watchProgress)..where(
            (w) =>
                w.profileId.equals(profileId) &
                w.kind.equalsValue(entry.kind) &
                w.itemId.equals(entry.itemId),
          ))
          .write(values);

  /// Gespeicherter Stand eines Films oder einer Folge.
  Future<WatchEntry?> progressOf(MediaKind kind, int itemId) =>
      _progressOf(kind, itemId).getSingleOrNull();

  Stream<WatchEntry?> watchProgressOf(MediaKind kind, int itemId) =>
      _progressOf(kind, itemId).watchSingleOrNull();

  SimpleSelectStatement<$WatchProgressTable, WatchEntry> _progressOf(
    MediaKind kind,
    int itemId,
  ) => _db.select(_db.watchProgress)
    ..where(
      (w) =>
          w.profileId.equals(profileId) &
          w.kind.equalsValue(kind) &
          w.itemId.equals(itemId),
    );

  /// Die zuletzt gesehenen Einträge, für den Abgleich zwischen Geräten.
  Future<List<WatchEntry>> allProgress({int limit = 1000}) =>
      (_db.select(_db.watchProgress)
            ..where((w) => w.profileId.equals(profileId))
            ..orderBy([(w) => OrderingTerm.desc(w.watchedAt)])
            ..limit(limit))
          .get();

  /// Übernimmt Einträge von einem anderen Gerät samt ihrem Zeitpunkt.
  Future<void> restoreProgress(List<WatchEntry> entries) => _db.batch(
    (batch) => batch.insertAllOnConflictUpdate(_db.watchProgress, [
      for (final e in entries)
        WatchProgressCompanion.insert(
          profileId: profileId,
          kind: e.kind,
          itemId: e.itemId,
          seriesId: Value(e.seriesId),
          season: Value(e.season),
          episode: Value(e.episode),
          title: e.title,
          subtitle: Value(e.subtitle),
          image: Value(e.image),
          extension: e.extension,
          positionMs: e.positionMs,
          durationMs: e.durationMs,
          completed: e.completed,
          watchedAt: e.watchedAt,
        ),
    ]),
  );

  /// Der Stand aller Filme und Folgen dieses Profils.
  Stream<List<WatchEntry>> watchAllProgress() => (_db.select(
    _db.watchProgress,
  )..where((w) => w.profileId.equals(profileId))).watch();

  /// Fortschritt aller angesehenen Folgen einer Serie.
  Stream<List<WatchEntry>> watchSeriesProgress(int seriesId) =>
      (_db.select(_db.watchProgress)..where(
            (w) => w.profileId.equals(profileId) & w.seriesId.equals(seriesId),
          ))
          .watch();

  /// "Weitersehen": Angefangenes, zuletzt Gesehenes zuerst. Von jeder Serie
  /// zählt nur die zuletzt gesehene Folge. Titel aus gesperrten Kategorien
  /// fehlen, sonst wäre der PIN-Schutz hier umgangen.
  Stream<List<WatchEntry>> watchContinue({int limit = 20}) =>
      (_db.select(_db.watchProgress)
            ..where(
              (w) =>
                  w.profileId.equals(profileId) &
                  (w.kind.equalsValue(MediaKind.movie).not() |
                      w.itemId.isNotInQuery(_lockedMovies())) &
                  (w.seriesId.isNull() |
                      w.seriesId.isNotInQuery(_lockedSeries())),
            )
            ..orderBy([(w) => OrderingTerm.desc(w.watchedAt)])
            ..limit(500))
          .watch()
          .map((entries) {
            final seenSeries = <int>{};
            return entries
                .where((e) => e.seriesId == null || seenSeries.add(e.seriesId!))
                .where((e) => !e.completed)
                .take(limit)
                .toList();
          });

  BaseSelectStatement _lockedMovies() => _db.selectOnly(_db.movies)
    ..addColumns([_db.movies.streamId])
    ..where(
      _db.movies.profileId.equals(profileId) &
          _db.movies.categoryId.isInQuery(_lockedCategories(MediaKind.movie)),
    );

  BaseSelectStatement _lockedSeries() => _db.selectOnly(_db.seriesItems)
    ..addColumns([_db.seriesItems.seriesId])
    ..where(
      _db.seriesItems.profileId.equals(profileId) &
          _db.seriesItems.categoryId.isInQuery(
            _lockedCategories(MediaKind.series),
          ),
    );

  BaseSelectStatement _lockedCategories(MediaKind kind) {
    final settings = _db.categorySettings;
    return _db.selectOnly(settings)
      ..addColumns([settings.categoryId])
      ..where(
        settings.profileId.equals(profileId) &
            settings.kind.equalsValue(kind) &
            settings.locked,
      );
  }

  /// Entfernt einen Film oder, bei Folgen, die ganze Serie.
  Future<void> removeFromContinue(WatchEntry entry) =>
      (_db.delete(_db.watchProgress)..where(
            (w) =>
                w.profileId.equals(profileId) &
                (entry.seriesId != null
                    ? w.seriesId.equals(entry.seriesId!)
                    : w.kind.equalsValue(entry.kind) &
                          w.itemId.equals(entry.itemId)),
          ))
          .go();
}

extension WatchEntryState on WatchEntry {
  Duration get position => Duration(milliseconds: positionMs);

  /// 0 bis 1, ohne bekannte Laufzeit 0.
  double get progress =>
      durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0, 1).toDouble();

  /// Angefangen, aber noch nicht zu Ende gesehen.
  bool get isStarted => !completed && positionMs > 0;
}
