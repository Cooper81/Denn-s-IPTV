import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/folder_repository.dart';
import '../catalog/catalog_providers.dart';
import '../live/live_providers.dart';
import '../vod/vod_providers.dart';

/// Fragt nach einem Namen. `null` bei Abbruch oder leerer Eingabe.
Future<String?> askName(
  BuildContext context, {
  required String title,
  String initial = '',
}) async {
  final controller = TextEditingController(text: initial);
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 360,
        child: AppTextField(
          controller: controller,
          label: tr('Name'),
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: () => Navigator.pop(context, controller.text),
        ),
      ),
      actionsPadding: const EdgeInsets.all(20),
      actions: [
        AppButton(
          label: tr('Abbrechen'),
          onPressed: () => Navigator.pop(context),
        ),
        AppButton(
          label: tr('Speichern'),
          primary: true,
          onPressed: () => Navigator.pop(context, controller.text),
        ),
      ],
    ),
  );
  controller.dispose();
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Legt einen Eintrag in Ordner oder nimmt ihn heraus. Der Dialog bleibt offen,
/// so lässt sich mehreren Ordnern zuweisen.
Future<void> pickFolders(BuildContext context, MediaKind kind, int itemId) =>
    showDialog<void>(
      context: context,
      builder: (context) => _PickFolders(kind, itemId),
    );

class _PickFolders extends ConsumerWidget {
  const _PickFolders(this.kind, this.itemId);

  final MediaKind kind;
  final int itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = [
      for (final folder in ref.watch(foldersProvider).value ?? const [])
        if (folder.kind == kind) folder,
    ];
    final controller = ref.read(foldersProvider.notifier);
    // Man sieht gerade einen Ordner, in dem der Eintrag liegt.
    final fromFolder = ref.watch(
      viewedFolderProvider((kind: kind, itemId: itemId)),
    );
    // Am Fernseher gibt es kein Ziehen, dort ordnet man mit diesen Knöpfen an.
    final canArrange = fromFolder != null && ref.watch(isTvProvider);
    final shown = canArrange
        ? ref.watch(shownInFolderProvider(kind))
        : const <int>[];
    final position = shown.indexOf(itemId);
    Widget arrange(String label, IconData icon, int target) => AppButton(
      label: label,
      icon: icon,
      onPressed: () => unawaited(
        controller.mutate(
          (r) => fromFolder == FolderRepository.favorites
              ? r.placeFavorite(kind, itemId, target, shown: shown)
              : r.place(fromFolder!, kind, itemId, target, shown: shown),
        ),
      ),
    );
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380, maxHeight: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  tr('Zu Ordner hinzufügen'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              for (final (index, folder) in folders.indexed)
                FocusCard(
                  autofocus: index == 0,
                  focusedScale: 1.02,
                  borderRadius: const BorderRadius.all(Radius.circular(14)),
                  color: AppColors.surfaceHigh,
                  onTap: () => unawaited(
                    controller.mutate((r) => r.toggle(folder.id, kind, itemId)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            folder.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Icon(
                          folder.contains(kind, itemId)
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: folder.contains(kind, itemId)
                              ? AppColors.cyan
                              : AppColors.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              AppButton(
                label: tr('Neuer Ordner'),
                icon: Icons.create_new_folder_rounded,
                autofocus: folders.isEmpty,
                onPressed: () async {
                  final name = await askName(
                    context,
                    title: tr('Neuer Ordner'),
                  );
                  if (name == null) return;
                  final folder = await controller.mutate(
                    (r) => r.create(name, kind),
                  );
                  if (folder != null) {
                    await controller.mutate(
                      (r) => r.toggle(folder.id, kind, itemId),
                    );
                  }
                },
              ),
              if (canArrange && position >= 0 && shown.length > 1) ...[
                arrange(
                  tr('Eine Stelle nach vorn'),
                  Icons.arrow_upward_rounded,
                  position - 1,
                ),
                arrange(
                  tr('Eine Stelle nach hinten'),
                  Icons.arrow_downward_rounded,
                  position + 1,
                ),
                arrange(
                  tr('An den Anfang'),
                  Icons.vertical_align_top_rounded,
                  0,
                ),
                arrange(
                  tr('Ans Ende'),
                  Icons.vertical_align_bottom_rounded,
                  shown.length,
                ),
              ],
              if (fromFolder != null &&
                  fromFolder != FolderRepository.favorites)
                AppButton(
                  label: tr('In anderen Ordner verschieben'),
                  icon: Icons.drive_file_move_rounded,
                  onPressed: () async {
                    Navigator.pop(context);
                    await moveToFolder(context, kind, itemId, fromFolder);
                  },
                ),
              AppButton(
                label: tr('Fertig'),
                primary: true,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Der Ordner, den man gerade ansieht, wenn der Eintrag darin liegt. Nur dann
/// lässt sich der Eintrag von dort verschieben.
final viewedFolderProvider =
    Provider.family<String?, ({MediaKind kind, int itemId})>((ref, entry) {
      final filter = ref.watch(catalogFilterProvider(entry.kind)).value;
      if (filter is FavoriteItems) {
        final ids = ref.watch(favoriteIdsProvider(entry.kind)).value;
        return ids != null && ids.contains(entry.itemId)
            ? FolderRepository.favorites
            : null;
      }
      if (filter is! FolderItems) return null;
      final folders = ref.watch(foldersProvider).value ?? const [];
      final folder = folders.where((f) => f.id == filter.folderId).firstOrNull;
      return folder != null && folder.contains(entry.kind, entry.itemId)
          ? folder.id
          : null;
    });

/// Kennungen der Einträge, so wie der angezeigte Ordner sie gerade zeigt.
final shownInFolderProvider = Provider.family<List<int>, MediaKind>((
  ref,
  kind,
) {
  final filter = ref.watch(catalogFilterProvider(kind)).value;
  if (filter == null || (filter is! FolderItems && filter is! FavoriteItems)) {
    return const [];
  }
  if (kind == MediaKind.live) {
    return [
      for (final channel
          in ref.watch(channelsProvider(filter)).value ?? const [])
        channel.streamId,
    ];
  }
  final sort = ref.watch(vodSortProvider(kind));
  final page = ref
      .watch(vodListProvider((kind: kind, filter: filter, sort: sort)))
      .value;
  return [for (final item in page?.items ?? const []) item.id];
});

/// Verschiebt einen Eintrag aus dem Ordner [fromId] in einen anderen.
Future<void> moveToFolder(
  BuildContext context,
  MediaKind kind,
  int itemId,
  String fromId,
) => showDialog<void>(
  context: context,
  builder: (context) => _MoveToFolder(kind, itemId, fromId),
);

class _MoveToFolder extends ConsumerWidget {
  const _MoveToFolder(this.kind, this.itemId, this.fromId);

  final MediaKind kind;
  final int itemId;
  final String fromId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = [
      for (final folder in ref.watch(foldersProvider).value ?? const [])
        if (folder.id != fromId && folder.kind == kind) folder,
    ];
    final controller = ref.read(foldersProvider.notifier);
    Future<void> moveTo(String id) async {
      await controller.mutate((r) => r.move(fromId, id, kind, itemId));
      if (context.mounted) Navigator.pop(context);
    }

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380, maxHeight: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  tr('In Ordner verschieben'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final (index, folder) in folders.indexed)
                FocusCard(
                  autofocus: index == 0,
                  focusedScale: 1.02,
                  borderRadius: const BorderRadius.all(Radius.circular(14)),
                  color: AppColors.surfaceHigh,
                  onTap: () => unawaited(moveTo(folder.id)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.folder_special_rounded,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            folder.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              AppButton(
                label: tr('Neuer Ordner'),
                icon: Icons.create_new_folder_rounded,
                autofocus: folders.isEmpty,
                onPressed: () async {
                  final name = await askName(
                    context,
                    title: tr('Neuer Ordner'),
                  );
                  if (name == null) return;
                  final folder = await controller.mutate(
                    (r) => r.create(name, kind),
                  );
                  if (folder != null) await moveTo(folder.id);
                },
              ),
              AppButton(
                label: tr('Abbrechen'),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ordner umbenennen oder löschen.
Future<void> manageFolders(
  BuildContext context,
  WidgetRef ref,
  MediaKind kind,
) async {
  final controller = ref.read(foldersProvider.notifier);
  while (context.mounted) {
    final folders = [
      for (final folder in await ref.read(foldersProvider.future))
        if (folder.kind == kind) folder,
    ];
    if (!context.mounted) return;
    const create = '';
    final id = await choose<String>(
      context,
      title: switch (kind) {
        MediaKind.live => tr('Live-TV-Ordner'),
        MediaKind.movie => tr('Film-Ordner'),
        _ => tr('Serien-Ordner'),
      },
      options: {
        for (final folder in folders)
          folder.id: '${folder.name} (${folder.entries.length})',
        create: tr('+ Neuer Ordner'),
      },
      selected: create,
    );
    if (id == null || !context.mounted) return;
    if (id == create) {
      final name = await askName(context, title: tr('Neuer Ordner'));
      if (name != null) {
        await controller.mutate((r) => r.create(name, kind));
      }
      continue;
    }
    final folder = folders.firstWhere((f) => f.id == id);
    const rename = 'rename';
    const delete = 'delete';
    final action = await choose<String>(
      context,
      title: folder.name,
      options: {rename: tr('Umbenennen'), delete: tr('Löschen')},
      selected: rename,
    );
    if (action == rename && context.mounted) {
      final name = await askName(
        context,
        title: tr('Ordner umbenennen'),
        initial: folder.name,
      );
      if (name != null) await controller.mutate((r) => r.rename(id, name));
    } else if (action == delete && context.mounted) {
      final sure = await confirm(
        context,
        title: tr('„{0}“ löschen?', [folder.name]),
        message: switch (kind) {
          MediaKind.live => tr('Die Sender bleiben erhalten.'),
          MediaKind.movie => tr('Die Filme bleiben erhalten.'),
          _ => tr('Die Serien bleiben erhalten.'),
        },
        action: tr('Löschen'),
      );
      if (sure) await controller.mutate((r) => r.delete(id));
    }
  }
}
