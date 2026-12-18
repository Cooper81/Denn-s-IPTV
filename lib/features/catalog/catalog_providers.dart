import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/catalog_sync_controller.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/folder_repository.dart';

/// Welche Einträge eine Liste zeigt.
sealed class CatalogFilter {
  const CatalogFilter();
}

class AllItems extends CatalogFilter {
  const AllItems();
}

class FavoriteItems extends CatalogFilter {
  const FavoriteItems();
}

class CategoryItems extends CatalogFilter {
  const CategoryItems(this.categoryId);

  final String categoryId;

  @override
  bool operator ==(Object other) =>
      other is CategoryItems && other.categoryId == categoryId;

  @override
  int get hashCode => categoryId.hashCode;
}

/// Eigener Ordner mit Favoriten.
class FolderItems extends CatalogFilter {
  const FolderItems(this.folderId);

  final String folderId;

  @override
  bool operator ==(Object other) =>
      other is FolderItems && other.folderId == folderId;

  @override
  int get hashCode => folderId.hashCode;
}

/// Die laufende Sitzung ohne Lade- und Fehlerzustand.
final currentSessionProvider = Provider(
  (ref) => ref.watch(sessionProvider.select((value) => value.value)),
);

/// Ändert sich mit jedem Abgleich und jeder ausgeblendeten oder gesperrten
/// Kategorie. Wer Katalogdaten anzeigt, beobachtet diesen Wert.
final catalogRevisionProvider =
    NotifierProvider<CatalogRevision, (int sync, int rules)>(
      CatalogRevision.new,
    );

class CatalogRevision extends Notifier<(int sync, int rules)> {
  int _rules = 0;

  @override
  (int, int) build() {
    final sync = ref.watch(
      catalogSyncControllerProvider.select((status) => status.revision),
    );
    final changes = ref
        .watch(currentSessionProvider)
        ?.catalog
        .categoryChanges
        .listen((_) => state = (sync, ++_rules));
    ref.onDispose(() => changes?.cancel());
    return (sync, _rules);
  }
}

final categoriesProvider =
    FutureProvider.family<List<CategoryEntry>, MediaKind>((ref, kind) async {
      ref.watch(catalogRevisionProvider);
      final session = ref.watch(currentSessionProvider);
      return await session?.catalog.categories(kind) ?? const [];
    });

final favoriteIdsProvider = StreamProvider.family<Set<int>, MediaKind>((
  ref,
  kind,
) {
  final session = ref.watch(currentSessionProvider);
  if (session == null) return Stream.value(const {});
  return session.userData.watchFavoriteIds(kind).map((ids) => ids.toSet());
});

final folderRepositoryProvider = Provider<FolderRepository?>((ref) {
  final session = ref.watch(currentSessionProvider);
  if (session == null) return null;
  return FolderRepository(
    ref.watch(settingsRepositoryProvider),
    session.profileId,
  );
});

/// Die Ordner des aktiven Profils. Änderungen laufen über [mutate].
final foldersProvider =
    AsyncNotifierProvider<FoldersController, List<FavoriteFolder>>(
      FoldersController.new,
    );

class FoldersController extends AsyncNotifier<List<FavoriteFolder>> {
  @override
  Future<List<FavoriteFolder>> build() async =>
      await ref.watch(folderRepositoryProvider)?.read() ?? const [];

  Future<T?> mutate<T>(Future<T> Function(FolderRepository) change) async {
    final repository = ref.read(folderRepositoryProvider);
    if (repository == null) return null;
    final result = await change(repository);
    // Immer eine neue Liste: Auch die Reihenfolge der Favoriten ändert sich
    // hierüber, ohne dass sich ein Ordner ändert.
    state = AsyncData([...await repository.read()]);
    return result;
  }
}

extension ToggleFavorite on WidgetRef {
  Future<void> toggleFavorite(MediaKind kind, int itemId) async {
    final session = read(currentSessionProvider);
    if (session == null) return;
    final favorites = read(favoriteIdsProvider(kind)).value ?? const {};
    await session.userData.setFavorite(
      kind,
      itemId,
      favorite: !favorites.contains(itemId),
    );
  }
}

/// Gewählte Kategorie eines Bereichs. Live-TV und TV-Guide teilen sie sich.
class CatalogFilterController extends AsyncNotifier<CatalogFilter> {
  CatalogFilterController(this.kind);

  final MediaKind kind;

  /// Filme und Serien starten mit allen, dort stehen die neuesten vorn.
  ///
  /// Live-TV startet mit den Favoriten, sonst mit der ersten Kategorie. "Alle
  /// Sender" wäre bei vielen Anbietern eine Liste mit zehntausenden Einträgen.
  @override
  Future<CatalogFilter> build() async {
    final session = ref.watch(currentSessionProvider);
    final lifecycle = AppLifecycleListener(onHide: _relock);
    ref.onDispose(lifecycle.dispose);
    if (session == null || kind != MediaKind.live) return const AllItems();
    // Einmalig lesen: Ein neuer Favorit soll die Auswahl nicht ändern.
    final favorites = await session.userData.watchFavoriteIds(kind).first;
    if (favorites.isNotEmpty) return const FavoriteItems();
    final categories = await session.catalog.categories(kind);
    final open = categories.where((category) => !category.locked).firstOrNull;
    return open == null ? const AllItems() : CategoryItems(open.id);
  }

  void select(CatalogFilter filter) => state = AsyncData(filter);

  /// Wer die App verlässt, muss für eine gesperrte Kategorie beim nächsten Mal
  /// wieder die PIN eingeben.
  void _relock() {
    final categories = ref.read(categoriesProvider(kind)).value ?? const [];
    if (state.value case CategoryItems(:final categoryId)
        when categories.any((c) => c.id == categoryId && c.locked)) {
      ref.invalidateSelf();
    }
  }
}

final catalogFilterProvider = AsyncNotifierProvider.autoDispose
    .family<CatalogFilterController, CatalogFilter, MediaKind>(
      CatalogFilterController.new,
    );
