import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/search_text.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/catalog_repository.dart';
import '../catalog/catalog_providers.dart';
import 'pin_dialog.dart';

/// Öffnet die Verwaltung, mit eingerichteter PIN erst nach deren Eingabe.
Future<void> openCategories(BuildContext context) async {
  if (!await askPin(context) || !context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => const CategoriesScreen()),
  );
}

final _allCategoriesProvider = FutureProvider.autoDispose
    .family<List<CategoryEntry>, MediaKind>((ref, kind) async {
      ref.watch(catalogRevisionProvider);
      final catalog = ref.watch(currentSessionProvider)?.catalog;
      return await catalog?.categories(kind, includeHidden: true) ?? const [];
    });

/// Kategorien ausblenden und mit der PIN sperren.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  static const _kinds = {
    MediaKind.live: 'Live-TV',
    MediaKind.movie: 'Filme',
    MediaKind.series: 'Serien',
  };

  final _search = TextEditingController();
  MediaKind _kind = MediaKind.live;

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearch);
  }

  void _onSearch() => setState(() {});

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  CatalogRepository? get _catalog => ref.read(currentSessionProvider)?.catalog;

  Future<void> _toggleHidden(CategoryEntry category) async =>
      _catalog?.setCategory(_kind, category.id, hidden: !category.hidden);

  Future<void> _toggleLock(CategoryEntry category) async {
    final kind = _kind;
    // Die erste Sperre braucht eine PIN.
    if (!category.locked && !await ref.read(pinRepositoryProvider).isSet) {
      if (!mounted || !await createPin(context)) return;
    }
    if (!mounted) return;
    await _catalog?.setCategory(kind, category.id, locked: !category.locked);
  }

  Future<void> _toggleAll(
    List<CategoryEntry> categories, {
    required bool hidden,
  }) async => _catalog?.hideCategories(
    _kind,
    categories.map((category) => category.id),
    hidden: hidden,
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_allCategoriesProvider(_kind));
    final all = state.value;
    final query = foldForSearch(_search.text.trim());
    final shown = [
      for (final category in all ?? const <CategoryEntry>[])
        if (foldForSearch(category.name).contains(query)) category,
    ];
    final allHidden =
        shown.isNotEmpty && shown.every((category) => category.hidden);

    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(6),
      child: Row(
        spacing: 8,
        children: [
          for (final MapEntry(:key, :value) in _kinds.entries)
            AppButton(
              label: tr(value),
              primary: key == _kind,
              autofocus: key == _kind,
              onPressed: () => setState(() => _kind = key),
            ),
        ],
      ),
    );
    final search = AppTextField(
      controller: _search,
      label: tr('Kategorien filtern'),
      textInputAction: TextInputAction.done,
    );
    final icon = allHidden
        ? Icons.visibility_rounded
        : Icons.visibility_off_rounded;
    final label = allHidden ? tr('Alle einblenden') : tr('Alle ausblenden');
    final onToggleAll = shown.isEmpty
        ? null
        : () => unawaited(_toggleAll(shown, hidden: !allHidden));

    return AppPage(
      title: tr('Kategorien verwalten'),
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (constraints.maxWidth >= 820)
              Row(
                spacing: 12,
                children: [
                  tabs,
                  Expanded(child: search),
                  AppButton(label: label, icon: icon, onPressed: onToggleAll),
                ],
              )
            else ...[
              tabs,
              const SizedBox(height: 8),
              Row(
                spacing: 8,
                children: [
                  Expanded(child: search),
                  AppIconButton(
                    icon: icon,
                    label: label,
                    onPressed: onToggleAll,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: state.hasError
                  ? MessageView(
                      tr('Die Kategorien konnten nicht geladen werden.'),
                      icon: Icons.error_outline_rounded,
                    )
                  : all == null
                  ? const Center(child: CircularProgressIndicator())
                  : shown.isEmpty
                  ? MessageView(tr('Keine Kategorien gefunden.'))
                  : ListView.builder(
                      key: ValueKey(_kind),
                      itemExtent: 60,
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final category = shown[index];
                        return _Row(
                          category,
                          key: ValueKey(category.id),
                          onToggleHidden: () =>
                              unawaited(_toggleHidden(category)),
                          onToggleLock: () => unawaited(_toggleLock(category)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
    this.category, {
    super.key,
    required this.onToggleHidden,
    required this.onToggleLock,
  });

  final CategoryEntry category;
  final VoidCallback onToggleHidden;
  final VoidCallback onToggleLock;

  @override
  Widget build(BuildContext context) {
    final hidden = category.hidden;
    final locked = category.locked;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: FocusCard(
              focusedScale: 1.01,
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              onTap: onToggleHidden,
              child: Container(
                height: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  spacing: 14,
                  children: [
                    Icon(
                      hidden
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 20,
                      color: hidden
                          ? AppColors.textMuted
                          : AppColors.accentBright,
                    ),
                    Expanded(
                      child: Text(
                        category.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: hidden ? AppColors.textMuted : AppColors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      hidden ? tr('Ausgeblendet') : '${category.count}',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AppIconButton(
            icon: locked ? Icons.lock_rounded : Icons.lock_open_rounded,
            label: locked
                ? tr('{0} freigeben', [category.name])
                : tr('{0} mit PIN sperren', [category.name]),
            color: locked ? AppColors.warning : AppColors.textMuted,
            onPressed: onToggleLock,
          ),
        ],
      ),
    );
  }
}
