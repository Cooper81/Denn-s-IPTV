import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database/app_database.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/folder_repository.dart';
import '../../data/xtream/xtream_models.dart';
import '../catalog/catalog_providers.dart';

/// Film oder Serie, so weit für Cover und Detailseite nötig.
class VodItem {
  VodItem.movie(Movie movie)
    : kind = MediaKind.movie,
      id = movie.streamId,
      title = movie.name,
      image = movie.poster,
      rating = movie.rating,
      extension = movie.extension;

  VodItem.series(SeriesItem series)
    : kind = MediaKind.series,
      id = series.seriesId,
      title = series.name,
      image = series.cover,
      rating = series.rating,
      extension = null;

  final MediaKind kind;
  final int id;
  final String title;
  final String? image;
  final double? rating;

  /// Dateiendung, nur bei Filmen.
  final String? extension;
}

typedef VodQuery = ({MediaKind kind, CatalogFilter filter, CatalogSort sort});

class VodPage {
  const VodPage(this.items, {required this.hasMore});

  final List<VodItem> items;
  final bool hasMore;
}

Future<List<VodItem>> _load(
  CatalogRepository catalog,
  VodQuery query, {
  Iterable<int>? ids,
  int? limit,
  int offset = 0,
}) async {
  final categoryId = switch (query.filter) {
    CategoryItems(:final categoryId) => categoryId,
    _ => null,
  };
  if (query.kind == MediaKind.movie) {
    final movies = await catalog.movies(
      ids: ids,
      categoryId: categoryId,
      sort: query.sort,
      limit: limit,
      offset: offset,
    );
    return movies.map(VodItem.movie).toList();
  }
  final series = await catalog.series(
    ids: ids,
    categoryId: categoryId,
    sort: query.sort,
    limit: limit,
    offset: offset,
  );
  return series.map(VodItem.series).toList();
}

/// Lädt stückweise nach. "Alle Filme" können zehntausende sein und würden auf
/// einem Fire TV Stick sonst spürbar Zeit und Speicher kosten.
class VodListController extends AsyncNotifier<VodPage> {
  VodListController(this.query);

  static const pageSize = 120;

  final VodQuery query;
  bool _loadingMore = false;

  @override
  Future<VodPage> build() async {
    ref.watch(catalogRevisionProvider);
    _loadingMore = false;
    final catalog = ref.watch(currentSessionProvider)?.catalog;
    if (catalog == null) return const VodPage([], hasMore: false);
    if (query.filter is FavoriteItems) {
      final ids = await ref.watch(favoriteIdsProvider(query.kind).future);
      await ref.watch(foldersProvider.future);
      final order = await ref
          .read(folderRepositoryProvider)
          ?.favoriteOrder(query.kind);
      return VodPage(
        inOrder(
          await _load(catalog, query, ids: ids),
          order ?? const [],
          (item) => item.id,
        ),
        hasMore: false,
      );
    }
    if (query.filter case FolderItems(:final folderId)) {
      final folders = await ref.watch(foldersProvider.future);
      final folder = folders.where((f) => f.id == folderId).firstOrNull;
      if (folder == null) return const VodPage([], hasMore: false);
      final items = await _load(catalog, query, ids: folder.idsOf(query.kind));
      return VodPage(
        folder.arranged(items, query.kind, (item) => item.id),
        hasMore: false,
      );
    }
    final items = await _load(catalog, query, limit: pageSize);
    return VodPage(items, hasMore: items.length == pageSize);
  }

  Future<void> loadMore() async {
    final page = state.value;
    final catalog = ref.read(currentSessionProvider)?.catalog;
    if (_loadingMore || page == null || !page.hasMore || catalog == null) {
      return;
    }
    _loadingMore = true;
    try {
      final more = await _load(
        catalog,
        query,
        limit: pageSize,
        offset: page.items.length,
      );
      // Nach einem Abgleich beginnt die Liste neu, das Ergebnis passt dann nicht.
      if (!ref.mounted || !identical(state.value, page)) return;
      state = AsyncData(
        VodPage([...page.items, ...more], hasMore: more.length == pageSize),
      );
    } finally {
      _loadingMore = false;
    }
  }
}

final vodListProvider = AsyncNotifierProvider.autoDispose
    .family<VodListController, VodPage, VodQuery>(VodListController.new);

/// Gewählte Sortierung je Bereich, gilt bis zum Beenden der App.
class VodSortController extends Notifier<CatalogSort> {
  VodSortController(this.kind);

  final MediaKind kind;

  @override
  CatalogSort build() => CatalogSort.newest;

  void select(CatalogSort sort) => state = sort;
}

final vodSortProvider =
    NotifierProvider.family<VodSortController, CatalogSort, MediaKind>(
      VodSortController.new,
    );

final movieDetailsProvider = FutureProvider.autoDispose
    .family<XtreamMovieDetails?, int>(
      (ref, id) async =>
          await ref.watch(currentSessionProvider)?.catalog.movieDetails(id),
    );

final seriesDetailsProvider = FutureProvider.autoDispose
    .family<XtreamSeriesDetails?, int>(
      (ref, id) async =>
          await ref.watch(currentSessionProvider)?.catalog.seriesDetails(id),
    );

final movieProgressProvider = StreamProvider.autoDispose
    .family<WatchEntry?, int>((ref, id) {
      final userData = ref.watch(currentSessionProvider)?.userData;
      if (userData == null) return Stream.value(null);
      return userData.watchProgressOf(MediaKind.movie, id);
    });

/// Fortschritt je Folge, Schlüssel ist die Kennung der Folge.
final seriesProgressProvider = StreamProvider.autoDispose
    .family<Map<int, WatchEntry>, int>((ref, seriesId) {
      final userData = ref.watch(currentSessionProvider)?.userData;
      if (userData == null) return Stream.value(const {});
      return userData
          .watchSeriesProgress(seriesId)
          .map((entries) => {for (final entry in entries) entry.itemId: entry});
    });

final continueWatchingProvider = StreamProvider.autoDispose<List<WatchEntry>>((
  ref,
) {
  final userData = ref.watch(currentSessionProvider)?.userData;
  if (userData == null) return Stream.value(const []);
  return userData.watchContinue(limit: 60);
});
