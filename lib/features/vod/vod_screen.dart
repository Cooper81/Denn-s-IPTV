import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../core/widgets/focus_column.dart';
import '../../core/widgets/message_view.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/catalog_repository.dart';
import '../catalog/catalog_providers.dart';
import '../catalog/category_list.dart';
import '../favorites/folder_reorder.dart';
import 'movie_screen.dart';
import 'poster_card.dart';
import 'series_screen.dart';
import 'vod_providers.dart';
import '../../core/widgets/marquee_text.dart';

Future<void> openVod(BuildContext context, MediaKind kind) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => VodScreen(kind)),
);

Future<void> openVodItem(BuildContext context, VodItem item) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) =>
        item.kind == MediaKind.movie ? MovieScreen(item) : SeriesScreen(item),
  ),
);

/// Cover-Gitter für Filme oder Serien.
class VodScreen extends ConsumerStatefulWidget {
  const VodScreen(this.kind, {super.key});

  final MediaKind kind;

  @override
  ConsumerState<VodScreen> createState() => _VodScreenState();
}

class _VodScreenState extends ConsumerState<VodScreen> {
  final _categories = FocusColumnController();
  final _items = FocusColumnController();

  /// Der Fokus soll ins Gitter springen, sobald es geladen ist.
  bool _enterPending = true;

  @override
  void dispose() {
    _categories.dispose();
    _items.dispose();
    super.dispose();
  }

  void _select(CatalogFilter filter) {
    _enterPending = true;
    ref.read(catalogFilterProvider(widget.kind).notifier).select(filter);
    // Bei derselben Kategorie meldet sich der Provider nicht noch einmal.
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(catalogFilterProvider(widget.kind)).value;
    final sort = ref.watch(vodSortProvider(widget.kind));
    return AppPage(
      title: widget.kind == MediaKind.movie ? tr('Filme') : tr('Serien'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 600;
          final grid = filter == null
              ? const SizedBox()
              : _Grid(
                  (kind: widget.kind, filter: filter, sort: sort),
                  onShown: () {
                    if (!_enterPending) return;
                    _enterPending = !_items.enter(toFirst: true);
                  },
                );
          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(child: CategoryButton(widget.kind)),
                    _SortButton(widget.kind, compact: true),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(child: grid),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                // Anbieter-Kategorien haben lange Namen: ein gutes Drittel der
                // Breite, damit sie ohne Abkürzung lesbar bleiben.
                width: (constraints.maxWidth * 0.34).clamp(240.0, 400.0),
                child: FocusColumn(
                  controller: _categories,
                  right: _items,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: _SortButton(widget.kind),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: CategoryList(
                          kind: widget.kind,
                          onSelected: _select,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FocusColumn(
                  controller: _items,
                  left: _categories,
                  child: grid,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SortButton extends ConsumerWidget {
  const _SortButton(this.kind, {this.compact = false});

  static const _options = {
    CatalogSort.newest: 'Neueste',
    CatalogSort.name: 'A bis Z',
    CatalogSort.rating: 'Bewertung',
    CatalogSort.server: 'Wie beim Anbieter',
  };

  final MediaKind kind;

  /// Nur das Symbol, für schmale Bildschirme.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sort = ref.watch(vodSortProvider(kind));
    Future<void> select() async {
      final choice = await choose(
        context,
        title: tr('Sortieren'),
        options: {
          for (final MapEntry(:key, :value) in _options.entries) key: tr(value),
        },
        selected: sort,
      );
      if (choice != null && context.mounted) {
        ref.read(vodSortProvider(kind).notifier).select(choice);
      }
    }

    return compact
        ? AppIconButton(
            icon: Icons.sort_rounded,
            label: tr('Sortieren'),
            onPressed: select,
          )
        : AppButton(
            label: tr(_options[sort]!),
            icon: Icons.sort_rounded,
            onPressed: select,
          );
  }
}

class _Grid extends ConsumerWidget {
  const _Grid(this.query, {required this.onShown});

  final VodQuery query;

  /// Nach jedem Aufbau mit Inhalt, die Cover sind dann anwählbar.
  final VoidCallback onShown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = vodListProvider(query);
    final page = ref.watch(provider);
    if (page.hasError) {
      return MessageView(
        tr('Die Liste konnte nicht geladen werden.'),
        icon: Icons.error_outline_rounded,
        onRetry: () => ref.invalidate(provider),
      );
    }
    final items = page.value?.items;
    if (items == null) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) {
      return MessageView(switch ((query.filter, query.kind)) {
        (FavoriteItems(), MediaKind.movie) => tr(
          'Noch keine Favoriten. Du findest den Stern auf der Seite eines Films.',
        ),
        (FavoriteItems(), _) => tr(
          'Noch keine Favoriten. Du findest den Stern auf der Seite einer Serie.',
        ),
        _ => tr('Hier gibt es noch keine Einträge.'),
      }, icon: Icons.movie_filter_rounded);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) onShown();
    });
    // Per Ziehen anordnen, wenn ein Ordner offen ist.
    final folderId = ref.watch(reorderFolderProvider(query.kind));
    final shown = [for (final item in items) item.id];
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        const padding = 8.0;
        final width = constraints.maxWidth - 2 * padding;
        final columns = (width / 150).ceil().clamp(2, 12);
        final itemWidth = (width - (columns - 1) * gap) / columns;
        return GridView.builder(
          // Jede Auswahl beginnt oben.
          key: ValueKey(query),
          padding: const EdgeInsets.all(padding),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            mainAxisExtent: itemWidth * 1.5 + PosterCard.titleHeight,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            if (index >= items.length - 40) {
              // Nicht während des Aufbaus, der Zustand ändert sich dabei.
              scheduleMicrotask(() {
                if (context.mounted) ref.read(provider.notifier).loadMore();
              });
            }
            final item = items[index];
            if (folderId == null) {
              return PosterCard(
                item,
                key: ValueKey(item.id),
                onTap: () => openVodItem(context, item),
              );
            }
            return _ArrangeablePoster(
              item,
              key: ValueKey(item.id),
              onTap: () => openVodItem(context, item),
              onDropped: (dragged) => ref.placeInFolder(
                folderId,
                query.kind,
                dragged.id,
                index,
                shown,
              ),
            );
          },
        );
      },
    );
  }
}

/// Cover im Ordner: An den Streifen ziehen, auf einem anderen Cover loslassen.
class _ArrangeablePoster extends StatelessWidget {
  const _ArrangeablePoster(
    this.item, {
    super.key,
    required this.onTap,
    required this.onDropped,
  });

  final VodItem item;
  final VoidCallback onTap;
  final void Function(VodItem dragged) onDropped;

  @override
  Widget build(BuildContext context) => DragTarget<VodItem>(
    onWillAcceptWithDetails: (details) => details.data.id != item.id,
    onAcceptWithDetails: (details) => onDropped(details.data),
    builder: (context, candidates, _) => Container(
      foregroundDecoration: candidates.isEmpty
          ? null
          : BoxDecoration(
              border: Border.all(color: AppColors.cyan, width: 3),
              borderRadius: const BorderRadius.all(Radius.circular(12)),
            ),
      child: PosterCard(
        item,
        onTap: onTap,
        handle: Draggable<VodItem>(
          data: item,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Material(
            color: Colors.transparent,
            child: Container(
              width: 150,
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                color: AppColors.surfaceHigh,
                borderRadius: BorderRadius.all(Radius.circular(12)),
              ),
              child: MarqueeText(
                item.title,
                maxLines: 2,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          child: const DragHandleIcon(),
        ),
      ),
    ),
  );
}
