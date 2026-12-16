import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/database/app_database.dart';
import '../catalog/catalog_providers.dart';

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
    final folders = ref.watch(foldersProvider).value ?? const [];
    final controller = ref.read(foldersProvider.notifier);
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
                  final folder = await controller.mutate((r) => r.create(name));
                  if (folder != null) {
                    await controller.mutate(
                      (r) => r.toggle(folder.id, kind, itemId),
                    );
                  }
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

/// Ordner umbenennen oder löschen.
Future<void> manageFolders(BuildContext context, WidgetRef ref) async {
  final controller = ref.read(foldersProvider.notifier);
  while (context.mounted) {
    final folders = await ref.read(foldersProvider.future);
    if (!context.mounted) return;
    const create = '';
    final id = await choose<String>(
      context,
      title: tr('Ordner verwalten'),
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
      if (name != null) await controller.mutate((r) => r.create(name));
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
        message: tr('Die Sender, Filme und Serien bleiben erhalten.'),
        action: tr('Löschen'),
      );
      if (sure) await controller.mutate((r) => r.delete(id));
    }
  }
}
