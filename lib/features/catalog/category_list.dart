import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/platform/device.dart';
import '../../core/widgets/focus_column.dart';
import '../../data/database/app_database.dart';
import '../parental/pin_dialog.dart';
import '../settings/preferences.dart';
import 'catalog_providers.dart';
import '../../core/widgets/marquee_text.dart';

typedef _Entry = ({
  CatalogFilter filter,
  String name,
  IconData? icon,
  int? count,
  bool locked,
});

List<_Entry> _entries(WidgetRef ref, MediaKind kind) => [
  (
    filter: const FavoriteItems(),
    name: tr('Favoriten'),
    icon: Icons.favorite_rounded,
    count: ref.watch(favoriteIdsProvider(kind)).value?.length,
    locked: false,
  ),
  (
    filter: const AllItems(),
    name: switch (kind) {
      MediaKind.live => tr('Alle Sender'),
      MediaKind.movie => tr('Alle Filme'),
      _ => tr('Alle Serien'),
    },
    icon: Icons.list_rounded,
    count: null,
    locked: false,
  ),
  for (final folder in ref.watch(foldersProvider).value ?? const [])
    if (folder.kind == kind)
      (
        filter: FolderItems(folder.id),
        name: folder.name,
        icon: Icons.folder_special_rounded,
        count: folder.idsOf(kind).length,
        locked: false,
      ),
  for (final category in ref.watch(categoriesProvider(kind)).value ?? const [])
    (
      filter: CategoryItems(category.id),
      name: category.name,
      icon: category.locked ? Icons.lock_rounded : Icons.folder_open_rounded,
      count: category.count,
      locked: category.locked,
    ),
];

/// Favoriten, alles und die Kategorien des Anbieters.
class CategoryList extends ConsumerStatefulWidget {
  const CategoryList({
    super.key,
    required this.kind,
    required this.onSelected,
    this.onDwell,
  });

  final MediaKind kind;

  final ValueChanged<CatalogFilter> onSelected;

  /// Am Fernseher: Der Fokus liegt so lange auf einer Kategorie, wie in den
  /// Einstellungen steht. Ohne Angabe lädt die Liste nicht von selbst.
  final ValueChanged<CatalogFilter>? onDwell;

  @override
  ConsumerState<CategoryList> createState() => _CategoryListState();
}

class _CategoryListState extends ConsumerState<CategoryList> {
  static const _extent = 52.0;

  ScrollController? _scroll;
  Timer? _dwell;
  CatalogFilter? _dwelling;

  @override
  void dispose() {
    _dwell?.cancel();
    _scroll?.dispose();
    super.dispose();
  }

  /// Merkt, wo der Fokus liegt, und lädt die Kategorie nach fünf Sekunden.
  void _focused(_Entry entry, bool focused, {required bool isSelected}) {
    if (!focused) {
      if (_dwelling == entry.filter) {
        _dwell?.cancel();
        _dwelling = null;
      }
      return;
    }
    _dwell?.cancel();
    _dwelling = null;
    final onDwell = widget.onDwell;
    final preferences =
        ref.read(appPreferencesProvider).value ?? const AppPreferences();
    final enabled =
        onDwell != null &&
        ref.read(isTvProvider) &&
        preferences.loadCategoryOnDwell;
    // Gesperrte Kategorien fragen nach der PIN, das soll nicht von selbst
    // aufgehen.
    if (!enabled || isSelected || entry.locked) return;
    _dwelling = entry.filter;
    _dwell = Timer(Duration(seconds: preferences.dwellSeconds), () {
      if (!mounted || _dwelling != entry.filter) return;
      _dwelling = null;
      onDwell(entry.filter);
    });
  }

  Future<void> _select(_Entry entry, {required bool isSelected}) async {
    if (entry.locked && !isSelected && !await askPin(context)) return;
    if (mounted) widget.onSelected(entry.filter);
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(catalogFilterProvider(widget.kind)).value;
    final categories = ref.watch(categoriesProvider(widget.kind));
    if (selected == null || categories.isLoading && !categories.hasValue) {
      return const SizedBox();
    }
    final entries = _entries(ref, widget.kind);
    final index = entries.indexWhere((entry) => entry.filter == selected);
    // Die gewählte Kategorie soll beim Öffnen sichtbar sein. Nur sichtbare
    // Einträge existieren und können den Fokus bekommen.
    final scroll = _scroll ??= ScrollController(
      initialScrollOffset: index > 3 ? (index - 3) * _extent : 0,
    );
    return ListView.builder(
      controller: scroll,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemExtent: _extent,
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final entry = entries[i];
        final isSelected = i == index;
        return ColumnEntry(
          isEntry: isSelected,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: FocusCard(
              autofocus: isSelected,
              focusedScale: 1.02,
              borderRadius: const BorderRadius.all(Radius.circular(14)),
              color: Colors.transparent,
              gradient: isSelected ? AppGradients.selectedFaint : null,
              outline: isSelected ? AppGradients.outlineBrand : null,
              onTap: () => unawaited(_select(entry, isSelected: isSelected)),
              onFocusChanged: (focused) =>
                  _focused(entry, focused, isSelected: isSelected),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    if (entry.icon case final icon?) ...[
                      Icon(icon, size: 18, color: AppColors.textMuted),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: MarqueeText(
                        entry.name,
                        maxLines: 1,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (entry.count case final count?) ...[
                      const SizedBox(width: 8),
                      Text(
                        NumberFormat.decimalPattern('de').format(count),
                        style: TextStyle(
                          fontSize: 12,
                          color: isSelected
                              ? Colors.white
                              : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Knopf mit der aktuellen Kategorie, öffnet die Auswahl als Dialog.
class CategoryButton extends ConsumerWidget {
  const CategoryButton(this.kind, {super.key});

  final MediaKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(catalogFilterProvider(kind)).value;
    final name = _entries(ref, kind)
        .where((entry) => entry.filter == selected)
        .map((entry) => entry.name)
        .firstOrNull;
    return AppButton(
      label: name ?? tr('Kategorie'),
      icon: Icons.filter_list_rounded,
      onPressed: () async {
        final filter = await showDialog<CatalogFilter>(
          context: context,
          builder: (context) => Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420, maxHeight: 560),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: CategoryList(
                  kind: kind,
                  onSelected: (filter) => Navigator.pop(context, filter),
                ),
              ),
            ),
          ),
        );
        if (filter != null && context.mounted) {
          ref.read(catalogFilterProvider(kind).notifier).select(filter);
        }
      },
    );
  }
}
